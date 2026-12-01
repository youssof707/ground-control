import { useEffect } from "react";
import type {
	ClaudeSession,
	LiveBackgroundTask,
	PermissionRequest,
	SessionMessage,
	SessionMode,
	SessionUsage,
	SessionStatus,
} from "@shared/claude-sessions/types";
import type { BabysitConfig } from "@shared/claude-sessions/babysit";
import { useBabysitStore } from "../stores/useBabysitStore";
import { useAutoResumeStore } from "../stores/useAutoResumeStore";
import { useLiveTasksStore } from "../stores/useLiveTasksStore";
import { useSessionsStore } from "../stores/useSessionsStore";
import { usePermissionsStore } from "../stores/usePermissionsStore";
import { useReadStore } from "../stores/useReadStore";
import { useSettingsStore } from "../stores/useSettingsStore";
import { useWorktreesStore } from "../stores/useWorktreesStore";
import { useSessionGroupsStore } from "../stores/useSessionGroupsStore";
import { useShortcutsStore } from "../stores/useShortcutsStore";
import { useSchedulesStore } from "../stores/useSchedulesStore";
import type { Schedule, ScheduleGroup } from "@shared/schemas/schedules";
import { useSkillsStore } from "../stores/useSkillsStore";
import { useSidequestsStore } from "../stores/useSidequestsStore";
import { useQueuedMessagesStore } from "../stores/useQueuedMessagesStore";
import { SESSION_HOLD_QUEUE_CHANNEL } from "@shared/remote";
import {
	DELETED_SESSIONS_CHANGED,
	type DeletedSessionEntry,
} from "@shared/claude-sessions/undo";
import { useUndoStore } from "../stores/useUndoStore";
import {
	useRateLimitStore,
	type RateLimitSnapshot,
} from "../stores/useRateLimitStore";

