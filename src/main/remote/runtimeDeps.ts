import { app } from "electron";
import * as appSettings from "../core/store/app_settings";
import * as sessionStore from "../core/store/claude_session";
import * as schedulesStore from "../core/store/schedules";
import * as groupsStore from "../core/store/session_groups";
import * as worktreesStore from "../core/store/worktrees";
import type { SessionsRuntime } from "../ipc/sessionsHandlers";
import * as recentlyDeleted from "../sessions/recentlyDeleted";
import { directoryExists } from "../sessions/fsUtils";
import {
	createSchedule,
	pushSchedules,
	removeSchedule,
	setScheduleEnabled,
	updateSchedule,
} from "../sessions/scheduleMutations";
import { clearStatus } from "../sessions/scheduleStatus";
import {
	QUEUE_CHANGED_CHANNEL,
	QUEUE_IPC,
	SESSION_HOLD_QUEUE_CHANNEL,
	type QueueCancelPayload,
	type QueueEnqueuePayload,
	type QueueReorderPayload,
} from "../../shared/remote";
import { addBroadcastTap, broadcast, getPrimary } from "../windows";
import { machineName } from "./pairing";
import {
	addToMirror,
	dropFromMirror,
	onQueueChange,
	queuedItem,
	queueView,
	reorderMirror,
} from "./queueMirror";
import type { RemoteDeps } from "./types";

export function buildRemoteDeps(runtime: SessionsRuntime): RemoteDeps {
	return {
		manager: runtime.manager,
		broker: runtime.broker,
		listSessions: () => sessionStore.listSessions(),
		getStoredSession: (id) => sessionStore.getSession(id),
		getGroup: (id) => groupsStore.get(id),
		getWorktree: (id) => worktreesStore.get(id),
		renameSession: (id, title) => runtime.renameSession(id, title),
		babysitOf: (id) => runtime.babysitter.get(id) ?? null,
		setBabysit: (id, config) => runtime.setBabysit(id, config),
		deleteSession: (id) => runtime.deleteSession(id),
		listDeletedSessions: () => recentlyDeleted.list(),
		restoreDeletedSession: async (entryId) =>
			(await runtime.restoreDeleted(entryId)).session,
		lastUsedWorkspace: () => appSettings.get().lastUsedWorkspace,
		defaultModel: () => appSettings.get().defaultModel,
		directoryExists,
		listSchedules: () => schedulesStore.list(),
		listScheduleGroups: () => schedulesStore.listGroups(),
		getSchedule: (id) => schedulesStore.get(id),
		runSchedule: (id) => runtime.runner.runNow(id),
		setScheduleEnabled: (id, enabled) =>
			setScheduleEnabled(runtime.runner, id, enabled),
		createSchedule: (input) =>
			createSchedule(runtime.runner, {
				...input,
				babysit: input.babysit ?? appSettings.get().defaultBabysit,
			}),
		updateSchedule: (id, input) => updateSchedule(runtime.runner, { ...input, id }),
		removeSchedule: (id) => removeSchedule(runtime.runner, id),
		stopScheduledRun: (sessionId) => runtime.manager.stopScheduledRun(sessionId),
		clearScheduleStatus: (id) => clearStatus(id),
		setScheduleAlwaysShow: async (id, alwaysShowStatus) => {
			const updated = await schedulesStore.update(id, { alwaysShowStatus });
			if (!updated) throw new Error("Scheduled job not found");
			runtime.runner.upsert(updated);
			pushSchedules();
			return updated;
		},
		scheduleDefaults: () => {
			const settings = appSettings.get();
			return {
				defaultModel: settings.defaultModel ?? null,
				defaultBabysit: settings.defaultBabysit ?? null,
				defaultCwd: settings.lastUsedWorkspace ?? null,
			};
		},
		listModels: async (sessionId) =>
			(await runtime.manager.supportedModels(sessionId)).map((m) => ({
				value: m.value,
				displayName: m.displayName,
				description: m.description,
			})),
		addBroadcastTap: (tap) => {
			const untap = addBroadcastTap(tap);
			const unlisten = onQueueChange((sessionId) =>
				tap(QUEUE_CHANGED_CHANNEL, { sessionId }),
			);
			return () => {
				untap();
				unlisten();
			};
		},
		holdQueuedMessages: (sessionId) =>
			broadcast(SESSION_HOLD_QUEUE_CHANNEL, { sessionId }),
		queueOf: (sessionId) => queueView(sessionId),
		enqueueMessage: (payload) => {
			const win = getPrimary();
			if (!win) return false;
			win.webContents.send(QUEUE_IPC.enqueue, payload satisfies QueueEnqueuePayload);
			addToMirror(payload.sessionId, {
				id: payload.id,
				text: payload.text,
				images: payload.images,
				queuedAt: payload.queuedAt,
				error: null,
			});
			return true;
		},
		takeQueuedMessage: (sessionId, messageId) => {
			const item = queuedItem(sessionId, messageId);
			const win = getPrimary();
			if (!item || !win) return null;
			win.webContents.send(QUEUE_IPC.cancel, {
				sessionId,
				messageId,
			} satisfies QueueCancelPayload);
			dropFromMirror(sessionId, messageId);
			return item;
		},
		reorderQueue: (sessionId, ids) => {
			const win = getPrimary();
			if (!win || !reorderMirror(sessionId, ids)) return false;
			win.webContents.send(QUEUE_IPC.reorder, {
				sessionId,
				ids,
			} satisfies QueueReorderPayload);
			return true;
		},
		appVersion: () => app.getVersion(),
		machineName,
	};
}
