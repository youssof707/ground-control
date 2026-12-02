import { AUTO_RESUME_TEXT } from "../../shared/claude-sessions/transcript";
import type { SessionMessage } from "../../shared/schemas/claude_session";
import type { RemoteDeps } from "./types";

const TOOL_RESULT_WAIT_MS = 4000;

type Block = { type?: unknown; name?: unknown; id?: unknown; tool_use_id?: unknown };

function blocksOf(message: SessionMessage | undefined): Block[] {
	const content = message?.content as { message?: { content?: unknown } } | null | undefined;
	const raw = content?.message?.content;
	return Array.isArray(raw) ? (raw as Block[]) : [];
}

export function toolUseIds(deps: RemoteDeps, sessionId: string, toolName: string): Set<string> {
	const ids = new Set<string>();
	for (const m of deps.getStoredSession(sessionId)?.messages ?? []) {
		for (const block of blocksOf(m)) {
			if (block.type === "tool_use" && block.name === toolName && typeof block.id === "string") {
				ids.add(block.id);
			}
		}
	}
	return ids;
}

function answersTool(message: SessionMessage | undefined, ids: Set<string>): boolean {
	return blocksOf(message).some(
		(block) =>
			block.type === "tool_result" &&
			typeof block.tool_use_id === "string" &&
			ids.has(block.tool_use_id),
	);
}

function waitForToolResult(deps: RemoteDeps, sessionId: string, ids: Set<string>): Promise<void> {
	return new Promise((resolve) => {
		const finish = () => {
			clearTimeout(timer);
			off();
			resolve();
		};
		const off = deps.addBroadcastTap((channel, payload) => {
			if (channel !== "session:message") return;
			const p = payload as { sessionId?: unknown; message?: SessionMessage } | null;
			if (p?.sessionId === sessionId && answersTool(p.message, ids)) finish();
		});
		const timer = setTimeout(finish, TOOL_RESULT_WAIT_MS);
	});
}

export async function switchModelAndResume(
	deps: RemoteDeps,
	sessionId: string,
	model: string | undefined,
): Promise<void> {
	deps.holdQueuedMessages(sessionId);
	await deps.manager.interrupt(sessionId, { keepBackgroundTasks: true });
	await deps.manager.setModel(sessionId, model);
	deps.manager.pushUserMessage(sessionId, [{ type: "text", text: AUTO_RESUME_TEXT }], {
		broadcast: true,
	});
}

export async function resumeAfterToolResult(
	deps: RemoteDeps,
	sessionId: string,
	ids: Set<string>,
	model: string | undefined,
): Promise<void> {
	await waitForToolResult(deps, sessionId, ids);
	if (!deps.manager.getSession(sessionId)) {
		await deps.manager.setModel(sessionId, model);
		return;
	}
	await switchModelAndResume(deps, sessionId, model);
}
