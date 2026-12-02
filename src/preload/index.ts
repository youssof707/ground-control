import { contextBridge, ipcRenderer, type IpcRendererEvent } from "electron";
import { electronAPI } from "@electron-toolkit/preload";
import type {
	PermissionDecision,
	SessionMode,
	StartSessionInput,
	UserTurn,
} from "../shared/schemas/claude_session";
import type { BabysitConfig } from "../shared/claude-sessions/babysit";
import type { CreateWorktreeInput } from "../shared/schemas/worktrees";
import type { GitFixRequest } from "../shared/schemas/source_control";
import type { FileViewRequest } from "../shared/schemas/file_view";
import type {
	CreateSessionGroupInput,
	UpdateSessionGroupInput,
} from "../shared/schemas/session_groups";
import type {
	CreateShortcutInput,
	UpdateShortcutInput,
} from "../shared/schemas/shortcuts";
import type {
	CreateScheduleInput,
	PlaceSchedulesInput,
	UpdateScheduleInput,
} from "../shared/schemas/schedules";
import { SCM_PORT_MESSAGE } from "../shared/schemas/source_control";
import { QUEUE_IPC, REMOTE_IPC, type QueueSyncPayload } from "../shared/remote";

const api = {};

ipcRenderer.on("scm:port", (event) => {
	window.postMessage({ type: SCM_PORT_MESSAGE }, "*", event.ports);
});

