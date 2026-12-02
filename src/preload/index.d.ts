import type {
	ClaudeSession,
	ClaudeSessionFull,
	PermissionDecision,
	PermissionRequest,
	SessionMode,
	StartSessionInput,
	UserTurn,
} from "../shared/schemas/claude_session";
import type {
	DeleteSessionResult,
	DeletedSessionEntry,
	RestoreDeletedResult,
} from "../shared/claude-sessions/undo";
import type { BabysitConfig } from "../shared/claude-sessions/babysit";
import type { GitFixRequest, GitFixResult, ScmCommitResult } from "../shared/schemas/source_control";
import type { FileViewRequest, FileViewResult } from "../shared/schemas/file_view";
import type {
	ActivityLogSnapshot,
	CaffeinateProcess,
} from "../shared/activityLog";
import type { LiveBackgroundTask } from "../shared/claude-sessions/types";
import type { ReadStateFile } from "../shared/schemas/read_state";
import type { AppSettingsFile } from "../shared/schemas/app_settings";
import type {
	CreateWorktreeInput,
	LocalBranch,
	Worktree,
} from "../shared/schemas/worktrees";
import type {
	CreateSessionGroupInput,
	SessionGroup,
	UpdateSessionGroupInput,
} from "../shared/schemas/session_groups";
import type {
	CreateShortcutInput,
	Shortcut,
	UpdateShortcutInput,
} from "../shared/schemas/shortcuts";
import type {
	CreateScheduleInput,
	PlaceSchedulesInput,
	Schedule,
	ScheduleGroup,
	UpdateScheduleInput,
} from "../shared/schemas/schedules";
import type { Skill } from "../shared/schemas/skills";
import type { QueueSyncPayload, RemoteState } from "../shared/remote";
import type { McpAuthStart, McpServerView } from "../shared/schemas/mcp";
import type {
	TerminalConfig,
	TerminalInfo,
	TerminalSnapshot,
} from "../shared/schemas/terminals";
import type {
	ModelInfo,
	SDKRateLimitInfo,
} from "@anthropic-ai/claude-agent-sdk";

export type { ModelInfo };

export type RateLimitType = NonNullable<SDKRateLimitInfo["rateLimitType"]>;
export type RateLimitSnapshot = Partial<Record<RateLimitType, SDKRateLimitInfo>>;

