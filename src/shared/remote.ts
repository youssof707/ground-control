import { z } from "zod";
import { SessionModeSchema, SessionStatusSchema } from "./schemas/claude_session";
import { ScheduleStatusColorSchema } from "./schemas/schedules";

export const REMOTE_PORT_PROD = 41751;
export const REMOTE_PORT_DEV = 41752;
export const REMOTE_PAIR_SCHEME = "gcremote";
export const SESSION_HOLD_QUEUE_CHANNEL = "session:holdQueue";

export const RemoteSessionSummarySchema = z.object({
	id: z.string(),
	title: z.string(),
	status: SessionStatusSchema,
	mode: SessionModeSchema,
	cwd: z.string(),
	folderName: z.string(),
	model: z.string().nullable(),
	updatedAt: z.number(),
	pendingPermissions: z.number(),
	isScheduled: z.boolean(),
});
export type RemoteSessionSummary = z.infer<typeof RemoteSessionSummarySchema>;

export const RemoteTranscriptKindSchema = z.enum([
	"user",
	"assistant",
	"thinking",
	"tool",
	"marker",
]);
export type RemoteTranscriptKind = z.infer<typeof RemoteTranscriptKindSchema>;

export const RemoteTranscriptItemSchema = z.object({
	id: z.string(),
	ts: z.number(),
	kind: RemoteTranscriptKindSchema,
	text: z.string(),
	toolName: z.string().optional(),
	toolSummary: z.string().optional(),
	isError: z.boolean().optional(),
});
export type RemoteTranscriptItem = z.infer<typeof RemoteTranscriptItemSchema>;

export const RemotePermissionKindSchema = z.enum(["tool", "plan", "question"]);
export type RemotePermissionKind = z.infer<typeof RemotePermissionKindSchema>;

export const RemotePermissionRequestSchema = z.object({
	requestId: z.string(),
	sessionId: z.string(),
	toolName: z.string(),
	input: z.record(z.string(), z.unknown()),
	kind: RemotePermissionKindSchema,
});
export type RemotePermissionRequest = z.infer<typeof RemotePermissionRequestSchema>;

export const RemoteScheduleSummarySchema = z.object({
	id: z.string(),
	name: z.string(),
	enabled: z.boolean(),
	timingLabel: z.string(),
	nextRunAt: z.number().nullable(),
	lastStatus: z
		.object({ color: ScheduleStatusColorSchema, line: z.string(), at: z.number() })
		.nullable(),
	lastRunAt: z.number().nullable(),
	running: z.boolean(),
});
export type RemoteScheduleSummary = z.infer<typeof RemoteScheduleSummarySchema>;

export const RemoteWorkspaceSchema = z.object({
	cwd: z.string(),
	folderName: z.string(),
});
export type RemoteWorkspace = z.infer<typeof RemoteWorkspaceSchema>;

export const RemoteInfoSchema = z.object({
	name: z.string(),
	version: z.string(),
	tailnetIp: z.string(),
});
export type RemoteInfo = z.infer<typeof RemoteInfoSchema>;

export const RemoteStartSessionBodySchema = z.object({
	cwd: z.string().min(1),
	prompt: z.string().min(1).max(100_000),
	mode: SessionModeSchema,
});
export type RemoteStartSessionBody = z.infer<typeof RemoteStartSessionBodySchema>;

export const RemoteSendMessageBodySchema = z.object({
	text: z.string().min(1).max(100_000),
});
export type RemoteSendMessageBody = z.infer<typeof RemoteSendMessageBodySchema>;

export const RemotePermissionDecisionBodySchema = z.discriminatedUnion("behavior", [
	z.object({
		behavior: z.literal("allow"),
		answers: z.record(z.string(), z.string()).optional(),
	}),
	z.object({
		behavior: z.literal("deny"),
		message: z.string().max(2000).optional(),
	}),
]);
export type RemotePermissionDecisionBody = z.infer<
	typeof RemotePermissionDecisionBodySchema
>;

export const RemoteSetScheduleEnabledBodySchema = z.object({
	enabled: z.boolean(),
});

export type RemoteEvent =
	| { type: "session"; session: RemoteSessionSummary }
	| { type: "sessionRemoved"; sessionId: string }
	| { type: "transcript"; sessionId: string; item: RemoteTranscriptItem }
	| { type: "permissions"; requests: RemotePermissionRequest[] }
	| { type: "schedules"; schedules: RemoteScheduleSummary[] }
	| { type: "resync" };

export type RemoteStatus = "off" | "waiting" | "listening" | "error";

export interface RemotePairing {
	url: string;
	qrDataUrl: string;
}

export interface RemoteState {
	enabled: boolean;
	status: RemoteStatus;
	tailnetIp: string | null;
	port: number;
	error: string | null;
	pairing: RemotePairing | null;
}

export const REMOTE_IPC = {
	getState: "remote:getState",
	setEnabled: "remote:setEnabled",
	resetPairing: "remote:resetPairing",
	changed: "remote:changed",
} as const;