export function useSessionsBootstrap() {
	const upsertSession = useSessionsStore((s) => s.upsertSession);
	const appendMessage = useSessionsStore((s) => s.appendMessage);
	const setStatus = useSessionsStore((s) => s.setStatus);
	const hydrate = useSessionsStore((s) => s.hydrate);
	const enqueuePermission = usePermissionsStore((s) => s.enqueue);
	const removePermission = usePermissionsStore((s) => s.remove);

	useEffect(() => {
		if (!window.claude) {
			console.error(
				"[ccw] window.claude is undefined — preload likely failed to load",
			);
			return;
		}

		// Per-domain monotonic seq counters: if two refetches are in flight
		// (e.g. user did something locally + a `state:changed` ping arrived),
		// drop any response whose seq isn't the latest. Prevents an older
		// response from clobbering a newer one and causing UI flicker-back.
		const seq = {
			sessions: 0,
			read: 0,
			permissions: 0,
			babysit: 0,
			autoResume: 0,
			settings: 0,
			rateLimit: 0,
			worktrees: 0,
			groups: 0,
			shortcuts: 0,
			schedules: 0,
			skills: 0,
			deleted: 0,
		};

		async function refetchSessions(): Promise<void> {
			const my = ++seq.sessions;
			const all = await window.claude.listSessions();
			if (my !== seq.sessions) return;
			const sessions = all.filter((s) => !s.sidequestParentId);
			hydrate(sessions);
			useSidequestsStore
				.getState()
				.hydrate(all.filter((s) => s.sidequestParentId));
			// Re-prime the live background-task chip. The `session:tasks`
			// broadcasts are live-only (nothing persisted), so a window
			// opened or reloaded mid-session has missed every one of them —
			// without this a dev server Claude started before the reload
			// would be invisible again. Only open sessions can have a live
			// SDK loop, hence tasks.
			for (const s of all) {
				if (s.status !== "running" && s.status !== "idle") continue;
				void window.claude
					.listTasks(s.id)
					.then((tasks) =>
						useLiveTasksStore.getState().set(s.id, tasks),
					)
					.catch((err) =>
						console.error("[ccw] listTasks refetch failed", err),
					);
			}
			void window.claude
				.listDetachedTasks()
				.then((bySession) => {
					const open = new Set(
						all
							.filter((s) => s.status === "running" || s.status === "idle")
							.map((s) => s.id),
					);
					for (const [sessionId, tasks] of Object.entries(bySession)) {
						if (!open.has(sessionId)) {
							useLiveTasksStore.getState().set(sessionId, tasks);
						}
					}
				})
				.catch((err) =>
					console.error("[ccw] listDetachedTasks refetch failed", err),
				);
		}

		async function refetchReadState(): Promise<void> {
			const my = ++seq.read;
			const { lastReadAt } = await window.claude.listReadState();
			if (my !== seq.read) return;
			useReadStore.getState().hydrate(lastReadAt);
		}

		async function refetchPermissions(): Promise<void> {
			const my = ++seq.permissions;
			const queue = await window.claude.listPermissions();
			if (my !== seq.permissions) return;
			for (const req of queue) enqueuePermission(req);
		}

		// Babysit mode lives only in main's memory, so a window opened or
		// reloaded mid-babysit has missed the `babysit:changed` broadcasts —
		// re-prime, or the badge would vanish while main keeps answering.
		async function refetchBabysit(): Promise<void> {
			const my = ++seq.babysit;
			const bySession = await window.claude.listBabysit();
			if (my !== seq.babysit) return;
			useBabysitStore.getState().hydrate(bySession);
		}

		async function refetchSettings(): Promise<void> {
			const my = ++seq.settings;
			const settings = await window.claude.getSettings();
			if (my !== seq.settings) return;
			useSettingsStore.getState().hydrate(settings);
		}

		async function refetchRateLimit(): Promise<void> {
			const my = ++seq.rateLimit;
			const snapshot = await window.claude.getRateLimit();
			if (my !== seq.rateLimit) return;
			console.log("[ccw][rate-limit] hydrate:", snapshot);
			useRateLimitStore.getState().hydrate(snapshot);
		}

		async function refetchAutoResume(): Promise<void> {
			const my = ++seq.autoResume;
			const map = await window.claude.listAutoResumes();
			if (my !== seq.autoResume) return;
			useAutoResumeStore.getState().hydrate(map);
		}

		async function refetchWorktrees(): Promise<void> {
			const my = ++seq.worktrees;
			const list = await window.claude.listWorktrees();
			if (my !== seq.worktrees) return;
			useWorktreesStore.getState().hydrate(list);
		}

		async function refetchGroups(): Promise<void> {
			const my = ++seq.groups;
			const list = await window.claude.listGroups();
			if (my !== seq.groups) return;
			useSessionGroupsStore.getState().hydrate(list);
		}

		async function refetchShortcuts(): Promise<void> {
			const my = ++seq.shortcuts;
			const list = await window.claude.listShortcuts();
			if (my !== seq.shortcuts) return;
			useShortcutsStore.getState().hydrate(list);
		}

		async function refetchSchedules(): Promise<void> {
			const my = ++seq.schedules;
			const [list, groups] = await Promise.all([
				window.claude.listSchedules(),
				window.claude.listScheduleGroups(),
			]);
			if (my !== seq.schedules) return;
			useSchedulesStore.getState().hydrate(list);
			useSchedulesStore.getState().hydrateGroups(groups);
		}

		async function refetchSkills(): Promise<void> {
			const my = ++seq.skills;
			// Unlike the store-backed domains this reads the user's
			// ~/.claude/skills directory, which can fail transiently — log
			// and keep the in-memory list rather than wiping it.
			let list;
			try {
				list = await window.claude.listSkills();
			} catch (err) {
				console.error("[ccw] skills refetch failed", err);
				return;
			}
			if (my !== seq.skills) return;
			useSkillsStore.getState().hydrate(list);
		}

		async function refetchDeleted(): Promise<void> {
			const my = ++seq.deleted;
			const entries = await window.claude.listDeletedSessions();
			if (my !== seq.deleted) return;
			useUndoStore.getState().hydrate(entries);
		}

		function refetchAll(): void {
			void refetchSessions();
			void refetchReadState();
			void refetchPermissions();
			void refetchBabysit();
			void refetchAutoResume();
			void refetchSettings();
			void refetchRateLimit();
			void refetchWorktrees();
			void refetchGroups();
			void refetchShortcuts();
			void refetchSchedules();
			void refetchSkills();
			void refetchDeleted();
		}

		// CRITICAL ORDERING: register the per-event listeners FIRST so that
		// any event arriving between now and when refetchAll's IPC calls
		// resolve is captured. enqueue/upsert dedupe handles overlap.
		const offs = [
			window.claude.on("schedules:changed", (p) => {
				useSchedulesStore.getState().hydrate(p as Schedule[]);
			}),
			window.claude.on("scheduleGroups:changed", (p) => {
				useSchedulesStore.getState().hydrateGroups(p as ScheduleGroup[]);
			}),
			window.claude.on("session:started", (p) => {
				upsertSession(p as ClaudeSession);
			}),
			window.claude.on("session:status", (p) => {
				const { sessionId, status } = p as {
					sessionId: string;
					status: SessionStatus;
				};
				setStatus(sessionId, status);
			}),
			window.claude.on("session:patch", (p) => {
				const { sessionId, ...patch } = p as {
					sessionId: string;
				} & Record<string, unknown>;
				upsertSession({ id: sessionId, ...patch });
			}),
			window.claude.on("session:message", (p) => {
				const { sessionId, message } = p as {
					sessionId: string;
					message: SessionMessage;
				};
				logMessageErrors(sessionId, message);
				appendMessage(sessionId, message);
			}),
			window.claude.on("session:done", (p) => {
				const { sessionId } = p as { sessionId: string };
				setStatus(sessionId, "done");
			}),
			window.claude.on("session:usage_limit", (p) => {
				const { sessionId } = p as { sessionId: string };
				setStatus(sessionId, "usage_limit");
			}),
			window.claude.on("session:errored", (p) => {
				const { sessionId, error } = p as {
					sessionId: string;
					error?: string;
				};
				setStatus(sessionId, "errored");
				if (useSessionsStore.getState().sessions[sessionId]) {
					upsertSession({ id: sessionId, error });
				}
			}),
			window.claude.on("session:tasks", (p) => {
				const { sessionId, tasks } = p as {
					sessionId: string;
					tasks: LiveBackgroundTask[];
				};
				useLiveTasksStore.getState().set(sessionId, tasks);
			}),
			window.claude.on("session:cancelled", (p) => {
				const { sessionId } = p as { sessionId: string };
				setStatus(sessionId, "cancelled");
				const queue = usePermissionsStore.getState().queue;
				for (const r of queue) {
					if (r.sessionId === sessionId) removePermission(r.requestId);
				}
			}),
			window.claude.on("sidequest:started", (p) => {
				const {
					id,
					sidequestParentId: parentSessionId,
					mode,
					model,
				} = p as {
					id: string;
					sidequestParentId?: string;
					mode?: SessionMode;
					model?: string;
				};
				if (parentSessionId) {
					useSidequestsStore.getState().upsertFromStarted({
						parentSessionId,
						sidequestId: id,
						mode: mode ?? "plan",
						model,
					});
				}
			}),
			window.claude.on("sidequest:patch", (p) => {
				const { sessionId, ...fields } = p as {
					sessionId: string;
					mode?: SessionMode;
					model?: string;
					modelChangedAt?: number;
					contextTokens?: number;
					usage?: SessionUsage;
				};
				useSidequestsStore.getState().patch(sessionId, fields);
			}),
			window.claude.on("sidequest:message", (p) => {
				const { sessionId, message } = p as {
					sessionId: string;
					message: SessionMessage;
				};
				logMessageErrors(sessionId, message);
				useSidequestsStore.getState().appendMessage(sessionId, message);
			}),
			window.claude.on("sidequest:status", (p) => {
				const { sessionId, status } = p as {
					sessionId: string;
					status: SessionStatus;
				};
				useSidequestsStore.getState().setStatus(sessionId, status);
			}),
			window.claude.on("sidequest:tasks", (p) => {
				const { sessionId, tasks } = p as {
					sessionId: string;
					tasks: LiveBackgroundTask[];
				};
				useLiveTasksStore.getState().set(sessionId, tasks);
			}),
			window.claude.on("sidequest:done", (p) => {
				const { sessionId } = p as { sessionId: string };
				useSidequestsStore.getState().setStatus(sessionId, "done");
			}),
			window.claude.on("sidequest:usage_limit", (p) => {
				const { sessionId } = p as { sessionId: string };
				useSidequestsStore.getState().setStatus(sessionId, "usage_limit");
			}),
			window.claude.on("sidequest:cancelled", (p) => {
				const { sessionId } = p as { sessionId: string };
				useSidequestsStore.getState().setStatus(sessionId, "cancelled");
			}),
			window.claude.on("sidequest:errored", (p) => {
				const { sessionId, error } = p as {
					sessionId: string;
					error?: string;
				};
				useSidequestsStore
					.getState()
					.setError(sessionId, error ?? "Sidequest failed");
			}),
			window.claude.on("sidequest:discarded", (p) => {
				const { parentSessionId } = p as { parentSessionId: string };
				useSidequestsStore.getState().discard(parentSessionId);
			}),
			window.claude.on("sidequest:detached", (p) => {
				const { parentSessionId, sidequestId, session } = p as {
					parentSessionId: string;
					sidequestId: string;
					session: ClaudeSession;
				};
				const sq = useSidequestsStore.getState().byParent[parentSessionId];
				const messages = sq?.sidequestId === sidequestId ? sq.messages : [];
				upsertSession({ ...session, messages });
				useSidequestsStore.getState().discard(parentSessionId);
			}),
			window.claude.on("permission:request", (p) => {
				enqueuePermission(p as PermissionRequest);
			}),
			window.claude.on("permission:resolved", (p) => {
				const { requestId } = p as { requestId: string };
				removePermission(requestId);
			}),
			window.claude.on(SESSION_HOLD_QUEUE_CHANNEL, (p) => {
				const { sessionId } = p as { sessionId: string };
				useQueuedMessagesStore.getState().hold(sessionId);
			}),
			window.claude.on(DELETED_SESSIONS_CHANGED, (p) => {
				++seq.deleted;
				useUndoStore.getState().hydrate(p as DeletedSessionEntry[]);
			}),
			// Babysit mode switched on, edited or off for a session — from
			// the modal, or by main clearing it on delete.
			window.claude.on("babysit:changed", (p) => {
				const { sessionId, config } = p as {
					sessionId: string;
					config: BabysitConfig | null;
				};
				useBabysitStore.getState().apply(sessionId, config);
			}),
			window.claude.on("autoResume:changed", (p) => {
				const { sessionId, resumeAt } = p as {
					sessionId: string;
					resumeAt: number | null;
				};
				useAutoResumeStore.getState().apply(sessionId, resumeAt);
			}),
			// Push channel for the claude.ai subscription rate-limit meter.
			// Main broadcasts the full snapshot every time the SDK emits a
			// `rate_limit_event` (see RateLimitTracker.update), so we can hot-
			// swap our hydrated copy on each push — no diffing needed.
			window.claude.on("rateLimit:update", (p) => {
				console.log("[ccw][rate-limit] push:", p);
				useRateLimitStore.getState().hydrate(p as RateLimitSnapshot);
			}),
			// The structural-change ping. Originating window is skipped by main,
			// so we only get here when *another* window mutated something.
			window.claude.on("state:changed", () => {
				refetchAll();
			}),
		];

		// Initial hydration. Listeners are already attached above, so any
		// event arriving in parallel is captured (and dedupes via the stores'
		// upsert/enqueue logic).
		refetchAll();

		return () => offs.forEach((off) => off());
	}, [
		upsertSession,
		appendMessage,
		setStatus,
		hydrate,
		enqueuePermission,
		removePermission,
	]);
}

function logMessageErrors(sessionId: string, message: SessionMessage): void {
	const sdk = message.content as {
		type?: string;
		is_error?: boolean;
		subtype?: string;
		result?: unknown;
	};
	if (!sdk || typeof sdk !== "object") return;

	if (sdk.type === "result") {
		if (sdk.is_error || (sdk.subtype && sdk.subtype !== "success")) {
			console.error(
				`[ccw][session ${sessionId}] result error subtype=${sdk.subtype ?? "unknown"}`,
				sdk.result ?? sdk,
			);
		}
	}
	// tool_result errors are intentionally not logged — they fire constantly
	// during normal use (permission denials, <tool_use_error>, InputValidationError)
	// and drowned out genuine errors.
}
