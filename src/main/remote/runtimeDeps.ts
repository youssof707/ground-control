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
import { SESSION_HOLD_QUEUE_CHANNEL } from "../../shared/remote";
import { addBroadcastTap, broadcast } from "../windows";
import { machineName } from "./pairing";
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
		listModels: async () =>
			(await runtime.manager.supportedModels()).map((m) => ({
				value: m.value,
				displayName: m.displayName,
				description: m.description,
			})),
		addBroadcastTap,
		holdQueuedMessages: (sessionId) =>
			broadcast(SESSION_HOLD_QUEUE_CHANNEL, { sessionId }),
		appVersion: () => app.getVersion(),
		machineName,
	};
}
