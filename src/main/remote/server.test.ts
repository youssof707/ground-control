import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";
import { createEventHub } from "./events";
import { NEW_SESSION_TITLE, START_TIMEOUT_MS } from "./routes/sessions";
import { PLAN_DENY_MESSAGE, QUESTION_DENY_MESSAGE, TOOL_DENY_MESSAGE } from "./routes/permissions";
import { buildRemoteServer } from "./server";
import { makeSchedule, makeSession, makeWorld, userMessage, type FakeWorld } from "./testDeps";

const TOKEN = "test-token-abcdefghijklmnopqrstuvwxyz0123456";
const PEER = "100.101.1.2";
const auth = { authorization: `Bearer ${TOKEN}` };

let world: FakeWorld;
let app: FastifyInstance;

function call(
	method: "GET" | "POST" | "PUT" | "PATCH" | "DELETE",
	url: string,
	body?: unknown,
	headers: Record<string, string> = auth,
	remoteAddress = PEER,
) {
	return app.inject({
		method,
		url,
		headers: body === undefined ? headers : { ...headers, "content-type": "application/json" },
		payload: body === undefined ? undefined : JSON.stringify(body),
		remoteAddress,
	});
}

beforeEach(async () => {
	world = makeWorld();
	app = buildRemoteServer({
		deps: world.deps,
		hub: createEventHub(world.deps),
		token: TOKEN,
		tailnetIp: "100.64.0.9",
	});
	await app.ready();
});

afterEach(async () => {
	await app.close();
});

describe("access control", () => {
	it("rejects peers outside the tailnet with 403 before checking auth", async () => {
		for (const addr of ["127.0.0.1", "192.168.1.10", "100.128.0.1", "::1"]) {
			const res = await call("GET", "/v1/info", undefined, auth, addr);
			expect(res.statusCode).toBe(403);
			expect(res.json()).toEqual({ error: "Forbidden" });
		}
	});

	it("accepts a mapped IPv6 tailnet peer", async () => {
		const res = await call("GET", "/v1/info", undefined, auth, "::ffff:100.70.0.1");
		expect(res.statusCode).toBe(200);
	});

	it("requires the bearer token", async () => {
		expect((await call("GET", "/v1/info", undefined, {})).statusCode).toBe(401);
		expect((await call("GET", "/v1/info", undefined, { authorization: "Bearer nope" })).statusCode).toBe(401);
		expect((await call("GET", "/v1/info", undefined, { authorization: `Bearer ${TOKEN}x` })).statusCode).toBe(401);
		expect((await call("GET", "/v1/info", undefined, { authorization: TOKEN })).statusCode).toBe(401);
		expect((await call("GET", "/nope", undefined, {})).statusCode).toBe(401);
		const ok = await call("GET", "/v1/info");
		expect(ok.statusCode).toBe(200);
		expect(ok.json()).toEqual({ name: "Test Mac", version: "1.2.3", tailnetIp: "100.64.0.9" });
	});

	it("returns {error} for unknown routes and bad JSON", async () => {
		const missing = await call("GET", "/v1/nope");
		expect(missing.statusCode).toBe(404);
		expect(missing.json()).toEqual({ error: "Not found" });
		const bad = await app.inject({
			method: "POST",
			url: "/v1/sessions/s1/messages",
			headers: { ...auth, "content-type": "application/json" },
			payload: "{not json",
			remoteAddress: PEER,
		});
		expect(bad.statusCode).toBe(400);
		expect(bad.json()).toHaveProperty("error");
	});
});

