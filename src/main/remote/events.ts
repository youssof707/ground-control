import type { ServerResponse } from "node:http";
import type { FastifyReply, FastifyRequest } from "fastify";
import type {
	ClaudeSession,
	SessionMessage,
	SessionStatus,
} from "../../shared/schemas/claude_session";
import { QUEUE_CHANGED_CHANNEL, type RemoteEvent } from "../../shared/remote";
import { projectMessage, type ProjectionContext } from "./projection";
import { listPermissions, listScheduleSummaries, sessionSummary } from "./views";
import type { BroadcastTap, RemoteDeps } from "./types";

export const SSE_PING_MS = 15_000;
const TOOL_NAME_CACHE_MAX = 500;

const TERMINAL_CHANNELS: Record<string, SessionStatus> = {
	"session:done": "done",
	"session:errored": "errored",
	"session:cancelled": "cancelled",
	"session:usage_limit": "usage_limit",
};

function isRecord(value: unknown): value is Record<string, unknown> {
	return typeof value === "object" && value !== null && !Array.isArray(value);
}

function sessionIdOf(channel: string, payload: unknown): string | null {
	if (!isRecord(payload)) return null;
	const raw = channel === "session:started" ? payload.id : payload.sessionId;
	return typeof raw === "string" && raw.length > 0 ? raw : null;
}

function overlayOf(channel: string, payload: Record<string, unknown>): Partial<ClaudeSession> {
	const terminal = TERMINAL_CHANNELS[channel];
	if (terminal) return { status: terminal };
	const overlay: Partial<ClaudeSession> = {};
	if (channel === "session:status" && typeof payload.status === "string") {
		overlay.status = payload.status as SessionStatus;
	}
	if (channel === "session:patch") {
		if (typeof payload.title === "string") overlay.title = payload.title;
		if (payload.mode === "plan" || payload.mode === "acceptEdits") overlay.mode = payload.mode;
		if ("model" in payload) {
			overlay.model = typeof payload.model === "string" ? payload.model : undefined;
		}
		if (typeof payload.modelChangedAt === "number") overlay.modelChangedAt = payload.modelChangedAt;
		if (typeof payload.contextTokens === "number") overlay.contextTokens = payload.contextTokens;
		if (isRecord(payload.usage)) overlay.usage = payload.usage as ClaudeSession["usage"];
	}
	return overlay;
}

function rememberToolNames(ctx: ProjectionContext): void {
	while (ctx.toolNames.size > TOOL_NAME_CACHE_MAX) {
		const oldest = ctx.toolNames.keys().next().value;
		if (oldest === undefined) break;
		ctx.toolNames.delete(oldest);
	}
}

function sessionEvents(
	deps: RemoteDeps,
	channel: string,
	payload: unknown,
): RemoteEvent[] {
	const id = sessionIdOf(channel, payload);
	if (!id || !isRecord(payload)) return [];
	const tasks =
		channel === "session:tasks" && Array.isArray(payload.tasks) ? payload.tasks.length : undefined;
	const summary = sessionSummary(deps, id, overlayOf(channel, payload), undefined, tasks);
	if (!summary) return [];
	const events: RemoteEvent[] = [{ type: "session", session: summary }];
	if (summary.isScheduled) {
		events.push({ type: "schedules", schedules: listScheduleSummaries(deps) });
	}
	return events;
}

function transcriptEvents(
	deps: RemoteDeps,
	payload: unknown,
	ctx: ProjectionContext,
): RemoteEvent[] {
	if (!isRecord(payload)) return [];
	const sessionId = payload.sessionId;
	if (typeof sessionId !== "string" || deps.manager.isSidequest(sessionId)) return [];
	const message = payload.message as SessionMessage | undefined;
	if (!isRecord(message) || typeof message.id !== "string") return [];
	const items = projectMessage(message, ctx);
	rememberToolNames(ctx);
	return items.map((item) => ({ type: "transcript", sessionId, item }));
}

function permissionEvents(
	deps: RemoteDeps,
	channel: string,
	payload: unknown,
	ctx: ProjectionContext,
): RemoteEvent[] {
	const known = (ctx.permissionSessions ??= new Map());
	let sessionId: string | undefined;
	if (isRecord(payload)) {
		if (channel === "permission:request" && typeof payload.sessionId === "string") {
			sessionId = payload.sessionId;
		} else if (typeof payload.requestId === "string") {
			sessionId = known.get(payload.requestId);
		}
	}
	const requests = listPermissions(deps);
	known.clear();
	for (const r of requests) known.set(r.requestId, r.sessionId);
	const events: RemoteEvent[] = [{ type: "permissions", requests }];
	const summary = sessionId ? sessionSummary(deps, sessionId) : null;
	if (summary) events.push({ type: "session", session: summary });
	return events;
}

