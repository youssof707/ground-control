import { runBackgroundTask } from "../../background-tasks/stores/useBackgroundTasksStore";
import { useSessionsStore } from "../stores/useSessionsStore";
import { usePermissionsStore } from "../stores/usePermissionsStore";

export async function deleteSessionOnMain(
	sessionId: string,
	title: string,
	worktreeDeleted = false,
): Promise<void> {
	const { hookRunning } = await window.claude.deleteSession(
		sessionId,
		worktreeDeleted,
	);
	if (hookRunning) {
		runBackgroundTask({
			label: `Distilling ${title}`,
			run: () => window.claude.awaitDeleteHook(sessionId),
		});
	}
}

export async function deleteSessionWithUndo(
	sessionId: string,
	worktreeDeleted = false,
): Promise<void> {
	const title =
		useSessionsStore.getState().sessions[sessionId]?.title ?? "session";
	await deleteSessionOnMain(sessionId, title, worktreeDeleted);
	useSessionsStore.getState().removeSession(sessionId);
	usePermissionsStore.getState().removeBySessionId(sessionId);
}