describe("sessions", () => {
	it("lists sessions without sidequests, newest first, with pending counts", async () => {
		world.sessions.set("old", makeSession({ id: "old", createdAt: 1 }));
		world.sessions.set("new", makeSession({ id: "new", createdAt: 50 }));
		world.sessions.set("sq", makeSession({ id: "sq", createdAt: 99, sidequestParentId: "new" }));
		world.live.set("new", makeSession({ id: "new", createdAt: 50, status: "running" }));
		world.pending.push({ requestId: "r", sessionId: "new", toolName: "Bash", input: {}, createdAt: 1 });
		const res = await call("GET", "/v1/sessions");
		expect(res.statusCode).toBe(200);
		const { sessions } = res.json();
		expect(sessions.map((s: { id: string }) => s.id)).toEqual(["new", "old"]);
		expect(sessions[0]).toMatchObject({ status: "running", pendingPermissions: 1 });
	});

	it("returns a projected transcript", async () => {
		world.sessions.set("s1", makeSession({ messages: [userMessage("u1", "hello")] }));
		const res = await call("GET", "/v1/sessions/s1/transcript");
		expect(res.json()).toEqual({ items: [{ id: "u1", ts: 2_000, kind: "user", text: "hello" }] });
		expect((await call("GET", "/v1/sessions/zzz/transcript")).statusCode).toBe(404);
	});

	it("starts a session in a known workspace and sends the prompt", async () => {
		world.manager.run.mockImplementation(async (input: { cwd: string; title: string }) => {
			const session = makeSession({ id: "fresh", cwd: input.cwd, title: input.title, status: "idle" });
			world.sessions.set("fresh", session);
			world.live.set("fresh", session);
			world.emit("session:started", session);
			return new Promise(() => undefined);
		});
		const res = await call("POST", "/v1/sessions", { cwd: "/Users/me/proj", prompt: "Do it", mode: "acceptEdits" });
		expect(res.statusCode).toBe(200);
		expect(res.json().session).toMatchObject({ id: "fresh", cwd: "/Users/me/proj" });
		expect(world.manager.run).toHaveBeenCalledWith(
			expect.objectContaining({ title: NEW_SESSION_TITLE, cwd: "/Users/me/proj", mode: "acceptEdits" }),
		);
		expect(world.manager.pushUserMessage).toHaveBeenCalledWith(
			"fresh",
			[{ type: "text", text: "Do it" }],
			{ broadcast: true },
		);
		expect(world.taps.size).toBe(0);
	});

	it("refuses unknown workspaces and missing folders", async () => {
		const unknown = await call("POST", "/v1/sessions", { cwd: "/etc", prompt: "x", mode: "plan" });
		expect(unknown.statusCode).toBe(400);
		world.directoryExists.mockResolvedValueOnce(false);
		const gone = await call("POST", "/v1/sessions", { cwd: "/Users/me/proj", prompt: "x", mode: "plan" });
		expect(gone.statusCode).toBe(400);
		const invalid = await call("POST", "/v1/sessions", { cwd: "/Users/me/proj", prompt: "", mode: "plan" });
		expect(invalid.statusCode).toBe(400);
		expect(world.manager.run).not.toHaveBeenCalled();
	});

	it("reports a session that fails to start", async () => {
		world.manager.run.mockRejectedValueOnce(new Error("spawn failed"));
		const res = await call("POST", "/v1/sessions", { cwd: "/Users/me/proj", prompt: "x", mode: "plan" });
		expect(res.statusCode).toBe(500);
		expect(res.json()).toEqual({ error: "spawn failed" });
		expect(START_TIMEOUT_MS).toBeGreaterThan(0);
	});

	it("resumes a closed session before sending a message", async () => {
		world.sessions.set("s1", makeSession({ sdkSessionId: "sdk-1" }));
		const res = await call("POST", "/v1/sessions/s1/messages", { text: "more" });
		expect(res.statusCode).toBe(204);
		expect(world.manager.resume).toHaveBeenCalledWith("s1");
		expect(world.manager.pushUserMessage).toHaveBeenCalledWith("s1", [{ type: "text", text: "more" }], { broadcast: true });
	});

	it("sends straight to a live session and refuses unresumable ones", async () => {
		world.sessions.set("s1", makeSession());
		world.live.set("s1", makeSession({ status: "idle" }));
		expect((await call("POST", "/v1/sessions/s1/messages", { text: "hi" })).statusCode).toBe(204);
		expect(world.manager.resume).not.toHaveBeenCalled();
		world.sessions.set("s2", makeSession({ id: "s2" }));
		expect((await call("POST", "/v1/sessions/s2/messages", { text: "hi" })).statusCode).toBe(409);
		expect((await call("POST", "/v1/sessions/nope/messages", { text: "hi" })).statusCode).toBe(404);
		expect((await call("POST", "/v1/sessions/s1/messages", { text: "" })).statusCode).toBe(400);
	});

	it("sends images before the text, and images alone", async () => {
		world.sessions.set("s1", makeSession());
		world.live.set("s1", makeSession({ status: "idle" }));
		const image = { mediaType: "image/jpeg", data: "aGVsbG8=" };
		const both = await call("POST", "/v1/sessions/s1/messages", { text: " look ", images: [image] });
		expect(both.statusCode).toBe(204);
		expect(world.manager.pushUserMessage).toHaveBeenLastCalledWith(
			"s1",
			[
				{ type: "image", source: { type: "base64", media_type: "image/jpeg", data: "aGVsbG8=" } },
				{ type: "text", text: "look" },
			],
			{ broadcast: true },
		);
		expect((await call("POST", "/v1/sessions/s1/messages", { images: [image] })).statusCode).toBe(204);
		expect(world.manager.pushUserMessage).toHaveBeenLastCalledWith(
			"s1",
			[{ type: "image", source: { type: "base64", media_type: "image/jpeg", data: "aGVsbG8=" } }],
			{ broadcast: true },
		);
		const badType = { mediaType: "image/tiff", data: "aGVsbG8=" };
		expect((await call("POST", "/v1/sessions/s1/messages", { images: [badType] })).statusCode).toBe(400);
		expect((await call("POST", "/v1/sessions/s1/messages", { text: " ", images: [] })).statusCode).toBe(400);
	});

	it("accepts image messages larger than the default body limit", async () => {
		world.sessions.set("s1", makeSession());
		world.live.set("s1", makeSession({ status: "idle" }));
		const data = "A".repeat(2 * 1024 * 1024);
		const res = await call("POST", "/v1/sessions/s1/messages", { images: [{ mediaType: "image/png", data }] });
		expect(res.statusCode).toBe(204);
	});

	it("renames a session", async () => {
		world.sessions.set("s1", makeSession());
		const res = await call("PATCH", "/v1/sessions/s1", { title: "  New name " });
		expect(res.statusCode).toBe(204);
		expect(world.renameSession).toHaveBeenCalledWith("s1", "New name");
		expect((await call("PATCH", "/v1/sessions/s1", { title: "   " })).statusCode).toBe(400);
		const long = await call("PATCH", "/v1/sessions/s1", { title: `${"a".repeat(199)} ${"b".repeat(50)}` });
		expect(long.statusCode).toBe(204);
		expect(world.renameSession).toHaveBeenLastCalledWith("s1", "a".repeat(199));
		expect((await call("PATCH", "/v1/sessions/nope", { title: "x" })).statusCode).toBe(404);
	});

	it("deletes a session but never a sidequest", async () => {
		world.sessions.set("s1", makeSession());
		world.sessions.set("sq", makeSession({ id: "sq", sidequestParentId: "s1" }));
		expect((await call("DELETE", "/v1/sessions/s1")).statusCode).toBe(204);
		expect(world.deleteSession).toHaveBeenCalledWith("s1");
		expect((await call("DELETE", "/v1/sessions/sq")).statusCode).toBe(404);
		expect((await call("DELETE", "/v1/sessions/nope")).statusCode).toBe(404);
		expect(world.deleteSession).toHaveBeenCalledTimes(1);
	});

	it("reports a session's group and worktree", async () => {
		world.groups.set("g1", { id: "g1", name: "Infra", color: "blue", createdAt: 7, collapsed: false });
		world.worktrees.set("w1", {
			id: "w1",
			displayName: "spike",
			color: "red",
			baseDir: "/Users/me/proj",
			worktreePath: "/tmp/w1",
			branch: "spike",
			createdAt: 1,
			sessionIds: ["b"],
		});
		world.sessions.set("a", makeSession({ id: "a", groupId: "g1" }));
		world.sessions.set("b", makeSession({ id: "b", worktreeId: "w1" }));
		world.sessions.set("c", makeSession({ id: "c", groupId: "gone" }));
		const { sessions } = (await call("GET", "/v1/sessions")).json();
		const byId = Object.fromEntries(sessions.map((s: { id: string }) => [s.id, s]));
		expect(byId.a.group).toEqual({ id: "g1", name: "Infra", color: "blue", createdAt: 7 });
		expect(byId.a.worktree).toBeNull();
		expect(byId.b.worktree).toEqual({ id: "w1", name: "spike", baseDir: "/Users/me/proj", color: "red" });
		expect(byId.c.group).toBeNull();
	});

	it("takes a live session's group from the store", async () => {
		world.groups.set("g1", { id: "g1", name: "Infra", color: "blue", createdAt: 7, collapsed: false });
		world.sessions.set("a", makeSession({ id: "a", groupId: "g1" }));
		world.live.set("a", makeSession({ id: "a", groupId: undefined }));
		world.sessions.set("b", makeSession({ id: "b" }));
		world.live.set("b", makeSession({ id: "b", groupId: "g1" }));
		const { sessions } = (await call("GET", "/v1/sessions")).json();
		const byId = Object.fromEntries(sessions.map((s: { id: string }) => [s.id, s]));
		expect(byId.a.group?.id).toBe("g1");
		expect(byId.b.group).toBeNull();
	});

	it("resumes a closed session only once for concurrent sends", async () => {
		world.sessions.set("s1", makeSession({ sdkSessionId: "sdk-1" }));
		let finish!: () => void;
		world.manager.resume.mockImplementationOnce(
			() => new Promise<void>((resolve) => {
				finish = resolve;
			}),
		);
		const first = call("POST", "/v1/sessions/s1/messages", { text: "a" });
		const second = call("POST", "/v1/sessions/s1/messages", { text: "b" });
		await vi.waitFor(() => expect(world.manager.resume).toHaveBeenCalled());
		finish();
		expect((await first).statusCode).toBe(204);
		expect((await second).statusCode).toBe(204);
		expect(world.manager.resume).toHaveBeenCalledTimes(1);
		expect(world.manager.pushUserMessage).toHaveBeenCalledTimes(2);
	});

	it("holds the desktop queue, then interrupts without keeping background tasks", async () => {
		world.sessions.set("s1", makeSession());
		world.sessions.set("s2", makeSession({ id: "s2" }));
		expect((await call("POST", "/v1/sessions/s2/interrupt")).statusCode).toBe(204);
		expect(world.holdQueuedMessages).not.toHaveBeenCalled();
		expect(world.manager.interrupt).not.toHaveBeenCalled();
		world.live.set("s1", makeSession({ status: "running" }));
		const res = await call("POST", "/v1/sessions/s1/interrupt");
		expect(res.statusCode).toBe(204);
		expect(world.holdQueuedMessages).toHaveBeenCalledWith("s1");
		expect(world.manager.interrupt).toHaveBeenCalledWith("s1", { keepBackgroundTasks: false });
		expect(world.holdQueuedMessages.mock.invocationCallOrder[0]).toBeLessThan(
			world.manager.interrupt.mock.invocationCallOrder[0],
		);
		const withEmptyJson = await app.inject({
			method: "POST",
			url: "/v1/sessions/s1/interrupt",
			headers: { ...auth, "content-type": "application/json" },
			payload: "",
			remoteAddress: PEER,
		});
		expect(withEmptyJson.statusCode).toBe(204);
	});
});