function queueEvents(deps: RemoteDeps, payload: unknown): RemoteEvent[] {
	if (!isRecord(payload) || typeof payload.sessionId !== "string") return [];
	const sessionId = payload.sessionId;
	return [{ type: "queue", sessionId, ...deps.queueOf(sessionId) }];
}

export function translateBroadcast(
	deps: RemoteDeps,
	channel: string,
	payload: unknown,
	ctx: ProjectionContext = { toolNames: new Map() },
): RemoteEvent[] {
	try {
		switch (channel) {
			case "session:started":
			case "session:status":
			case "session:patch":
			case "session:done":
			case "session:errored":
			case "session:cancelled":
			case "session:usage_limit":
			case "session:tasks":
			case "babysit:changed":
				return sessionEvents(deps, channel, payload);
			case "session:message":
				return transcriptEvents(deps, payload, ctx);
			case "permission:request":
			case "permission:resolved":
				return permissionEvents(deps, channel, payload, ctx);
			case "schedules:changed":
				return [{ type: "schedules", schedules: listScheduleSummaries(deps) }];
			case "state:changed":
				return [{ type: "resync" }];
			case QUEUE_CHANGED_CHANNEL:
				return queueEvents(deps, payload);
			default:
				return [];
		}
	} catch (err) {
		console.warn(`[remote] could not translate ${channel}:`, err);
		return [];
	}
}

export interface EventHub {
	tap: BroadcastTap;
	attach(request: FastifyRequest, reply: FastifyReply): void;
	clientCount(): number;
	closeAll(): void;
}

export function createEventHub(
	deps: RemoteDeps,
	options: { pingMs?: number } = {},
): EventHub {
	const pingMs = options.pingMs ?? SSE_PING_MS;
	const clients = new Set<ServerResponse>();
	const ctx: ProjectionContext = { toolNames: new Map() };
	let pingTimer: NodeJS.Timeout | null = null;
	let queued: Array<[string, unknown]> = [];
	let flushHandle: NodeJS.Immediate | null = null;

	const stopPing = () => {
		if (pingTimer) clearInterval(pingTimer);
		pingTimer = null;
	};

	const drop = (res: ServerResponse) => {
		clients.delete(res);
		if (clients.size === 0) stopPing();
	};

	const write = (res: ServerResponse, chunk: string) => {
		if (res.destroyed || res.writableEnded) {
			drop(res);
			return;
		}
		try {
			res.write(chunk);
		} catch {
			drop(res);
			res.destroy();
		}
	};

	const flush = () => {
		flushHandle = null;
		const batch = queued;
		queued = [];
		if (clients.size === 0) return;
		let chunk = "";
		try {
			chunk = batch
				.flatMap(([channel, payload]) => translateBroadcast(deps, channel, payload, ctx))
				.map((e) => `data: ${JSON.stringify(e)}\n\n`)
				.join("");
		} catch (err) {
			console.warn("[remote] could not encode events:", err);
			return;
		}
		if (!chunk) return;
		for (const res of [...clients]) write(res, chunk);
	};

	const startPing = () => {
		if (pingTimer) return;
		pingTimer = setInterval(() => {
			for (const res of [...clients]) write(res, ": ping\n\n");
		}, pingMs);
		pingTimer.unref?.();
	};

	return {
		tap: (channel, payload) => {
			if (clients.size === 0) return;
			queued.push([channel, payload]);
			if (!flushHandle) flushHandle = setImmediate(flush);
		},
		attach: (request, reply) => {
			reply.hijack();
			const res = reply.raw;
			res.writeHead(200, {
				"Content-Type": "text/event-stream",
				"Cache-Control": "no-cache, no-transform",
				Connection: "keep-alive",
				"X-Accel-Buffering": "no",
			});
			res.write(": connected\n\n");
			clients.add(res);
			startPing();
			const onClose = () => drop(res);
			request.raw.on("close", onClose);
			res.on("close", onClose);
			res.on("error", onClose);
		},
		clientCount: () => clients.size,
		closeAll: () => {
			for (const res of [...clients]) {
				clients.delete(res);
				res.destroy();
			}
			stopPing();
			if (flushHandle) clearImmediate(flushHandle);
			flushHandle = null;
			queued = [];
		},
	};
}
