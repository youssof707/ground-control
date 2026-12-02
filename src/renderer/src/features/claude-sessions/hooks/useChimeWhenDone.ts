import { useEffect } from "react";
import type { SessionStatus } from "@shared/claude-sessions/types";
import { useSessionsStore } from "../stores/useSessionsStore";
import { useQueuedMessagesStore } from "../stores/useQueuedMessagesStore";
import { useChimeWhenDoneStore } from "../stores/useChimeWhenDoneStore";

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
			const { armed, disarm } = useChimeWhenDoneStore.getState();
			for (const id of Object.keys(armed)) {
				const next = state.sessions[id];
				if (!next) {
					disarm(id);
					continue;
				}
				const prevStatus = prevState.sessions[id]?.status;
				if (prevStatus !== "running" || !DONE_STATUSES.has(next.status)) {
					continue;
				}
				if (hasMoreWork(id)) continue;
				disarm(id);
				window.claude.playChime();
			}
		});
	}, []);
}
