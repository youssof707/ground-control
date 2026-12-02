import type { SessionManager } from "../sessions/SessionManager";
import type { PermissionBroker } from "../sessions/PermissionBroker";
import type { ClaudeSessionFull } from "../../shared/schemas/claude_session";
import type { Schedule, ScheduleGroup } from "../../shared/schemas/schedules";
import type { SessionGroup } from "../../shared/schemas/session_groups";
import type { Worktree } from "../../shared/schemas/worktrees";
import type { DeletedSessionEntry } from "../../shared/claude-sessions/undo";
import type { BabysitConfig } from "../../shared/claude-sessions/babysit";
import type {
	QueueEnqueuePayload,
	QueueMirrorItem,
	RemoteModel,
	RemoteScheduleDefaults,
	RemoteScheduleInput,
	RemoteSessionQueue,
} from "../../shared/remote";

export type BroadcastTap = (channel: string, payload: unknown) => void;

export interface RemoteDeps {
	manager: Pick<
		SessionManager,
		| "getSession"
		| "run"
		| "resume"
		| "pushUserMessage"
		| "interrupt"
		| "isSidequest"
		| "listBackgroundTasks"
		| "stopBackgroundTask"
		| "setModel"
	>;
	broker: Pick<PermissionBroker, "listPending" | "respond">;
	listSessions(): ClaudeSessionFull[];
	getStoredSession(id: string): ClaudeSessionFull | null;
	getGroup(id: string): SessionGroup | undefined;
	getWorktree(id: string): Worktree | undefined;
	renameSession(id: string, title: string): Promise<void>;
	babysitOf(id: string): BabysitConfig | null;
	setBabysit(id: string, config: BabysitConfig | null): BabysitConfig | null;
	deleteSession(id: string): Promise<void>;
	listDeletedSessions(): DeletedSessionEntry[];
	restoreDeletedSession(entryId: string): Promise<ClaudeSessionFull>;
	lastUsedWorkspace(): string | undefined;
	defaultModel(): string | undefined;
	directoryExists(path: string): Promise<boolean>;
	listSchedules(): Schedule[];
	listScheduleGroups(): ScheduleGroup[];
	getSchedule(id: string): Schedule | undefined;
	runSchedule(id: string): Promise<unknown>;
	setScheduleEnabled(id: string, enabled: boolean): Promise<unknown>;
	createSchedule(input: RemoteScheduleInput): Promise<Schedule>;
	updateSchedule(id: string, input: RemoteScheduleInput): Promise<Schedule>;
	removeSchedule(id: string): Promise<unknown>;
	stopScheduledRun(sessionId: string): Promise<unknown>;
	clearScheduleStatus(id: string): Promise<unknown>;
	setScheduleAlwaysShow(id: string, alwaysShowStatus: boolean): Promise<unknown>;
	scheduleDefaults(): RemoteScheduleDefaults;
	listModels(sessionId?: string): Promise<RemoteModel[]>;
	addBroadcastTap(tap: BroadcastTap): () => void;
	holdQueuedMessages(sessionId: string): void;
	queueOf(sessionId: string): RemoteSessionQueue;
	enqueueMessage(payload: QueueEnqueuePayload): boolean;
	takeQueuedMessage(sessionId: string, messageId: string): QueueMirrorItem | null;
	reorderQueue(sessionId: string, ids: string[]): boolean;
	appVersion(): string;
	machineName(): string;
}
