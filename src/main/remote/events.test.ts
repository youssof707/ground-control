import { EventEmitter } from "node:events";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyReply, FastifyRequest } from "fastify";
import { createEventHub, translateBroadcast } from "./events";
import { makeSchedule, makeSession, makeWorld, userMessage, type FakeWorld } from "./testDeps";

let world: FakeWorld;

beforeEach(() => {
	world = makeWorld();
	world.sessions.set("s1", makeSession({ status: "idle" }));
});

describe("translateBroadcast", () => {
	it("never forwards unlisted channels", () => {
		for (const channel of [
			"terminals:data",
			"activityLog:appended",
			"rateLimit:update",
			"babysit:changed",
			"session:tasks",
			"sidequest:message",
			"sidequest:status",
			"updater:status",
			"remote:changed",
			"mcp:changed",
		]) {
			expect(translateBroadcast(world.deps, channel, { sessionId: "s1", data: "secret" })).toEqual([]);
		}
	});

	it("maps session lifecycle channels to a fresh summary", () => {
		const [status] = translateBroadcast(world.deps, "session:status", { sessionId: "s1", status: "running" });
		expect(status).toMatchObject({ type: "session", session: { id: "s1", status: "running" } });
		const [done] = translateBroadcast(world.deps, "session:done", { sessionId: "s1" });
		expect(done).toMatchObject({ type: "session", session: { status: "done" } });
		const [patch] = translateBroadcast(world.deps, "session:patch", { sessionId: "s1", title: "Renamed" });
		expect(patch).toMatchObject({ session: { title: "Renamed" } });
		const [started] = translateBroadcast(world.deps, "session:started", makeSession({ id: "s1" }));
		expect(started).toMatchObject({ type: "session", session: { id: "s1" } });
		for (const channel of ["session:errored", "session:cancelled", "session:usage_limit"]) {
			expect(translateBroadcast(world.deps, channel, { sessionId: "s1" })[0]).toMatchObject({ type: "session" });
		}
		expect(translateBroadcast(world.deps, "session:status", { sessionId: "unknown", status: "idle" })).toEqual([]);
	});

	it("adds a schedules event for scheduled sessions", () => {
		world.sessions.set("s2", makeSession({ id: "s2", scheduleId: "sch1" }));
		world.schedules.push(makeSchedule());
		const events = translateBroadcast(world.deps, "session:status", { sessionId: "s2", status: "running" });
		expect(events.map((e) => e.type)).toEqual(["session", "schedules"]);
	});

	it("skips sidequest sessions", () => {
		world.sessions.set("sq", makeSession({ id: "sq", sidequestParentId: "s1" }));
		expect(translateBroadcast(world.deps, "session:status", { sessionId: "sq", status: "idle" })).toEqual([]);
		world.manager.isSidequest.mockReturnValue(true);
		expect(translateBroadcast(world.deps, "session:message", { sessionId: "s1", message: userMessage("u", "x") })).toEqual([]);
	});

	it("maps session:message to projected transcript items", () => {
		expect(translateBroadcast(world.deps, "session:message", { sessionId: "s1", message: userMessage("u1", "hi") })).toEqual([
			{ type: "transcript", sessionId: "s1", item: { id: "u1", ts: 2_000, kind: "user", text: "hi" } },
		]);
		const subagent = {
			id: "a",
			role: "assistant",
			ts: 1,
			content: { parent_tool_use_id: "toolu_1", message: { content: [{ type: "text", text: "x" }] } },
		};
		expect(translateBroadcast(world.deps, "session:message", { sessionId: "s1", message: subagent })).toEqual([]);
		expect(translateBroadcast(world.deps, "session:message", { sessionId: "s1", message: "garbage" })).toEqual([]);
		expect(translateBroadcast(world.deps, "session:message", null)).toEqual([]);
	});

	it("sends the full permission list on request and resolve", () => {
		world.pending.push({ requestId: "r1", sessionId: "s1", toolName: "AskUserQuestion", input: {}, createdAt: 1 });
		for (const channel of ["permission:request", "permission:resolved"]) {
			expect(translateBroadcast(world.deps, channel, { requestId: "r1" })).toEqual([
				{
					type: "permissions",
					requests: [{ requestId: "r1", sessionId: "s1", toolName: "AskUserQuestion", input: {}, kind: "question" }],
				},
			]);
		}
	});

	it("refreshes the affected session summary when a permission is requested or resolved", () => {
		const ctx = { toolNames: new Map<string, string>() };
		const request = { requestId: "r1", sessionId: "s1", toolName: "Bash", input: {}, createdAt: 1 };
		world.pending.push(request);
		const onRequest = translateBroadcast(world.deps, "permission:request", request, ctx);
		expect(onRequest[1]).toMatchObject({ type: "session", session: { id: "s1", pendingPermissions: 1 } });
		world.pending.length = 0;
		const onResolve = translateBroadcast(world.deps, "permission:resolved", { requestId: "r1" }, ctx);
		expect(onResolve[0]).toEqual({ type: "permissions", requests: [] });
		expect(onResolve[1]).toMatchObject({ type: "session", session: { id: "s1", pendingPermissions: 0 } });
	});

	it("maps schedules and structural pings", () => {
		world.schedules.push(makeSchedule());
		const [schedules] = translateBroadcast(world.deps, "schedules:changed", []);
		expect(schedules).toMatchObject({ type: "schedules", schedules: [{ id: "sch1" }] });
		expect(translateBroadcast(world.deps, "state:changed", undefined)).toEqual([{ type: "resync" }]);
	});
});

