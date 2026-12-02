import { useEffect } from "react";
import type { SessionStatus } from "@shared/claude-sessions/types";
import { useSessionsStore } from "../stores/useSessionsStore";
import { useQueuedMessagesStore } from "../stores/useQueuedMessagesStore";

const DONE_STATUSES: ReadonlySet<SessionStatus> = new Set(["idle", "errored"]);

function hasMoreWork(sessionId: string): boolean {
	const { queuesBySession, heldSessions, pendingHandoff } =
		useQueuedMessagesStore.getState();
	return (
		(queuesBySession[sessionId]?.length ?? 0) > 0 ||
		!!heldSessions[sessionId] ||
		!!pendingHandoff[sessionId]
	);
}

export function useChimeWhenDone() {
	useEffect(() => {
		if (!window.claude) return;
		return useSessionsStore.subscribe((state, prevState) => {
			for (const [id, next] of Object.entries(state.sessions)) {
				if (!next.chimeWhenDone) continue;
				const prevStatus = prevState.sessions[id]?.status;
				if (prevStatus !== "running" || !DONE_STATUSES.has(next.status)) {
					continue;
				}
				if (hasMoreWork(id)) continue;
				window.claude.playChime();
			}
		});
	}, []);
}
