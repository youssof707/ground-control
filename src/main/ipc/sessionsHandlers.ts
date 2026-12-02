import {
	app,
	BrowserWindow,
	dialog,
	ipcMain,
	powerMonitor,
	shell,
} from "electron";
import { dirname } from "node:path";
import { SessionManager } from "../sessions/SessionManager";
import { PermissionBroker } from "../sessions/PermissionBroker";
import { Babysitter } from "../sessions/Babysitter";
import { DeleteHookRunner } from "../sessions/DeleteHookRunner";
import { KeepAwake } from "../sessions/KeepAwake";
import {
	setScheduledSessionCheck,
	setSessionBusy,
	setTaskColor,
} from "../menuBarStatus";
import { ScheduleStatusColorSchema } from "../../shared/schemas/schedules";
import { UsageLimitResumer } from "../sessions/UsageLimitResumer";
import { ScheduleRunner } from "../sessions/ScheduleRunner";
import * as scheduleStatus from "../sessions/scheduleStatus";
import { directoryExists } from "../sessions/fsUtils";
import {
	createSchedule,
	removeSchedule,
	updateSchedule,
} from "../sessions/scheduleMutations";
import * as rateLimitTracker from "../sessions/RateLimitTracker";
import { reconcileWakes, requestAuthorization } from "../sessions/wakeScheduler";
import { NotificationManager } from "./notifications";
import type {
	SessionMode,
	StartSessionInput,
	UserTurn,
} from "../../shared/schemas/claude_session";
import type {
	DeleteSessionResult,
	DeletedSessionSnapshot,
	RestoreDeletedResult,
} from "../../shared/claude-sessions/undo";
import * as recentlyDeleted from "../sessions/recentlyDeleted";
import type { BabysitConfig } from "../../shared/claude-sessions/babysit";
import * as appSettings from "../core/store/app_settings";
import * as sessionStore from "../core/store/claude_session";
import * as worktreesStore from "../core/store/worktrees";
import * as groupsStore from "../core/store/session_groups";
import * as schedulesStore from "../core/store/schedules";
import * as pendingResumesStore from "../core/store/pending_resumes";
import { broadcast } from "../windows";
import { registerReadHandlers } from "./readHandlers";
import { registerSettingsHandlers } from "./settingsHandlers";
import { registerAppInfoHandlers } from "./appInfoHandlers";
import { registerWindowControlsHandlers } from "./windowControlsHandlers";
import { registerRateLimitHandlers } from "./rateLimitHandlers";
import { registerWorktreesHandlers } from "./worktreesHandlers";
import { registerSourceControlHost } from "../sourceControl/host";
import {
	registerGroupsHandlers,
	pruneGroupIfEmpty,
} from "./groupsHandlers";
import { registerShortcutsHandlers } from "./shortcutsHandlers";
import { registerSchedulesHandlers } from "./schedulesHandlers";
import { registerSkillsHandlers } from "./skillsHandlers";
import { registerUpdaterHandlers } from "./updaterHandlers";
import { registerDictationHandlers } from "./dictationHandlers";
import { registerTerminalsHandlers } from "./terminalsHandlers";
import { registerImageHandlers } from "./imageHandlers";
import { registerFileHandlers } from "./fileHandlers";
import { registerMcpHandlers } from "./mcpHandlers";
import { registerDeveloperHandlers } from "./developerHandlers";
import { playChime } from "../sessions/chime";

/**
 * Open the native macOS "choose a directory" dialog. Returns the absolute
 * path the user picked, or null if they cancelled / closed the sheet.
 *
 * Modal-parents itself to `win` when one is provided so the dialog is a
 * sheet on macOS rather than a free-floating window. `defaultPath` is the
 * folder the picker opens into (e.g. the parent of a missing cwd).
 */
async function showFolderPicker(
	win: BrowserWindow | null,
	defaultPath?: string,
): Promise<string | null> {
	const options: Electron.OpenDialogOptions = {
		properties: ["openDirectory", "createDirectory"],
		defaultPath,
	};
	const result = win
		? await dialog.showOpenDialog(win, options)
		: await dialog.showOpenDialog(options);
	if (result.canceled || result.filePaths.length === 0) return null;
	return result.filePaths[0];
}

