import type { SessionManager } from "../sessions/SessionManager";
import type { PermissionBroker } from "../sessions/PermissionBroker";
import type { ClaudeSessionFull } from "../../shared/schemas/claude_session";
import type { Schedule } from "../../shared/schemas/schedules";

export type BroadcastTap = (channel: string, payload: unknown) => void;

export interface RemoteDeps {
	manager: Pick<
		SessionManager,
		"getSession" | "run" | "resume" | "pushUserMessage" | "interrupt" | "isSidequest"
	>;
	broker: Pick<PermissionBroker, "listPending" | "respond">;
	listSessions(): ClaudeSessionFull[];
	getStoredSession(id: string): ClaudeSessionFull | null;
	lastUsedWorkspace(): string | undefined;
	defaultModel(): string | undefined;
	directoryExists(path: string): Promise<boolean>;
	listSchedules(): Schedule[];
	getSchedule(id: string): Schedule | undefined;
	runSchedule(id: string): Promise<unknown>;
	setScheduleEnabled(id: string, enabled: boolean): Promise<unknown>;
	addBroadcastTap(tap: BroadcastTap): () => void;
	holdQueuedMessages(sessionId: string): void;
	appVersion(): string;
	machineName(): string;
}