describe("permissions", () => {
	beforeEach(() => {
		world.pending.push(
			{ requestId: "tool", sessionId: "s1", toolName: "Bash", input: { command: "ls" }, createdAt: 1 },
			{ requestId: "plan", sessionId: "s1", toolName: "ExitPlanMode", input: { plan: "# Plan" }, createdAt: 2 },
			{
				requestId: "q",
				sessionId: "s1",
				toolName: "AskUserQuestion",
				input: { questions: [{ question: "Color?", header: "C", options: [] }] },
				createdAt: 3,
			},
		);
	});

	it("lists pending requests with their kind", async () => {
		const { requests } = (await call("GET", "/v1/permissions")).json();
		expect(requests.map((r: { kind: string }) => r.kind)).toEqual(["tool", "plan", "question"]);
		expect(requests[1].input.plan).toBe("# Plan");
	});

	it("allows a tool and approves a plan without rewriting input", async () => {
		expect((await call("POST", "/v1/permissions/tool", { behavior: "allow" })).statusCode).toBe(204);
		expect(world.broker.respond).toHaveBeenLastCalledWith({ requestId: "tool", behavior: "allow" });
		expect((await call("POST", "/v1/permissions/plan", { behavior: "allow" })).statusCode).toBe(204);
		expect(world.broker.respond).toHaveBeenLastCalledWith({ requestId: "plan", behavior: "allow" });
	});

	it("answers a question by merging answers into the input", async () => {
		const res = await call("POST", "/v1/permissions/q", { behavior: "allow", answers: { "Color?": "Blue" } });
		expect(res.statusCode).toBe(204);
		expect(world.broker.respond).toHaveBeenLastCalledWith({
			requestId: "q",
			behavior: "allow",
			updatedInput: {
				questions: [{ question: "Color?", header: "C", options: [] }],
				answers: { "Color?": "Blue" },
			},
		});
	});

	it("requires answers for a question", async () => {
		expect((await call("POST", "/v1/permissions/q", { behavior: "allow" })).statusCode).toBe(400);
	});

	it("denies with the given or default message", async () => {
		await call("POST", "/v1/permissions/plan", { behavior: "deny" });
		expect(world.broker.respond).toHaveBeenLastCalledWith({ requestId: "plan", behavior: "deny", message: PLAN_DENY_MESSAGE });
		await call("POST", "/v1/permissions/tool", { behavior: "deny", message: "  no  " });
		expect(world.broker.respond).toHaveBeenLastCalledWith({ requestId: "tool", behavior: "deny", message: "no" });
		expect(TOOL_DENY_MESSAGE).toBeTruthy();
		expect(world.manager.interrupt).not.toHaveBeenCalled();
	});

	it("stops the session when a question is denied, like the desktop card", async () => {
		world.live.set("s1", makeSession({ status: "running" }));
		expect((await call("POST", "/v1/permissions/q", { behavior: "deny" })).statusCode).toBe(204);
		expect(world.broker.respond).toHaveBeenLastCalledWith({ requestId: "q", behavior: "deny", message: QUESTION_DENY_MESSAGE });
		expect(world.holdQueuedMessages).toHaveBeenCalledWith("s1");
		expect(world.manager.interrupt).toHaveBeenCalledWith("s1", { keepBackgroundTasks: false });
	});

	it("404s for an unknown request and 400s for a bad body", async () => {
		expect((await call("POST", "/v1/permissions/missing", { behavior: "allow" })).statusCode).toBe(404);
		expect((await call("POST", "/v1/permissions/tool", { behavior: "maybe" })).statusCode).toBe(400);
	});
});

