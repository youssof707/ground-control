import { app } from "electron";
import * as appSettings from "../core/store/app_settings";
import * as sessionStore from "../core/store/claude_session";
import * as schedulesStore from "../core/store/schedules";
import type { SessionsRuntime } from "../ipc/sessionsHandlers";
import { directoryExists } from "../sessions/fsUtils";
import { setScheduleEnabled } from "../sessions/scheduleMutations";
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
		lastUsedWorkspace: () => appSettings.get().lastUsedWorkspace,
		defaultModel: () => appSettings.get().defaultModel,
		directoryExists,
		listSchedules: () => schedulesStore.list(),
		getSchedule: (id) => schedulesStore.get(id),
		runSchedule: (id) => runtime.runner.runNow(id),
		setScheduleEnabled: (id, enabled) =>
			setScheduleEnabled(runtime.runner, id, enabled),
		addBroadcastTap,
		holdQueuedMessages: (sessionId) =>
			broadcast(SESSION_HOLD_QUEUE_CHANNEL, { sessionId }),
		appVersion: () => app.getVersion(),
		machineName,
	};
}
