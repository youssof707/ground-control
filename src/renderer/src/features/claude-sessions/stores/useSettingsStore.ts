import { create } from "zustand";
import type { AppSettingsFile } from "@shared/schemas/app_settings";
import {
	isBabysitArmed,
	type BabysitConfig,
} from "@shared/claude-sessions/babysit";

/**
 * App-wide user preferences. Source of truth lives in the main process
 * (`app_settings.json`); this store is a thin in-memory cache that:
 *   - hydrates on app boot (via `useSessionsBootstrap`),
 *   - re-hydrates on every `state:changed` ping from main,
 *   - applies optimistic local updates in `setLastUsedWorkspace` so the
 *     originating window's UI doesn't wait for a round-trip.
 *
 * No localStorage — every window reads from the same JSON file via IPC, so
 * there's no risk of windows drifting out of sync.
 */
interface State {
	lastUsedWorkspace?: string;
	defaultModel?: string;
	defaultBabysit?: BabysitConfig;
	autoBabysitNewSessions?: boolean;
	showIoTokens?: boolean;
	showContextTokens?: boolean;
	sessionsSidebarWidth?: number;
	sidequestSidebarWidth?: number;
	terminalsListHeight?: number;
	onSessionDeletePrompt?: string;
	hydrate: (settings: AppSettingsFile) => void;
	setLastUsedWorkspace: (cwd: string) => void;
	setDefaultModel: (model: string | undefined) => void;
	setDefaultBabysit: (config: BabysitConfig | undefined) => void;
	setAutoBabysitNewSessions: (on: boolean) => void;
	setShowIoTokens: (on: boolean) => void;
	setShowContextTokens: (on: boolean) => void;
	setSessionsSidebarWidth: (width: number) => void;
	setSidequestSidebarWidth: (width: number) => void;
	setTerminalsListHeight: (height: number) => void;
	setOnSessionDeletePrompt: (prompt: string) => void;
}

export const useSettingsStore = create<State>((set, get) => ({
	lastUsedWorkspace: undefined,
	defaultModel: undefined,
	autoBabysitNewSessions: undefined,
	sessionsSidebarWidth: undefined,
	sidequestSidebarWidth: undefined,
	hydrate: (settings) =>
		set({
			lastUsedWorkspace: settings.lastUsedWorkspace,
			defaultModel: settings.defaultModel,
			defaultBabysit: settings.defaultBabysit,
			autoBabysitNewSessions: settings.autoBabysitNewSessions,
			showIoTokens: settings.showIoTokens,
			showContextTokens: settings.showContextTokens,
			sessionsSidebarWidth: settings.sessionsSidebarWidth,
			sidequestSidebarWidth: settings.sidequestSidebarWidth,
			terminalsListHeight: settings.terminalsListHeight,
			onSessionDeletePrompt: settings.onSessionDeletePrompt,
		}),
	setLastUsedWorkspace: (cwd) => {
		// No-op if unchanged — avoids unnecessary IPC churn when starting
		// repeated sessions in the same workspace.
		if (get().lastUsedWorkspace === cwd) return;
		// Fire-and-forget IPC. Main persists, then broadcasts `state:changed`
		// to every other window (skip-self) which triggers their refetch.
		void window.claude?.setLastUsedWorkspace(cwd);
		set({ lastUsedWorkspace: cwd });
	},
	setDefaultModel: (model) => {
		if (get().defaultModel === model) return;
		void window.claude?.setDefaultModel(model);
		set({ defaultModel: model });
	},
	setDefaultBabysit: (config) => {
		const next = config && isBabysitArmed(config) ? config : undefined;
		if (JSON.stringify(get().defaultBabysit) === JSON.stringify(next)) return;
		void window.claude?.setDefaultBabysit(next);
		set({ defaultBabysit: next });
	},
	setAutoBabysitNewSessions: (on) => {
		if (get().autoBabysitNewSessions === on) return;
		void window.claude?.setAutoBabysitNewSessions(on);
		set({ autoBabysitNewSessions: on });
	},
	setShowIoTokens: (on) => {
		if ((get().showIoTokens ?? true) === on) return;
		void window.claude?.setShowIoTokens(on);
		set({ showIoTokens: on });
	},
	setShowContextTokens: (on) => {
		if ((get().showContextTokens ?? true) === on) return;
		void window.claude?.setShowContextTokens(on);
		set({ showContextTokens: on });
	},
	setSessionsSidebarWidth: (width) => {
		// Same pattern as setLastUsedWorkspace: no-op if unchanged, optimistic
		// local update, fire-and-forget IPC. Called from the resize-divider
		// drop handler so it fires once per drag, not per pointer move.
		if (get().sessionsSidebarWidth === width) return;
		void window.claude?.setSessionsSidebarWidth(width);
		set({ sessionsSidebarWidth: width });
	},
	setSidequestSidebarWidth: (width) => {
		if (get().sidequestSidebarWidth === width) return;
		void window.claude?.setSidequestSidebarWidth(width);
		set({ sidequestSidebarWidth: width });
	},
	setTerminalsListHeight: (height) => {
		const h = Math.round(height);
		if (get().terminalsListHeight === h) return;
		void window.claude?.setTerminalsListHeight(h);
		set({ terminalsListHeight: h });
	},
	setOnSessionDeletePrompt: (prompt) => {
		const next = prompt.trim().length > 0 ? prompt : undefined;
		if (get().onSessionDeletePrompt === next) return;
		void window.claude?.setOnSessionDeletePrompt(next);
		set({ onSessionDeletePrompt: next });
	},
}));

/**
 * The app-wide default model a brand-new session starts on, or undefined
 * when the user hasn't set one (→ the CLI picks its own). Read
 * imperatively rather than as a hook: every caller is a zustand action or
 * an event handler running outside React's render cycle (createDraft, the
 * various New Session retarget sites).
 */
export function appDefaultModel(): string | undefined {
	return useSettingsStore.getState().defaultModel;
}