describe("workspaces and schedules", () => {
	it("lists workspaces most recent first, starting with the last used one", async () => {
		world.sessions.set("a", makeSession({ id: "a", cwd: "/x/alpha", createdAt: 10 }));
		world.sessions.set("b", makeSession({ id: "b", cwd: "/x/beta", createdAt: 20 }));
		world.sessions.set("c", makeSession({ id: "c", cwd: "/Users/me/proj", createdAt: 5 }));
		const { workspaces } = (await call("GET", "/v1/workspaces")).json();
		expect(workspaces).toEqual([
			{ cwd: "/Users/me/proj", folderName: "proj" },
			{ cwd: "/x/beta", folderName: "beta" },
			{ cwd: "/x/alpha", folderName: "alpha" },
		]);
	});

	it("lists schedules with running state", async () => {
		world.schedules.push(makeSchedule({ lastSessionId: "run1" }));
		world.live.set("run1", makeSession({ id: "run1", status: "running" }));
		const { schedules } = (await call("GET", "/v1/schedules")).json();
		expect(schedules).toEqual([expect.objectContaining({ id: "sch1", running: true, timingLabel: "Every hour" })]);
	});

	it("runs a schedule now and toggles it", async () => {
		world.schedules.push(makeSchedule());
		expect((await call("POST", "/v1/schedules/sch1/run")).statusCode).toBe(204);
		expect(world.runSchedule).toHaveBeenCalledWith("sch1");
		expect((await call("POST", "/v1/schedules/sch1/enabled", { enabled: false })).statusCode).toBe(204);
		expect(world.setScheduleEnabled).toHaveBeenCalledWith("sch1", false);
		world.setScheduleEnabled.mockRejectedValueOnce(new Error("This time has passed."));
		const conflict = await call("POST", "/v1/schedules/sch1/enabled", { enabled: true });
		expect(conflict.statusCode).toBe(409);
		expect(conflict.json()).toEqual({ error: "This time has passed." });
		expect((await call("POST", "/v1/schedules/nope/run")).statusCode).toBe(404);
		expect((await call("POST", "/v1/schedules/sch1/enabled", { enabled: "yes" })).statusCode).toBe(400);
	});

	it("creates, edits and deletes a schedule", async () => {
		const input = {
			prompt: "Check CI",
			cwd: "/Users/me/proj",
			kind: { type: "daily", minuteOfDay: 540 },
			babysit: {
				plan: { action: "none" },
				permission: { action: "approve" },
				question: { action: "none" },
				keepAwake: false,
				autoResume: true,
			},
		};
		const created = await call("POST", "/v1/schedules", input);
		expect(created.statusCode).toBe(200);
		expect(created.json().schedule).toEqual(
			expect.objectContaining({ id: "sch-new", prompt: "Check CI", folderName: "proj" }),
		);
		expect((await call("POST", "/v1/schedules", { ...input, prompt: "" })).statusCode).toBe(400);
		const edited = await call("PUT", "/v1/schedules/sch-new", { ...input, title: "CI" });
		expect(edited.statusCode).toBe(200);
		expect(world.updateSchedule).toHaveBeenCalledWith("sch-new", expect.objectContaining({ title: "CI" }));
		expect((await call("PUT", "/v1/schedules/nope", input)).statusCode).toBe(404);
		expect((await call("DELETE", "/v1/schedules/sch-new")).statusCode).toBe(204);
		expect(world.removeSchedule).toHaveBeenCalledWith("sch-new");
	});

	it("stops a run, clears status and sets always show", async () => {
		world.schedules.push(makeSchedule({ lastSessionId: "run1" }));
		expect((await call("POST", "/v1/schedules/sch1/stop")).statusCode).toBe(204);
		expect(world.stopScheduledRun).toHaveBeenCalledWith("run1");
		expect((await call("POST", "/v1/schedules/sch1/clear-status")).statusCode).toBe(204);
		expect(world.clearScheduleStatus).toHaveBeenCalledWith("sch1");
		expect((await call("POST", "/v1/schedules/sch1/always-show", { alwaysShowStatus: true })).statusCode).toBe(204);
		expect(world.setScheduleAlwaysShow).toHaveBeenCalledWith("sch1", true);
		world.schedules.push(makeSchedule({ id: "idle" }));
		expect((await call("POST", "/v1/schedules/idle/stop")).statusCode).toBe(409);
	});

	it("serves schedule defaults and models", async () => {
		expect((await call("GET", "/v1/schedules/defaults")).json()).toEqual(
			expect.objectContaining({ defaultCwd: "/Users/me/proj" }),
		);
		expect((await call("GET", "/v1/models")).json().models).toHaveLength(1);
	});
});