const claude = {
	startSession: (input: StartSessionInput) =>
		ipcRenderer.invoke("session:start", input),
	cancelSession: (sessionId: string) =>
		ipcRenderer.invoke("session:cancel", sessionId),
	sendUserMessage: (turn: UserTurn) =>
		ipcRenderer.invoke("session:userMessage", turn),
	finishSession: (sessionId: string) =>
		ipcRenderer.invoke("session:finish", sessionId),
	interruptSession: (
		sessionId: string,
		options?: { keepBackgroundTasks?: boolean },
	) => ipcRenderer.invoke("session:interrupt", sessionId, options),
	stopScheduledRun: (sessionId: string) =>
		ipcRenderer.invoke("session:stopScheduledRun", sessionId),
	stopTask: (sessionId: string, taskId: string) =>
		ipcRenderer.invoke("session:stopTask", { sessionId, taskId }),
	listTasks: (sessionId: string) =>
		ipcRenderer.invoke("session:listTasks", sessionId),
	listDetachedTasks: () => ipcRenderer.invoke("session:listDetachedTasks"),
	resumeSession: (sessionId: string) =>
		ipcRenderer.invoke("session:resume", sessionId),
	retryUsageLimit: (sessionId: string) =>
		ipcRenderer.invoke("session:retryUsageLimit", sessionId),
	refreshBranch: (sessionId: string) =>
		ipcRenderer.invoke("session:refreshBranch", sessionId),
	switchBranch: (sessionId: string, branch: string) =>
		ipcRenderer.invoke("session:switchBranch", { sessionId, branch }),
	hasUncommittedChanges: (sessionId: string) =>
		ipcRenderer.invoke("session:hasUncommittedChanges", sessionId),
	forkSession: (sessionId: string, messageId: string) =>
		ipcRenderer.invoke("session:fork", { sessionId, messageId }),
	startSidequest: (input: {
		sidequestId: string;
		parentSessionId: string;
		forkMessageId: string | null;
	}) => ipcRenderer.invoke("sidequest:start", input),
	discardSidequest: (parentSessionId: string) =>
		ipcRenderer.invoke("sidequest:discard", parentSessionId),
	detachSidequest: (parentSessionId: string) =>
		ipcRenderer.invoke("sidequest:detach", parentSessionId),
	promoteSidequest: (parentSessionId: string, messageId: string) =>
		ipcRenderer.invoke("sidequest:promote", { parentSessionId, messageId }),
	setSessionMode: (sessionId: string, mode: SessionMode) =>
		ipcRenderer.invoke("session:setMode", { sessionId, mode }),
	setSessionModel: (sessionId: string, model?: string) =>
		ipcRenderer.invoke("session:setModel", { sessionId, model }),
	getSupportedModels: (sessionId?: string) =>
		ipcRenderer.invoke("session:supportedModels", sessionId),
	respondPermission: (decision: PermissionDecision) =>
		ipcRenderer.send("permission:respond", decision),
	listSessions: () => ipcRenderer.invoke("sessions:list"),
	deleteSession: (sessionId: string, worktreeDeleted?: boolean) =>
		ipcRenderer.invoke("session:delete", sessionId, worktreeDeleted),
	awaitDeleteHook: (sessionId: string) =>
		ipcRenderer.invoke("session:awaitDeleteHook", sessionId),
	listDeletedSessions: () => ipcRenderer.invoke("sessions:listDeleted"),
	restoreDeletedSession: (entryId: string) =>
		ipcRenderer.invoke("sessions:restoreDeleted", entryId),
	renameSession: (sessionId: string, title: string) =>
		ipcRenderer.invoke("session:rename", { sessionId, title }),
	setChimeWhenDone: (sessionId: string, on: boolean) =>
		ipcRenderer.invoke("session:setChimeWhenDone", { sessionId, on }),
	pickFolder: (opts?: { defaultPath?: string }) =>
		ipcRenderer.invoke("dialog:pickFolder", opts ?? {}),
	revealPath: (path: string) => ipcRenderer.invoke("shell:revealPath", path),
	readFile: (request: FileViewRequest) => ipcRenderer.invoke("file:read", request),
	openImageInPreview: (payload: { mediaType?: string; data: string }) =>
		ipcRenderer.invoke("shell:openImage", payload),
	copyImage: (payload: { mediaType?: string; data: string }) =>
		ipcRenderer.invoke("shell:copyImage", payload),
	setUnreadCount: (count: number) =>
		ipcRenderer.send("notifications:setUnreadCount", count),
	playChime: () => ipcRenderer.send("chime:play"),
	setMenuBarTaskColor: (color: "green" | "yellow" | "red" | null) =>
		ipcRenderer.send("menuBar:setTaskColor", color),
	listReadState: () => ipcRenderer.invoke("read:list"),
	markRead: (sessionId: string, ts?: number) =>
		ipcRenderer.invoke("read:mark", { sessionId, ts }),
	markUnread: (sessionId: string) =>
		ipcRenderer.invoke("read:markUnread", { sessionId }),
	getSettings: () => ipcRenderer.invoke("settings:get"),
	setLastUsedWorkspace: (cwd: string) =>
		ipcRenderer.invoke("settings:setLastUsedWorkspace", { cwd }),
	setDefaultModel: (model?: string) =>
		ipcRenderer.invoke("settings:setDefaultModel", { model }),
	setDefaultBabysit: (config?: BabysitConfig) =>
		ipcRenderer.invoke("settings:setDefaultBabysit", { config }),
	setAutoBabysitNewSessions: (on: boolean) =>
		ipcRenderer.invoke("settings:setAutoBabysitNewSessions", { on }),
	setShowIoTokens: (on: boolean) =>
		ipcRenderer.invoke("settings:setShowIoTokens", { on }),
	setShowContextTokens: (on: boolean) =>
		ipcRenderer.invoke("settings:setShowContextTokens", { on }),
	setSessionsSidebarWidth: (width: number) =>
		ipcRenderer.invoke("settings:setSessionsSidebarWidth", { width }),
	setSidequestSidebarWidth: (width: number) =>
		ipcRenderer.invoke("settings:setSidequestSidebarWidth", { width }),
	setTerminalsListHeight: (height: number) =>
		ipcRenderer.invoke("settings:setTerminalsListHeight", { height }),
	setOnSessionDeletePrompt: (prompt?: string) =>
		ipcRenderer.invoke("settings:setOnSessionDeletePrompt", { prompt }),
	listPermissions: () => ipcRenderer.invoke("permissions:list"),
	listBabysit: () => ipcRenderer.invoke("babysit:list"),
	listAutoResumes: () => ipcRenderer.invoke("autoResume:list"),
	setBabysit: (sessionId: string, config: BabysitConfig | null) =>
		ipcRenderer.invoke("babysit:set", { sessionId, config }),
	getRateLimit: () => ipcRenderer.invoke("rateLimit:get"),
	listWorktrees: () => ipcRenderer.invoke("worktrees:list"),
	listWorktreesForBaseDir: (baseDir: string) =>
		ipcRenderer.invoke("worktrees:listForBaseDir", { baseDir }),
	isGitRepo: (baseDir: string) =>
		ipcRenderer.invoke("worktrees:isGitRepo", { baseDir }),
	getBaseBranch: (baseDir: string) =>
		ipcRenderer.invoke("worktrees:baseBranch", { baseDir }),
	listBranches: (baseDir: string) =>
		ipcRenderer.invoke("worktrees:listBranches", { baseDir }),
	createWorktree: (input: CreateWorktreeInput) =>
		ipcRenderer.invoke("worktrees:create", input),
	deleteWorktree: (id: string) => ipcRenderer.invoke("worktrees:delete", id),
	connectSourceControl: () => ipcRenderer.send("scm:connect"),
	autoFixGit: (request: GitFixRequest) => ipcRenderer.invoke("scm:autoFix", request),
	stopAutoFixGit: (checkout: string) => ipcRenderer.invoke("scm:stopAutoFix", checkout),
	commitStaged: (checkout: string, message: string, all: boolean) =>
		ipcRenderer.invoke("scm:commit", checkout, message, all),
	listGroups: () => ipcRenderer.invoke("groups:list"),
	createGroup: (input: CreateSessionGroupInput) =>
		ipcRenderer.invoke("groups:create", input),
	setSessionGroup: (sessionId: string, groupId: string | null) =>
		ipcRenderer.invoke("groups:setSessionGroup", { sessionId, groupId }),
	setGroupCollapsed: (groupId: string, collapsed: boolean) =>
		ipcRenderer.invoke("groups:setCollapsed", { groupId, collapsed }),
	updateGroup: (input: UpdateSessionGroupInput) =>
		ipcRenderer.invoke("groups:update", input),
	listShortcuts: () => ipcRenderer.invoke("shortcuts:list"),
	createShortcut: (input: CreateShortcutInput) =>
		ipcRenderer.invoke("shortcuts:create", input),
	updateShortcut: (input: UpdateShortcutInput) =>
		ipcRenderer.invoke("shortcuts:update", input),
	deleteShortcut: (id: string) => ipcRenderer.invoke("shortcuts:delete", id),
	listSchedules: () => ipcRenderer.invoke("schedules:list"),
	createSchedule: (input: CreateScheduleInput) =>
		ipcRenderer.invoke("schedules:create", input),
	updateSchedule: (input: UpdateScheduleInput) =>
		ipcRenderer.invoke("schedules:update", input),
	removeSchedule: (id: string) => ipcRenderer.invoke("schedules:remove", id),
	setScheduleEnabled: (id: string, enabled: boolean) =>
		ipcRenderer.invoke("schedules:setEnabled", { id, enabled }),
	setScheduleAlwaysShowStatus: (id: string, alwaysShowStatus: boolean) =>
		ipcRenderer.invoke("schedules:setAlwaysShowStatus", {
			id,
			alwaysShowStatus,
		}),
	clearScheduleStatus: (id: string) =>
		ipcRenderer.invoke("schedules:clearStatus", id),
	runScheduleNow: (id: string) => ipcRenderer.invoke("schedules:runNow", id),
	placeSchedules: (input: PlaceSchedulesInput) =>
		ipcRenderer.invoke("schedules:place", input),
	listScheduleGroups: () => ipcRenderer.invoke("scheduleGroups:list"),
	createScheduleGroup: (input: CreateSessionGroupInput) =>
		ipcRenderer.invoke("scheduleGroups:create", input),
	updateScheduleGroup: (input: UpdateSessionGroupInput) =>
		ipcRenderer.invoke("scheduleGroups:update", input),
	setScheduleGroupCollapsed: (groupId: string, collapsed: boolean) =>
		ipcRenderer.invoke("scheduleGroups:setCollapsed", { groupId, collapsed }),
	listSkills: () => ipcRenderer.invoke("skills:list"),
	openSkillsFolder: () => ipcRenderer.invoke("skills:openFolder"),
	getAppInfo: () => ipcRenderer.invoke("appInfo:get"),
	toggleDevTools: () => ipcRenderer.invoke("devtools:toggle"),
	closeWindow: () => ipcRenderer.invoke("window:close"),
	minimizeWindow: () => ipcRenderer.invoke("window:minimize"),
	zoomWindow: (mode: "fullscreen" | "zoom") =>
		ipcRenderer.invoke("window:zoom", mode),
	readActivityLog: () => ipcRenderer.invoke("activityLog:read"),
	clearActivityLog: () => ipcRenderer.invoke("activityLog:clear"),
	revealActivityLog: () => ipcRenderer.invoke("activityLog:reveal"),
	readPmsetSchedule: () => ipcRenderer.invoke("activityLog:pmsetSched"),
	readWakeError: () => ipcRenderer.invoke("activityLog:wakeError"),
	listCaffeinate: () => ipcRenderer.invoke("activityLog:caffeinate"),
	checkForUpdate: () => ipcRenderer.invoke("updater:check"),
	installUpdate: (downloadUrl: string) =>
		ipcRenderer.invoke("updater:install", downloadUrl),
	dictationModelStatus: () => ipcRenderer.invoke("dictation:modelStatus"),
	downloadDictationModel: () => ipcRenderer.invoke("dictation:downloadModel"),
	requestMicAccess: () => ipcRenderer.invoke("dictation:requestMicAccess"),
	transcribeDictation: (pcm: Float32Array) =>
		ipcRenderer.invoke("dictation:transcribe", pcm),
	mcpStatus: (cwd: string) => ipcRenderer.invoke("mcp:status", { cwd }),
	mcpReconnect: (cwd: string, name: string) =>
		ipcRenderer.invoke("mcp:reconnect", { cwd, name }),
	mcpToggle: (cwd: string, name: string, enabled: boolean) =>
		ipcRenderer.invoke("mcp:toggle", { cwd, name, enabled }),
	mcpAuthenticate: (cwd: string, name: string) =>
		ipcRenderer.invoke("mcp:authenticate", { cwd, name }),
	mcpRelease: (cwd: string) => ipcRenderer.invoke("mcp:release", { cwd }),
	listTerminals: () => ipcRenderer.invoke("terminals:list"),
	createTerminal: (cwd?: string, splitFrom?: string) =>
		ipcRenderer.invoke("terminals:create", cwd, splitFrom),
	terminalSnapshot: (id: string) => ipcRenderer.invoke("terminals:snapshot", id),
	killTerminal: (id: string) => ipcRenderer.invoke("terminals:kill", id),
	killTerminalGroup: (groupId: string) =>
		ipcRenderer.invoke("terminals:killGroup", groupId),
	stopTerminal: (id: string) => ipcRenderer.invoke("terminals:stop", id),
	rerunTerminal: (id: string) => ipcRenderer.invoke("terminals:rerun", id),
	stopTerminalGroup: (groupId: string) =>
		ipcRenderer.invoke("terminals:stopGroup", groupId),
	rerunTerminalGroup: (groupId: string) =>
		ipcRenderer.invoke("terminals:rerunGroup", groupId),
	restartTerminalGroup: (groupId: string) =>
		ipcRenderer.invoke("terminals:restartGroup", groupId),
	renameTerminalGroup: (groupId: string, name: string) =>
		ipcRenderer.invoke("terminals:renameGroup", groupId, name),
	listTerminalConfigs: () => ipcRenderer.invoke("terminals:listConfigs"),
	saveTerminalConfig: (groupId: string, name: string) =>
		ipcRenderer.invoke("terminals:saveConfig", groupId, name),
	loadTerminalConfig: (configId: string, groupId?: string) =>
		ipcRenderer.invoke("terminals:loadConfig", configId, groupId),
	deleteTerminalConfig: (configId: string) =>
		ipcRenderer.invoke("terminals:deleteConfig", configId),
	writeTerminal: (id: string, data: string) =>
		ipcRenderer.send("terminals:write", id, data),
	resizeTerminal: (id: string, cols: number, rows: number) =>
		ipcRenderer.send("terminals:resize", id, cols, rows),
	syncQueue: (payload: QueueSyncPayload) =>
		ipcRenderer.send(QUEUE_IPC.sync, payload),
	resetQueueMirror: () => ipcRenderer.send(QUEUE_IPC.reset),
	remote: {
		getState: () => ipcRenderer.invoke(REMOTE_IPC.getState),
		setEnabled: (enabled: boolean) =>
			ipcRenderer.invoke(REMOTE_IPC.setEnabled, enabled),
		resetPairing: () => ipcRenderer.invoke(REMOTE_IPC.resetPairing),
		onChanged: (fn: (state: unknown) => void) => {
			const listener = (_e: IpcRendererEvent, state: unknown) => fn(state);
			ipcRenderer.on(REMOTE_IPC.changed, listener);
			return () => {
				ipcRenderer.removeListener(REMOTE_IPC.changed, listener);
			};
		},
	},
	on: (channel: string, fn: (payload: unknown) => void) => {
		const listener = (_e: IpcRendererEvent, payload: unknown) => fn(payload);
		ipcRenderer.on(channel, listener);
		return () => {
			ipcRenderer.removeListener(channel, listener);
		};
	},
};

if (process.contextIsolated) {
	try {
		contextBridge.exposeInMainWorld("electron", electronAPI);
		contextBridge.exposeInMainWorld("api", api);
		contextBridge.exposeInMainWorld("claude", claude);
	} catch (error) {
		console.error(error);
	}
} else {
	// @ts-expect-error global window typing
	window.electron = electronAPI;
	// @ts-expect-error global window typing
	window.api = api;
	// @ts-expect-error global window typing
	window.claude = claude;
}