declare global {
	interface Window {
		claude: {
			startSession: (input: StartSessionInput) => Promise<ClaudeSession>;
			cancelSession: (sessionId: string) => Promise<void>;
			sendUserMessage: (turn: UserTurn) => Promise<void>;
			finishSession: (sessionId: string) => Promise<void>;
			interruptSession: (
				sessionId: string,
				options?: { keepBackgroundTasks?: boolean },
			) => Promise<void>;
			stopScheduledRun: (sessionId: string) => Promise<void>;
			stopTask: (sessionId: string, taskId: string) => Promise<void>;
			listTasks: (sessionId: string) => Promise<LiveBackgroundTask[]>;
			listDetachedTasks: () => Promise<Record<string, LiveBackgroundTask[]>>;
			resumeSession: (sessionId: string) => Promise<void>;
			retryUsageLimit: (sessionId: string) => Promise<void>;
			refreshBranch: (sessionId: string) => Promise<void>;
			switchBranch: (sessionId: string, branch: string) => Promise<void>;
			hasUncommittedChanges: (sessionId: string) => Promise<boolean>;
			forkSession: (
				sessionId: string,
				messageId: string,
			) => Promise<ClaudeSession>;
			startSidequest: (input: {
				sidequestId: string;
				parentSessionId: string;
				forkMessageId: string | null;
			}) => Promise<ClaudeSession>;
			discardSidequest: (parentSessionId: string) => Promise<void>;
			detachSidequest: (parentSessionId: string) => Promise<ClaudeSession>;
			/** Fork a sidequest reply into a real, persisted session. */
			promoteSidequest: (
				parentSessionId: string,
				messageId: string,
			) => Promise<ClaudeSession>;
			setSessionMode: (
				sessionId: string,
				mode: SessionMode,
			) => Promise<void>;
			setSessionModel: (
				sessionId: string,
				model?: string,
			) => Promise<void>;
			getSupportedModels: (sessionId?: string) => Promise<ModelInfo[]>;
			respondPermission: (decision: PermissionDecision) => void;
			listSessions: () => Promise<ClaudeSessionFull[]>;
			deleteSession: (
				sessionId: string,
				worktreeDeleted?: boolean,
			) => Promise<DeleteSessionResult>;
			awaitDeleteHook: (sessionId: string) => Promise<void>;
			listDeletedSessions: () => Promise<DeletedSessionEntry[]>;
			restoreDeletedSession: (
				entryId: string,
			) => Promise<RestoreDeletedResult>;
			renameSession: (sessionId: string, title: string) => Promise<void>;
			setChimeWhenDone: (sessionId: string, on: boolean) => Promise<void>;
			pickFolder: (opts?: { defaultPath?: string }) => Promise<string | null>;
			revealPath: (path: string) => Promise<void>;
			readFile: (request: FileViewRequest) => Promise<FileViewResult>;
			openImageInPreview: (payload: {
				mediaType?: string;
				data: string;
			}) => Promise<void>;
			copyImage: (payload: {
				mediaType?: string;
				data: string;
			}) => Promise<void>;
			setUnreadCount: (count: number) => void;
			playChime: () => void;
			setMenuBarTaskColor: (color: "green" | "yellow" | "red" | null) => void;
			listReadState: () => Promise<ReadStateFile>;
			markRead: (sessionId: string, ts?: number) => Promise<void>;
			markUnread: (sessionId: string) => Promise<void>;
			getSettings: () => Promise<AppSettingsFile>;
			setLastUsedWorkspace: (cwd: string) => Promise<void>;
			setDefaultModel: (model?: string) => Promise<void>;
			setDefaultBabysit: (config?: BabysitConfig) => Promise<void>;
			setAutoBabysitNewSessions: (on: boolean) => Promise<void>;
			setShowIoTokens: (on: boolean) => Promise<void>;
			setShowContextTokens: (on: boolean) => Promise<void>;
			setSessionsSidebarWidth: (width: number) => Promise<void>;
			setSidequestSidebarWidth: (width: number) => Promise<void>;
			setTerminalsListHeight: (height: number) => Promise<void>;
			setOnSessionDeletePrompt: (prompt?: string) => Promise<void>;
			listPermissions: () => Promise<PermissionRequest[]>;
			/** Every session currently being babysat, keyed by session id. */
			listBabysit: () => Promise<Record<string, BabysitConfig>>;
			listAutoResumes: () => Promise<Record<string, number>>;
			/**
			 * Start, update or stop (`null`) babysitting a session. Resolves
			 * to the stored config, or null when babysitting is now off —
			 * which is also what a config with every rule on "do nothing"
			 * produces. In memory only; never persisted.
			 */
			setBabysit: (
				sessionId: string,
				config: BabysitConfig | null,
			) => Promise<BabysitConfig | null>;
			getRateLimit: () => Promise<RateLimitSnapshot>;
			listWorktrees: () => Promise<Worktree[]>;
			listWorktreesForBaseDir: (baseDir: string) => Promise<Worktree[]>;
			isGitRepo: (baseDir: string) => Promise<boolean>;
			getBaseBranch: (baseDir: string) => Promise<string | undefined>;
			listBranches: (baseDir: string) => Promise<LocalBranch[]>;
			createWorktree: (input: CreateWorktreeInput) => Promise<Worktree>;
			deleteWorktree: (id: string) => Promise<void>;
			connectSourceControl: () => void;
			autoFixGit: (request: GitFixRequest) => Promise<GitFixResult>;
			stopAutoFixGit: (checkout: string) => Promise<void>;
			commitStaged: (checkout: string, message: string, all: boolean) => Promise<ScmCommitResult>;
			listGroups: () => Promise<SessionGroup[]>;
			createGroup: (input: CreateSessionGroupInput) => Promise<SessionGroup>;
			setSessionGroup: (
				sessionId: string,
				groupId: string | null,
			) => Promise<void>;
			setGroupCollapsed: (
				groupId: string,
				collapsed: boolean,
			) => Promise<void>;
			updateGroup: (input: UpdateSessionGroupInput) => Promise<void>;
			listShortcuts: () => Promise<Shortcut[]>;
			createShortcut: (input: CreateShortcutInput) => Promise<Shortcut>;
			updateShortcut: (input: UpdateShortcutInput) => Promise<Shortcut>;
			deleteShortcut: (id: string) => Promise<void>;
			listSchedules: () => Promise<Schedule[]>;
			createSchedule: (input: CreateScheduleInput) => Promise<Schedule>;
			updateSchedule: (input: UpdateScheduleInput) => Promise<Schedule>;
			removeSchedule: (id: string) => Promise<void>;
			setScheduleEnabled: (id: string, enabled: boolean) => Promise<Schedule>;
			setScheduleAlwaysShowStatus: (
				id: string,
				alwaysShowStatus: boolean,
			) => Promise<Schedule>;
			clearScheduleStatus: (id: string) => Promise<void>;
			runScheduleNow: (id: string) => Promise<string>;
			placeSchedules: (input: PlaceSchedulesInput) => Promise<void>;
			listScheduleGroups: () => Promise<ScheduleGroup[]>;
			createScheduleGroup: (
				input: CreateSessionGroupInput,
			) => Promise<ScheduleGroup>;
			updateScheduleGroup: (input: UpdateSessionGroupInput) => Promise<void>;
			setScheduleGroupCollapsed: (
				groupId: string,
				collapsed: boolean,
			) => Promise<void>;
			listSkills: () => Promise<Skill[]>;
			openSkillsFolder: () => Promise<void>;
			getAppInfo: () => Promise<{
				env: "dev" | "prod";
				storeFolder: string;
			}>;
			toggleDevTools: () => Promise<void>;
			closeWindow: () => Promise<void>;
			minimizeWindow: () => Promise<void>;
			zoomWindow: (mode: "fullscreen" | "zoom") => Promise<void>;
			readActivityLog: () => Promise<ActivityLogSnapshot>;
			clearActivityLog: () => Promise<void>;
			revealActivityLog: () => Promise<void>;
			readPmsetSchedule: () => Promise<string | null>;
			readWakeError: () => Promise<string | null>;
			listCaffeinate: () => Promise<CaffeinateProcess[]>;
			checkForUpdate: () => Promise<{
				available: boolean;
				currentVersion: string;
				latestVersion: string | null;
				downloadUrl: string | null;
				releaseUrl: string | null;
				releaseNotes: string | null;
				error?: string;
			}>;
			installUpdate: (downloadUrl: string) => Promise<void>;
			dictationModelStatus: () => Promise<{
				state: "ready" | "absent" | "downloading";
			}>;
			downloadDictationModel: () => Promise<void>;
			requestMicAccess: () => Promise<boolean>;
			transcribeDictation: (pcm: Float32Array) => Promise<string>;
			mcpStatus: (cwd: string) => Promise<McpServerView[]>;
			mcpReconnect: (cwd: string, name: string) => Promise<void>;
			mcpToggle: (cwd: string, name: string, enabled: boolean) => Promise<void>;
			mcpAuthenticate: (cwd: string, name: string) => Promise<McpAuthStart>;
			mcpRelease: (cwd: string) => Promise<void>;
			listTerminals: () => Promise<TerminalInfo[]>;
			createTerminal: (
				cwd?: string,
				splitFrom?: string,
			) => Promise<TerminalInfo | null>;
			terminalSnapshot: (id: string) => Promise<TerminalSnapshot | null>;
			killTerminal: (id: string) => Promise<void>;
			killTerminalGroup: (groupId: string) => Promise<void>;
			stopTerminal: (id: string) => Promise<void>;
			rerunTerminal: (id: string) => Promise<void>;
			stopTerminalGroup: (groupId: string) => Promise<void>;
			rerunTerminalGroup: (groupId: string) => Promise<void>;
			restartTerminalGroup: (groupId: string) => Promise<void>;
			renameTerminalGroup: (groupId: string, name: string) => Promise<void>;
			listTerminalConfigs: () => Promise<TerminalConfig[]>;
			saveTerminalConfig: (
				groupId: string,
				name: string,
			) => Promise<TerminalConfig | null>;
			loadTerminalConfig: (
				configId: string,
				groupId?: string,
			) => Promise<string | null>;
			deleteTerminalConfig: (configId: string) => Promise<void>;
			writeTerminal: (id: string, data: string) => void;
			resizeTerminal: (id: string, cols: number, rows: number) => void;
			syncQueue: (payload: QueueSyncPayload) => void;
			resetQueueMirror: () => void;
			remote: {
				getState: () => Promise<RemoteState>;
				setEnabled: (enabled: boolean) => Promise<RemoteState>;
				resetPairing: () => Promise<RemoteState>;
				onChanged: (fn: (state: RemoteState) => void) => () => void;
			};
			on: (channel: string, fn: (payload: unknown) => void) => () => void;
		};
	}
}

export {};