export interface SessionsRuntime {
	manager: SessionManager;
	broker: PermissionBroker;
	runner: ScheduleRunner;
	babysitter: Babysitter;
	setBabysit(sessionId: string, config: BabysitConfig | null): BabysitConfig | null;
	renameSession(sessionId: string, title: string): Promise<void>;
	deleteSession(sessionId: string): Promise<void>;
	restoreDeleted(entryId: string): Promise<RestoreDeletedResult>;
}

let sessionsRuntime: SessionsRuntime | null = null;

export function getSessionsRuntime(): SessionsRuntime | null {
	return sessionsRuntime;
}

const WAKE_HOLD_WINDOW_MS = 2 * 60_000;
const WAKE_HOLD_PADDING_MS = 60_000;

export function registerSessionsHandlers(): SessionManager {
	const notifications = new NotificationManager();
	let manager: SessionManager;
	// Babysit mode: per-session rules for answering prompts while the user is
	// away. In memory only — nothing here is ever written to disk.
	const keepAwake = new KeepAwake((runtimeId) => {
		const id = manager?.getSidequestParentId(runtimeId) ?? runtimeId;
		return (
			babysitter.keepAwake(id) ||
			manager?.getSession(id)?.scheduleId !== undefined
		);
	});
	app.on("will-quit", () => keepAwake.dispose());
	const resumer = new UsageLimitResumer({
		autoResume: (runtimeId) =>
			babysitter.autoResume(
				manager?.getSidequestParentId(runtimeId) ?? runtimeId,
			),
		status: (runtimeId) =>
			manager?.getSession(runtimeId)?.status ??
			sessionStore.getSession(runtimeId)?.status,
		retry: (runtimeId) => manager.retryUsageLimit(runtimeId),
		latestResetMs: () => rateLimitTracker.latestRejectedResetMs(),
		store: pendingResumesStore,
	});
	powerMonitor.on("resume", resumer.reconcile);
	app.on("will-quit", () => resumer.dispose());
	const babysitter = new Babysitter((sessionId) => {
		keepAwake.refresh();
		resumer.refresh(sessionId, manager?.getSidequestId(sessionId));
	});
	const broker = new PermissionBroker(
		notifications,
		(sessionId) => manager?.getSession(sessionId)?.title,
		// Re-anchor the branch baseline when the user answers a permission /
		// plan / ask-user prompt. Same hook as sending a message.
		(sessionId) => manager?.snapshotBranchCheckpoint(sessionId),
		// Keep the plan visible in the chat history after the card is gone.
		(sessionId, planText) =>
			manager?.appendPlanToTranscript(sessionId, planText),
		// One set of rules per session: a sidequest's prompts are judged by
		// its parent's config. Only the lookup id changes — the broker still
		// logs and records the plan under the sidequest's own id.
		(args) => {
			const mapped = {
				...args,
				sessionId:
					manager?.getSidequestParentId(args.sessionId) ?? args.sessionId,
			};
			return deleteHooks.decide(mapped) ?? babysitter.decide(mapped);
		},
	);
	manager = new SessionManager(
		broker,
		(sessionId, origin) => {
			if (origin.forkedFrom) {
				const source =
					manager?.getSidequestParentId(origin.forkedFrom) ?? origin.forkedFrom;
				const inherited = babysitter.get(source);
				if (inherited) babysitter.set(sessionId, inherited);
				return;
			}
			const { autoBabysitNewSessions, defaultBabysit } = appSettings.get();
			if (origin.scheduleId) {
				const scheduled =
					schedulesStore.get(origin.scheduleId)?.babysit ?? defaultBabysit;
				if (scheduled) babysitter.set(sessionId, scheduled);
				return;
			}
			if (defaultBabysit && autoBabysitNewSessions) {
				babysitter.set(sessionId, defaultBabysit);
			}
		},
		(runtimeId, busy) => {
			keepAwake.setBusy(runtimeId, busy);
			setSessionBusy(runtimeId, busy);
		},
		resumer.onChange,
		{
			onReport: (report) => {
				if (deleteHooks.isRunning(report.sessionId)) return;
				void scheduleStatus.report(report);
			},
			onSettled: (scheduleId, sessionId, outcome) => {
				void scheduleStatus.settle(scheduleId, sessionId, outcome);
			},
		},
	);
	setScheduledSessionCheck((sessionId) => {
		const ownerId = manager?.getSidequestParentId(sessionId) ?? sessionId;
		return Boolean(manager?.getSession(ownerId)?.scheduleId);
	});
	const deleteHooks = new DeleteHookRunner(manager);

	const isSessionBusy = (id: string): boolean => {
		const live = manager.getSession(id);
		if (
			live &&
			(live.status === "running" || live.status === "awaiting_permission")
		) {
			return true;
		}
		if (broker.hasPendingFor(id)) return true;
		if (
			resumer.isPending(id) &&
			(live?.status ?? sessionStore.getSession(id)?.status) === "usage_limit"
		) {
			return true;
		}
		const sidequestId = manager.getSidequestId(id);
		return !!sidequestId && broker.hasPendingFor(sidequestId);
	};
	const runner = new ScheduleRunner({
		list: schedulesStore.list,
		get: schedulesStore.get,
		update: schedulesStore.update,
		startScheduledSession: (schedule) =>
			manager.startScheduled(
				schedule,
				schedule.model ?? appSettings.get().defaultModel,
			),
		isSessionBusy,
		usageLimitResetsAt: () => rateLimitTracker.latestRejectedResetMs(),
		listSessionsForSchedule: (scheduleId) =>
			sessionStore
				.listSessions()
				.filter((s) => s.scheduleId === scheduleId),
		deleteSession: async (id) => {
			await deleteSessionById(id);
		},
		directoryExists,
	});
	manager.setScheduleControl({
		list: schedulesStore.list,
		get: schedulesStore.get,
		create: (input) =>
			createSchedule(runner, {
				...input,
				babysit: appSettings.get().defaultBabysit,
			}),
		update: (input) => updateSchedule(runner, input),
		remove: (id) => removeSchedule(runner, id),
		runNow: (id) => runner.runNow(id),
	});
	powerMonitor.on("resume", runner.reconcile);
	app.on("will-quit", () => runner.dispose());
	const reconcileAllWakes = () =>
		void reconcileWakes(() => [...runner.wakeKeys(), ...resumer.wakeKeys()]);
	powerMonitor.on("resume", () => {
		const dueIns = [runner.nextDueIn(), resumer.nextDueIn()].filter(
			(ms): ms is number => ms !== undefined,
		);
		const dueIn = Math.min(...dueIns);
		if (dueIn <= WAKE_HOLD_WINDOW_MS) keepAwake.holdFor(dueIn + WAKE_HOLD_PADDING_MS);
		reconcileAllWakes();
	});

	registerReadHandlers();
	registerSettingsHandlers();
	registerAppInfoHandlers();
	registerWindowControlsHandlers();
	registerRateLimitHandlers();
	registerWorktreesHandlers({
		waitForDeleteHooks: (worktreeId) => deleteHooks.waitForWorktree(worktreeId),
	});
	registerSourceControlHost();
	registerGroupsHandlers();
	registerShortcutsHandlers();
	registerSchedulesHandlers(runner);
	registerSkillsHandlers();
	registerUpdaterHandlers();
	registerDictationHandlers();
	registerTerminalsHandlers();
	registerImageHandlers();
	registerFileHandlers();
	registerMcpHandlers(manager);
	registerDeveloperHandlers(keepAwake, (runtimeId) => {
		const id = manager.getSidequestParentId(runtimeId) ?? runtimeId;
		return manager.getSession(id)?.title;
	});

	ipcMain.handle("session:start", async (e, input: StartSessionInput) => {
		// Guard against stale `cwd` values (e.g. a `lastUsedWorkspace` whose
		// folder has been moved or deleted between app launches). Without
		// this check the session is created with a bogus path and the SDK
		// only errors out much later on its first tool call — by which point
		// there's no obvious recovery affordance in the UI.
		let cwd = input.cwd;
		if (!(await directoryExists(cwd))) {
			const win = BrowserWindow.fromWebContents(e.sender);
			// Open the picker at the parent of the missing path so the user
			// lands close to where they expected the folder to live.
			const picked = await showFolderPicker(win, dirname(cwd));
			if (!picked) {
				throw new Error(
					`Folder "${cwd}" no longer exists and no replacement was selected.`,
				);
			}
			cwd = picked;
		}
		// Guard against a stale worktree reference (e.g. deleted between
		// draft attach and first send, or a mismatched baseDir). Reject
		// early so we don't create a session with a dangling pointer.
		let worktreeId = input.worktreeId;
		if (worktreeId) {
			const wt = worktreesStore.get(worktreeId);
			if (!wt) {
				throw new Error(
					"The selected worktree no longer exists. Reopen the draft and pick another.",
				);
			}
			if (wt.baseDir !== cwd) {
				// The user changed folders after attach and somehow got
				// through; clear the binding rather than silently running
				// against a wrong-repo checkout.
				worktreeId = undefined;
			}
		}
		// Guard against a stale group reference (e.g. the group auto-deleted
		// via pruneGroupIfEmpty between a handoff draft capturing its id and
		// this send). Soft-drop rather than throw — an auto-pruned group
		// shouldn't block session creation, it should just leave the new
		// session ungrouped, mirroring the worktree baseDir-mismatch branch
		// above.
		let groupId = input.groupId;
		if (groupId && !groupsStore.get(groupId)) {
			groupId = undefined;
		}
		return manager.run({ ...input, cwd, worktreeId, groupId });
	});
	ipcMain.handle("session:cancel", (_e, sessionId: string) => {
		manager.cancel(sessionId);
	});
	ipcMain.handle("session:userMessage", (_e, turn: UserTurn) => {
		manager.pushUserMessage(turn.sessionId, turn.blocks);
	});
	ipcMain.handle("session:finish", (_e, sessionId: string) => {
		manager.finish(sessionId);
	});
	ipcMain.handle(
		"session:interrupt",
		(
			_e,
			sessionId: string,
			options?: { keepBackgroundTasks?: boolean },
		) => manager.interrupt(sessionId, options),
	);
	ipcMain.handle("session:stopScheduledRun", (_e, sessionId: string) =>
		manager.stopScheduledRun(sessionId),
	);
	ipcMain.handle(
		"session:stopTask",
		(_e, payload: { sessionId: string; taskId: string }) =>
			manager.stopBackgroundTask(payload.sessionId, payload.taskId),
	);
	ipcMain.handle("session:listTasks", (_e, sessionId: string) =>
		manager.listBackgroundTasks(sessionId),
	);
	ipcMain.handle("session:listDetachedTasks", () =>
		manager.listDetachedTasks(),
	);
	ipcMain.handle("session:resume", (_e, sessionId: string) =>
		manager.resume(sessionId),
	);
	ipcMain.handle("session:retryUsageLimit", (_e, sessionId: string) =>
		manager.retryUsageLimit(sessionId),
	);
	ipcMain.handle("session:refreshBranch", (_e, sessionId: string) =>
		manager.refreshBranch(sessionId),
	);
	ipcMain.handle(
		"session:switchBranch",
		(_e, payload: { sessionId: string; branch: string }) =>
			manager.switchBranchInSession(payload.sessionId, payload.branch),
	);
	ipcMain.handle("session:hasUncommittedChanges", (_e, sessionId: string) =>
		manager.hasUncommittedChangesInSession(sessionId),
	);
	ipcMain.handle(
		"session:fork",
		async (e, payload: { sessionId: string; messageId: string }) => {
			const newSession = await manager.fork(
				payload.sessionId,
				payload.messageId,
			);
			// Structural ping → other windows refetch and see the new session
			// in their lists. Originator already received it via session:started.
			broadcast("state:changed", undefined, e.sender.id);
			return newSession;
		},
	);
	// Promote a sidequest into a real session (the panel's Fork action). Unlike
	// the rest of the sidequest surface this DOES mint a store row, so it pings
	// `state:changed` exactly like `session:fork`.
	ipcMain.handle(
		"sidequest:promote",
		async (e, payload: { parentSessionId: string; messageId: string }) => {
			const newSession = await manager.promoteSidequest(
				payload.parentSessionId,
				payload.messageId,
			);
			broadcast("state:changed", undefined, e.sender.id);
			return newSession;
		},
	);
	ipcMain.handle(
		"sidequest:start",
		(
			_e,
			payload: {
				sidequestId: string;
				parentSessionId: string;
				forkMessageId: string | null;
			},
		) => manager.startSidequest(payload),
	);
	ipcMain.handle("sidequest:discard", (_e, parentSessionId: string) =>
		manager.discardSidequest(parentSessionId),
	);
	ipcMain.handle(
		"sidequest:detach",
		async (e, parentSessionId: string) => {
			const session = await manager.detachSidequest(parentSessionId);
			broadcast("state:changed", undefined, e.sender.id);
			return session;
		},
	);
	ipcMain.handle(
		"session:setMode",
		async (e, payload: { sessionId: string; mode: SessionMode }) => {
			await manager.setMode(payload.sessionId, payload.mode);
			// Skip the originator — its UI updated from the IPC response and from
			// the existing `session:patch` broadcast SessionManager fires.
			broadcast("state:changed", undefined, e.sender.id);
		},
	);
	ipcMain.handle(
		"session:setModel",
		async (e, payload: { sessionId: string; model?: string }) => {
			await manager.setModel(payload.sessionId, payload.model);
			// Skip the originator — its UI updated from the IPC response and from
			// the existing `session:patch` broadcast SessionManager fires.
			broadcast("state:changed", undefined, e.sender.id);
		},
	);
	// Returns the CLI's live model list. Uses the session's live query when
	// one exists, otherwise spawns a transient probe query against the same
	// binary that would run the real session — so the picker never shows a
	// model the binary can't actually spawn. Rejects on error; the renderer
	// surfaces the message in the picker's error slot.
	ipcMain.handle("session:supportedModels", (_e, sessionId?: string) =>
		manager.supportedModels(sessionId),
	);
	ipcMain.handle("sessions:list", () => sessionStore.listSessions());
	ipcMain.handle("permissions:list", () => broker.listPending());
	ipcMain.handle("babysit:list", () => babysitter.list());
	ipcMain.handle("autoResume:list", () => resumer.list());
	const setBabysit = (
		sessionId: string,
		config: BabysitConfig | null,
	): BabysitConfig | null => {
		if (!sessionStore.getSession(sessionId) || manager.isSidequest(sessionId)) {
			throw new Error("Session not found");
		}
		const saved = babysitter.set(sessionId, config);
		if (saved?.autoResume) void requestAuthorization();
		if (saved) {
			broker.answerPendingForSession(sessionId);
			const sidequestId = manager.getSidequestId(sessionId);
			if (sidequestId) broker.answerPendingForSession(sidequestId);
		}
		return saved;
	};
	ipcMain.handle(
		"babysit:set",
		(_e, payload: { sessionId: string; config: BabysitConfig | null }) =>
			setBabysit(payload.sessionId, payload.config),
	);
	ipcMain.on("chime:play", () => playChime());
	ipcMain.on("notifications:setUnreadCount", (_e, count: number) => {
		notifications.setUnreadCount(typeof count === "number" ? count : 0);
	});
	const taskColorSenders = new Set<number>();
	ipcMain.on("menuBar:setTaskColor", (e, color: unknown) => {
		const parsed = ScheduleStatusColorSchema.safeParse(color);
		const senderId = e.sender.id;
		setTaskColor(senderId, parsed.success ? parsed.data : null);
		if (taskColorSenders.has(senderId)) return;
		taskColorSenders.add(senderId);
		e.sender.once("destroyed", () => {
			taskColorSenders.delete(senderId);
			setTaskColor(senderId, null);
		});
	});
	ipcMain.handle(
		"dialog:pickFolder",
		async (
			e,
			opts: { defaultPath?: string } = {},
		): Promise<string | null> => {
			const win = BrowserWindow.fromWebContents(e.sender);
			return showFolderPicker(win, opts.defaultPath);
		},
	);
	ipcMain.handle("shell:revealPath", async (_e, path: string) => {
		if (typeof path !== "string" || !path) return;
		shell.showItemInFolder(path);
	});
	async function renameSessionById(
		sessionId: string,
		rawTitle: string,
		exceptWebContentsId?: number,
	): Promise<void> {
		const title = rawTitle.trim().slice(0, 200);
		if (!title) throw new Error("Title cannot be empty");
		const updated = await sessionStore.updateSession(sessionId, {
			title,
			// An explicit rename is by definition a user-chosen name, so
			// lock it. Without this, renaming a session that hasn't sent
			// its first message yet gets silently clobbered when that
			// message arrives and SessionManager derives a title from it.
			titleLocked: true,
		});
		if (!updated) throw new Error("Session not found");
		// Keep the live runtime copy in sync (notification subtitles read
		// from it); no-op when the session isn't currently running.
		manager.setTitle(sessionId, title);
		// Existing incremental event so other windows update title without a
		// full refetch.
		broadcast("session:patch", {
			sessionId,
			title,
			titleLocked: true,
		});
		// Safety-net structural ping for any window that might have missed
		// the patch (e.g. attached its listener after the patch fired).
		broadcast("state:changed", undefined, exceptWebContentsId);
	}
	ipcMain.handle(
		"session:rename",
		(e, payload: { sessionId: string; title: string }) =>
			renameSessionById(payload.sessionId, payload.title, e.sender.id),
	);
	ipcMain.handle(
		"session:setChimeWhenDone",
		async (e, payload: { sessionId: string; on: boolean }) => {
			const chimeWhenDone = payload.on || undefined;
			const updated = await sessionStore.updateSession(payload.sessionId, {
				chimeWhenDone,
			});
			if (!updated) throw new Error("Session not found");
			broadcast("session:patch", {
				sessionId: payload.sessionId,
				chimeWhenDone,
			});
			broadcast("state:changed", undefined, e.sender.id);
		},
	);
	async function deleteSessionById(
		sessionId: string,
		exceptWebContentsId?: number,
		opts: {
			runHook?: boolean;
			recoverable?: boolean;
			worktreeDeleted?: boolean;
		} = {},
	): Promise<DeleteSessionResult> {
		const hookPrompt = appSettings.get().onSessionDeletePrompt?.trim();
		const runHook =
			opts.runHook === true &&
			!!hookPrompt &&
			!!sessionStore.getSession(sessionId) &&
			!!manager.getSession(sessionId) &&
			!manager.isSidequest(sessionId) &&
			!deleteHooks.isRunning(sessionId);
		// Capture the worktree binding BEFORE we tombstone / delete the
		// session record — we need it to detach from the worktree registry
		// afterwards so the "no delete while attached" invariant holds.
		const preDeleteSession = sessionStore.getSession(sessionId);
		const worktreeIdToDetach = preDeleteSession?.worktreeId;
		// Same capture for the sidebar group — after deleteSession runs the
		// record is gone, and we still need to auto-delete the group if this
		// was its last member.
		const groupIdToPrune = preDeleteSession?.groupId;
		// Undo snapshot, captured here for the same reason as the two lines
		// above: everything below this point destroys one of these, and after
		// that the data is unrecoverable. The group record is read now because
		// `pruneGroupIfEmpty` may remove it.
		const preDeleteGroup = groupIdToPrune
			? (groupsStore.get(groupIdToPrune) ?? null)
			: null;
		// Tombstone first — synchronous. Any subsequent SDK event for this
		// session id is dropped by SessionManager.send, so leaked status /
		// cancelled / message / patch broadcasts from the still-winding-down
		// loop can't reach any window and lazy-resurrect the row via
		// upsertSession.
		manager.markDeleted(sessionId);
		// Explicitly kill background tasks (dev servers, shells, subagents)
		// BEFORE tripping the abort below. Aborting tears down the CLI before
		// it can reap them, orphaning the processes. Awaited, but bounded
		// inside stopAllBackgroundTasks so a wedged CLI can't hang delete.
		if (!runHook) await manager.stopAllBackgroundTasks(sessionId);
		// Kill any sidequest forked off this session — its fork point is about
		// to stop existing.
		void manager.discardSidequest(sessionId);
		// Trip the abort signal so the SDK loop breaks out on its next tick.
		// We don't await its `done` here: the tombstone above means we don't
		// need its broadcasts anyway.
		if (!runHook) manager.cancel(sessionId);
		// Babysitting ends with the session — an undo-restore brings the
		// session back, but not its babysitter.
		babysitter.clear(sessionId);
		// Resolve any pending permission promises for this session and broadcast
		// permission:resolved so the renderer's inbox queue clears. Redundant
		// for sessions that were running (the loop's cancelled branch already
		// called this), but the safety net for non-running sessions.
		broker.cancelAllForSession(sessionId, "Session deleted");
		// Persist the deletes. The store-level tombstone in deleteSession()
		// is set synchronously, so any appendMessage / updateSession tasks
		// from the SDK loop that were already queued ahead of these on the
		// shared write_queue short-circuit (Set check, no file write) and
		// drain quickly instead of forcing a full-file flush per message.
		await sessionStore.deleteSession(sessionId);
		// Detach from the worktree registry so future deletes of the
		// worktree itself can succeed. Best-effort — a missing worktree
		// (externally deleted) is a no-op.
		if (worktreeIdToDetach) {
			try {
				await worktreesStore.detachSession(worktreeIdToDetach, sessionId);
			} catch (err) {
				console.error("[ccw] worktree detachSession failed:", err);
			}
		}
		// Auto-delete the session's group if it just lost its last member.
		// Best-effort, same rationale as the worktree detach above.
		if (groupIdToPrune) {
			try {
				await pruneGroupIfEmpty(groupIdToPrune);
			} catch (err) {
				console.error("[ccw] group pruneGroupIfEmpty failed:", err);
			}
		}
		// Structural ping → other windows refetch and drop this session from
		// their stores. Originator already removed it locally.
		broadcast("state:changed", undefined, exceptWebContentsId);
		// Graceful SDK loop drain in the background. This is what used to
		// block the IPC critical path; now the renderer doesn't wait on it.
		// The tombstone in SessionManager.send filters any of its emitted
		// events; the store-level tombstone no-ops any of its writes.
		if (runHook && hookPrompt) {
			deleteHooks.start(sessionId, {
				prompt: hookPrompt,
				worktreeId: worktreeIdToDetach,
				babysit: appSettings.get().defaultBabysit,
			});
		} else {
			void manager.cancelAndWait(sessionId).catch((err) => {
				console.error("[ccw] background cancelAndWait failed:", err);
			});
		}

		if (
			opts.recoverable &&
			preDeleteSession &&
			!preDeleteSession.sidequestParentId
		) {
			recentlyDeleted.push({
				session: preDeleteSession,
				prunedGroup:
					preDeleteGroup && !groupsStore.get(preDeleteGroup.id)
						? preDeleteGroup
						: null,
				worktreeDeleted: opts.worktreeDeleted === true,
			});
		}
		return { hookRunning: runHook };
	}
	ipcMain.handle(
		"session:delete",
		(e, sessionId: string, worktreeDeleted?: boolean) =>
			deleteSessionById(sessionId, e.sender.id, {
				runHook: true,
				recoverable: true,
				worktreeDeleted,
			}),
	);
	ipcMain.handle("session:awaitDeleteHook", (_e, sessionId: string) =>
		deleteHooks.wait(sessionId),
	);

	async function restoreSnapshot(
		snapshot: DeletedSessionSnapshot,
		exceptWebContentsId?: number,
	) {
		const { session, prunedGroup, worktreeDeleted } = snapshot;
		await deleteHooks.abort(session.id);
		const hookTranscript = deleteHooks.takeTranscript(session.id);

		// Lift the runtime tombstone first, so the broadcasts below (and
		// any future status the restored row reports) aren't dropped by
		// `SessionManager.send`.
		manager.unmarkDeleted(session.id);

		// Re-create the auto-pruned group BEFORE the session row lands, so
		// `groupId` never points at a group that doesn't exist yet — even
		// for the instant between the two writes.
		if (prunedGroup && !groupsStore.get(prunedGroup.id)) {
			try {
				await groupsStore.create(prunedGroup);
			} catch (err) {
				console.error("[ccw] restore group create failed:", err);
			}
		}
		// Whatever happened above, never restore a dangling membership:
		// the group may have been deleted for unrelated reasons while the
		// undo sat in the buffer.
		const groupId =
			session.groupId && groupsStore.get(session.groupId)
				? session.groupId
				: undefined;

		// The worktree is the one thing undo genuinely cannot bring back.
		// Drop the binding when the cascade destroyed it on disk, and also
		// when the registry no longer knows it (deleted separately while
		// the undo waited) — either way, restoring the reference would
		// render a `WorktreeChip` pointing at nothing.
		const worktreeId =
			!worktreeDeleted &&
			session.worktreeId &&
			worktreesStore.get(session.worktreeId)
				? session.worktreeId
				: undefined;

		// A session that was mid-turn when it was deleted must not come
		// back wearing a spinner: `session:delete` cancelled and drained
		// its SDK loop, so there is nothing left to resume. Same
		// normalization (and same reasoning) as the orphaned-by-a-crash
		// sweep in `claude_session.initialize`.
		const status =
			session.status === "running" ||
			session.status === "idle" ||
			session.status === "awaiting_permission"
				? "cancelled"
				: session.status;

		// `createSession` is exactly the write we need — it parses, clears
		// the store-level tombstone for the id, and upserts the record —
		// so restore reuses it rather than adding a near-identical twin.
		const restored = await sessionStore.createSession({
			...session,
			messages: [...session.messages, ...hookTranscript],
			status,
			finishedAt: session.finishedAt ?? Date.now(),
			groupId,
			worktreeId,
		});

		// Re-attach to the worktree registry, undoing the delete's detach.
		// Best-effort and idempotent, mirroring the detach it reverses.
		if (worktreeId) {
			try {
				await worktreesStore.attachSession(worktreeId, session.id);
			} catch (err) {
				console.error("[ccw] restore worktree attach failed:", err);
			}
		}

		// Skip-self — the originating window upserts from this invoke's
		// return value, same contract as `groups:create` / `worktrees:create`.
		broadcast("state:changed", undefined, exceptWebContentsId);
		return restored;
	}

	const restoringDeleted = new Set<string>();
	async function restoreDeleted(
		entryId: string,
		exceptWebContentsId?: number,
	): Promise<RestoreDeletedResult> {
		const snapshot = recentlyDeleted.get(entryId);
		if (!snapshot || restoringDeleted.has(entryId)) {
			throw new Error("That session was already restored");
		}
		restoringDeleted.add(entryId);
		try {
			const session = await restoreSnapshot(snapshot, exceptWebContentsId);
			recentlyDeleted.remove(entryId);
			return { session, group: snapshot.prunedGroup };
		} finally {
			restoringDeleted.delete(entryId);
		}
	}
	ipcMain.handle("sessions:listDeleted", () => recentlyDeleted.list());
	ipcMain.handle("sessions:restoreDeleted", (e, entryId: string) =>
		restoreDeleted(entryId, e.sender.id),
	);

	void manager.restoreSidequests().catch((err) =>
		console.error("[ccw] restoring sidequests failed:", err),
	);
	runner.boot();
	resumer.restore();
	reconcileAllWakes();

	sessionsRuntime = {
		manager,
		broker,
		runner,
		babysitter,
		setBabysit,
		renameSession: (sessionId, title) => renameSessionById(sessionId, title),
		deleteSession: async (sessionId) => {
			await deleteSessionById(sessionId, undefined, {
				runHook: true,
				recoverable: true,
			});
		},
		restoreDeleted: (entryId) => restoreDeleted(entryId),
	};
	return manager;
}
