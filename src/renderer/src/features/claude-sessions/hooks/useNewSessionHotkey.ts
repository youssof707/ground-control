import { useEffect, useRef } from "react";
import { useMatch, useNavigate } from "react-router-dom";
import {
	startNewSessionDraft,
	startNewSessionDraftInCwd,
} from "../lib/sessionStartActions";
import { useSessionsStore } from "../stores/useSessionsStore";
import { useSettingsStore } from "../stores/useSettingsStore";
import { isSourceControlModalOpen } from "../../source-control/useSourceControlStore";

export function useNewSessionHotkey(): void {
	const navigate = useNavigate();
	const navigateRef = useRef(navigate);
	navigateRef.current = navigate;
	const activeSessionId = useMatch("/sessions/:id/*")?.params.id;
	const activeSessionIdRef = useRef(activeSessionId);
	activeSessionIdRef.current = activeSessionId;

	useEffect(() => {
		const onKeyDown = (e: KeyboardEvent) => {
			if (isSourceControlModalOpen()) return;
			if (!e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return;
			if (e.key.toLowerCase() !== "n") return;

			e.preventDefault();
			e.stopPropagation();

			const activeId = activeSessionIdRef.current;
			const activeCwd = activeId
				? useSessionsStore.getState().sessions[activeId]?.cwd
				: undefined;
			if (activeCwd) {
				void startNewSessionDraftInCwd(navigateRef.current, activeCwd);
				return;
			}
			const targetCwd =
				useSettingsStore.getState().lastUsedWorkspace ?? null;
			void startNewSessionDraft(navigateRef.current, { targetCwd });
		};

		window.addEventListener("keydown", onKeyDown, true);
		return () => window.removeEventListener("keydown", onKeyDown, true);
	}, []);
}
