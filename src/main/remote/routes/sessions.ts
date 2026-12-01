import type { FastifyInstance } from "fastify";
import {
	REMOTE_MESSAGE_BODY_LIMIT,
	RemoteRenameSessionBodySchema,
	RemoteSendMessageBodySchema,
	RemoteStartSessionBodySchema,
	type RemoteSendMessageBody,
} from "../../../shared/remote";
import type {
	ClaudeSession,
	UserContentBlock,
} from "../../../shared/schemas/claude_session";
import { HttpError, parseBody } from "../httpError";
import { projectTranscript } from "../projection";
import type { RemoteDeps } from "../types";
import {
	listDeletedSessions,
	listSessionSummaries,
	listWorkspaces,
	sessionSummary,
} from "../views";

export const NEW_SESSION_TITLE = "New session";
export const START_TIMEOUT_MS = 20_000;
const LATE_START_MS = 120_000;

type IdParams = { Params: { id: string } };

function requireSession(deps: RemoteDeps, id: string) {
	const stored = deps.getStoredSession(id);
	const live = deps.manager.getSession(id);
	const row = live ?? stored;
	if (!row || row.sidequestParentId || deps.manager.isSidequest(id)) {
		throw new HttpError(404, "Session not found");
	}
	return { stored, live };
}

function waitForNewSession(
	deps: RemoteDeps,
	cwd: string,
	start: () => Promise<unknown>,
	onLateStart: (session: ClaudeSession) => void,
): Promise<ClaudeSession> {
	const existing = new Set(deps.listSessions().map((s) => s.id));
	return new Promise<ClaudeSession>((resolve, reject) => {
		let phase: "waiting" | "late" | "done" = "waiting";
		const finish = () => {
			phase = "done";
			clearTimeout(timer);
			off();
		};
		const off = deps.addBroadcastTap((channel, payload) => {
			if (phase === "done" || channel !== "session:started") return;
			const s = payload as Partial<ClaudeSession> | null;
			if (!s || typeof s.id !== "string" || existing.has(s.id)) return;
			if (s.cwd !== cwd || s.sdkSessionId || s.title !== NEW_SESSION_TITLE) return;
			const wasLate = phase === "late";
			finish();
			if (wasLate) onLateStart(s as ClaudeSession);
			else resolve(s as ClaudeSession);
		});
		let timer = setTimeout(() => {
			if (phase !== "waiting") return;
			phase = "late";
			reject(new HttpError(504, "The session is taking a while to start. It will appear when ready."));
			timer = setTimeout(finish, LATE_START_MS);
		}, START_TIMEOUT_MS);
		start().catch((err: unknown) => {
			if (phase !== "waiting") {
				if (phase === "late") finish();
				return;
			}
			finish();
			reject(new HttpError(500, err instanceof Error ? err.message : "Could not start the session"));
		});
	});
}

export function messageBlocks(body: RemoteSendMessageBody): UserContentBlock[] {
	const blocks: UserContentBlock[] = body.images.map((image) => ({
		type: "image",
		source: { type: "base64", media_type: image.mediaType, data: image.data },
	}));
	const text = body.text.trim();
	if (text) blocks.push({ type: "text", text });
	return blocks;
}

export async function interruptSession(deps: RemoteDeps, id: string): Promise<void> {
	if (!deps.manager.getSession(id)) return;
	deps.holdQueuedMessages(id);
	await deps.manager.interrupt(id, { keepBackgroundTasks: false });
}

export function registerSessionRoutes(app: FastifyInstance, deps: RemoteDeps): void {
	const resuming = new Map<string, Promise<void>>();
	const resumeOnce = (id: string): Promise<void> => {
		const inFlight = resuming.get(id);
		if (inFlight) return inFlight;
		const next = deps.manager.resume(id).finally(() => resuming.delete(id));
		resuming.set(id, next);
		return next;
	};

	app.get("/v1/sessions", async () => ({ sessions: listSessionSummaries(deps) }));

	app.get("/v1/sessions/deleted", async () => ({ sessions: listDeletedSessions(deps) }));

	app.post<IdParams>("/v1/sessions/deleted/:id/restore", async (request) => {
		const id = request.params.id;
		if (!deps.listDeletedSessions().some((entry) => entry.id === id)) {
			throw new HttpError(404, "That session was already restored");
		}
		const restored = await deps.restoreDeletedSession(id);
		const summary = sessionSummary(deps, restored.id);
		if (!summary) throw new HttpError(500, "Session vanished after restoring");
		return { session: summary };
	});

	app.get<IdParams>("/v1/sessions/:id/transcript", async (request) => {
		const { stored } = requireSession(deps, request.params.id);
		return { items: projectTranscript(stored?.messages ?? []) };
	});

	app.post("/v1/sessions", { bodyLimit: REMOTE_MESSAGE_BODY_LIMIT }, async (request) => {
		const body = parseBody(RemoteStartSessionBodySchema, request.body);
		const known = listWorkspaces(deps).some((w) => w.cwd === body.cwd);
		if (!known) throw new HttpError(400, "cwd is not a known workspace");
		if (!(await deps.directoryExists(body.cwd))) {
			throw new HttpError(400, "That folder no longer exists");
		}
		const content = messageBlocks({ text: body.prompt, images: body.images });
		const sendPrompt = (session: ClaudeSession) =>
			deps.manager.pushUserMessage(session.id, content, { broadcast: true });
		const session = await waitForNewSession(
			deps,
			body.cwd,
			() =>
				deps.manager.run({
					title: NEW_SESSION_TITLE,
					cwd: body.cwd,
					mode: body.mode,
					model: deps.defaultModel(),
				}),
			sendPrompt,
		);
		sendPrompt(session);
		const summary = sessionSummary(deps, session.id);
		if (!summary) throw new HttpError(500, "Session vanished after starting");
		return { session: summary };
	});

	app.post<IdParams>(
		"/v1/sessions/:id/messages",
		{ bodyLimit: REMOTE_MESSAGE_BODY_LIMIT },
		async (request, reply) => {
			const body = parseBody(RemoteSendMessageBodySchema, request.body);
			const id = request.params.id;
			const { stored, live } = requireSession(deps, id);
			if (!live) {
				if (!stored?.sdkSessionId) {
					throw new HttpError(409, "This session can't be resumed");
				}
				await resumeOnce(id);
			}
			deps.manager.pushUserMessage(id, messageBlocks(body), {
				broadcast: true,
			});
			return reply.code(204).send();
		},
	);

	app.patch<IdParams>("/v1/sessions/:id", async (request, reply) => {
		const body = parseBody(RemoteRenameSessionBodySchema, request.body);
		requireSession(deps, request.params.id);
		await deps.renameSession(request.params.id, body.title);
		return reply.code(204).send();
	});

	app.delete<IdParams>("/v1/sessions/:id", async (request, reply) => {
		requireSession(deps, request.params.id);
		await deps.deleteSession(request.params.id);
		return reply.code(204).send();
	});

	app.post<IdParams>("/v1/sessions/:id/interrupt", async (request, reply) => {
		const id = request.params.id;
		requireSession(deps, id);
		await interruptSession(deps, id);
		return reply.code(204).send();
	});
}
