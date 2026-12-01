import { useSessionsStore } from "../stores/useSessionsStore";
import { useSessionGroupsStore } from "../stores/useSessionGroupsStore";
import { useUndoStore, type UndoEntry } from "../stores/useUndoStore";
import { runBackgroundTask } from "../../background-tasks/stores/useBackgroundTasksStore";
import type { RestoreDeletedResult } from "@shared/claude-sessions/undo";

/** How long the restored sidebar row stays washed in accent. */
const FLASH_MS = 1200;

/** Minimal shape of react-router's `navigate`, so this file stays hook-free. */
type NavigateFn = (to: string) => void;

/**
 * Draw the eye to the row that just came back.
 *
 * Navigation already proves the restore worked; this answers the other
 * question — *where did it land?* The sidebar sorts by recency, so a restored
 * session reappears in its original slot, which can be well off-screen in a
 * long list.
 */
function flashRow(sessionId: string): void {
	const undo = useUndoStore.getState();
	undo.setFlash(sessionId);
	setTimeout(() => {
		// Guard against a second restore having claimed the flash in the
		// meantime — clearing unconditionally would cut the newer one short.
		if (useUndoStore.getState().flashSessionId === sessionId) {
			useUndoStore.getState().setFlash(null);
		}
	}, FLASH_MS);
}

export function restoreEntry(entry: UndoEntry, navigate: NavigateFn): void {
	let restored: RestoreDeletedResult | null = null;

	runBackgroundTask({
		label: `Restoring ${entry.title}`,
		run: async () => {
			restored = await window.claude.restoreDeletedSession(entry.id);
		},
		onSuccess: () => {
			if (!restored) return;
			const { session, group } = restored;
			if (group) useSessionGroupsStore.getState().upsert(group);
			useSessionsStore.getState().restoreSession(session);
			navigate(`/sessions/${session.id}`);
			flashRow(session.id);
		},
	});
}

/**
 * Restore the most recent entry. One undo step = one destroyed session, so
 * pressing repeatedly walks back through the buffer newest-first — the
 * behaviour every text editor has trained people to expect.
 *
 * No-op on an empty buffer, which is what lets the hotkey fall through
 * untouched when there's nothing to undo.
 */
export function undoMostRecent(navigate: NavigateFn): void {
	const entry = useUndoStore.getState().entries[0];
	if (!entry) return;
	restoreEntry(entry, navigate);
}