function fakeClient() {
	const emitter = new EventEmitter();
	const raw = Object.assign(emitter, {
		writes: [] as string[],
		destroyed: false,
		writableEnded: false,
		writeHead: vi.fn(),
		write(chunk: string) {
			raw.writes.push(chunk);
			return true;
		},
		destroy() {
			raw.destroyed = true;
			emitter.emit("close");
		},
	});
	const reply = { hijack: vi.fn(), raw } as unknown as FastifyReply;
	const request = { raw: new EventEmitter() } as unknown as FastifyRequest;
	return { raw, reply, request };
}

describe("event hub", () => {
	beforeEach(() => vi.useFakeTimers());
	afterEach(() => vi.useRealTimers());

	it("does no work and starts no timer without clients", () => {
		const hub = createEventHub(world.deps);
		const listSpy = vi.spyOn(world.deps, "listSchedules");
		hub.tap("schedules:changed", []);
		expect(listSpy).not.toHaveBeenCalled();
		expect(vi.getTimerCount()).toBe(0);
	});

	it("streams whitelisted events, pings, and closes every client", () => {
		const hub = createEventHub(world.deps, { pingMs: 1_000 });
		const a = fakeClient();
		const b = fakeClient();
		hub.attach(a.request, a.reply);
		hub.attach(b.request, b.reply);
		expect(a.reply.hijack).toHaveBeenCalled();
		expect(a.raw.writeHead).toHaveBeenCalledWith(200, expect.objectContaining({ "Content-Type": "text/event-stream" }));
		expect(hub.clientCount()).toBe(2);
		expect(vi.getTimerCount()).toBe(1);

		hub.tap("state:changed", undefined);
		hub.tap("terminals:data", { data: "rm -rf" });
		expect(a.raw.writes).not.toContain(`data: ${JSON.stringify({ type: "resync" })}\n\n`);
		vi.advanceTimersByTime(0);
		expect(a.raw.writes).toContain(`data: ${JSON.stringify({ type: "resync" })}\n\n`);
		expect(a.raw.writes.join("")).not.toContain("rm -rf");

		vi.advanceTimersByTime(1_000);
		expect(b.raw.writes).toContain(": ping\n\n");

		a.request.raw.emit("close");
		expect(hub.clientCount()).toBe(1);

		hub.closeAll();
		expect(b.raw.destroyed).toBe(true);
		expect(hub.clientCount()).toBe(0);
		expect(vi.getTimerCount()).toBe(0);
	});
});
