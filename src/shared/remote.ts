import { z } from "zod";
import { SessionModeSchema, SessionStatusSchema } from "./schemas/claude_session";
import { BabysitConfigSchema } from "./schemas/app_settings";
import { ScheduleKindSchema, ScheduleStatusColorSchema } from "./schemas/schedules";
import { WorktreeColorSchema } from "./schemas/worktrees";

export const REMOTE_PORT_PROD = 41751;
export const REMOTE_PORT_DEV = 41752;
export const REMOTE_PAIR_SCHEME = "gcremote";
export const SESSION_HOLD_QUEUE_CHANNEL = "session:holdQueue";
export const QUEUE_IPC = {
	sync: "queue:sync",
	reset: "queue:reset",
	enqueue: "queue:remoteEnqueue",
	cancel: "queue:remoteCancel",
	reorder: "queue:remoteReorder",
} as const;
export const QUEUE_CHANGED_CHANNEL = "remote:queueChanged";

export const RemoteSessionGroupSchema = z.object({
	id: z.string(),
	name: z.string(),
	color: WorktreeColorSchema,
	createdAt: z.number(),
});
export type RemoteSessionGroup = z.infer<typeof RemoteSessionGroupSchema>;

export const RemoteSessionWorktreeSchema = z.object({
	id: z.string(),
	name: z.string(),
	baseDir: z.string(),
	color: WorktreeColorSchema,
});
export type RemoteSessionWorktree = z.infer<typeof RemoteSessionWorktreeSchema>;

export const RemoteSessionSummarySchema = z.object({
	id: z.string(),
	title: z.string(),
	status: SessionStatusSchema,
	mode: SessionModeSchema,
	cwd: z.string(),
	folderName: z.string(),
	model: z.string().nullable(),
	displayedModel: z.string().nullable(),
	modelPending: z.boolean(),
	contextTokens: z.number().nullable(),
	usage: z.object({ input: z.number(), output: z.number() }).nullable(),
	createdAt: z.number(),
	updatedAt: z.number(),
	pendingPermissions: z.number(),
	backgroundTasks: z.number(),
	isScheduled: z.boolean(),
	group: RemoteSessionGroupSchema.nullable(),
	worktree: RemoteSessionWorktreeSchema.nullable(),
	babysit: BabysitConfigSchema.nullable(),
});
export type RemoteSessionSummary = z.infer<typeof RemoteSessionSummarySchema>;

export const RemoteDeletedSessionSchema = z.object({
	id: z.string(),
	sessionId: z.string(),
	title: z.string(),
	folderName: z.string(),
	deletedAt: z.number(),
	worktreeDeleted: z.boolean(),
});
export type RemoteDeletedSession = z.infer<typeof RemoteDeletedSessionSchema>;

export const RemoteTranscriptKindSchema = z.enum([
	"user",
	"assistant",
	"thinking",
	"tool",
	"marker",
]);
export type RemoteTranscriptKind = z.infer<typeof RemoteTranscriptKindSchema>;

export const REMOTE_IMAGE_MEDIA_TYPES = [
	"image/jpeg",
	"image/png",
	"image/gif",
	"image/webp",
] as const;

export const RemoteTranscriptImageSchema = z.object({
	mediaType: z.enum(REMOTE_IMAGE_MEDIA_TYPES),
	data: z.string(),
});
export type RemoteTranscriptImage = z.infer<typeof RemoteTranscriptImageSchema>;

export const RemoteTranscriptItemSchema = z.object({
	id: z.string(),
	ts: z.number(),
	kind: RemoteTranscriptKindSchema,
	text: z.string(),
	toolName: z.string().optional(),
	toolSummary: z.string().optional(),
	isError: z.boolean().optional(),
	images: z.array(RemoteTranscriptImageSchema).optional(),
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
	title: z.string(),
	prompt: z.string(),
	cwd: z.string(),
	folderName: z.string(),
	model: z.string().nullable(),
	kind: ScheduleKindSchema,
	babysit: BabysitConfigSchema.nullable(),
	alwaysShowStatus: z.boolean(),
	chimeOnYellow: z.boolean(),
	chimeOnRed: z.boolean(),
	sessionId: z.string().nullable(),
	lastSkipReason: z.string().nullable(),
	lastError: z.string().nullable(),
	group: RemoteSessionGroupSchema.nullable(),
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

export const REMOTE_MAX_IMAGES = 8;
export const REMOTE_MESSAGE_BODY_LIMIT = 40 * 1024 * 1024;

export const RemoteImageAttachmentSchema = z.object({
	mediaType: z.enum(REMOTE_IMAGE_MEDIA_TYPES),
	data: z
		.string()
		.min(1)
		.max(5 * 1024 * 1024)
		.regex(/^[A-Za-z0-9+/]+={0,2}$/),
});
export type RemoteImageAttachment = z.infer<typeof RemoteImageAttachmentSchema>;

export const RemoteStartSessionBodySchema = z
	.object({
		cwd: z.string().min(1),
		prompt: z.string().max(100_000).default(""),
		images: z.array(RemoteImageAttachmentSchema).max(REMOTE_MAX_IMAGES).default([]),
		mode: SessionModeSchema,
	})
	.refine((body) => body.prompt.trim().length > 0 || body.images.length > 0, {
		message: "Prompt is empty",
	});
export type RemoteStartSessionBody = z.infer<typeof RemoteStartSessionBodySchema>;

const RemoteModelChoiceSchema = z.object({
	model: z.string().min(1).max(200).nullable(),
});

export type RemoteModelChoice = z.infer<typeof RemoteModelChoiceSchema>;

export const RemoteSendMessageBodySchema = z
	.object({
		text: z.string().max(100_000).default(""),
		images: z.array(RemoteImageAttachmentSchema).max(REMOTE_MAX_IMAGES).default([]),
		switchModel: RemoteModelChoiceSchema.optional(),
	})
	.refine((body) => body.text.trim().length > 0 || body.images.length > 0, {
		message: "Message is empty",
	});

export const QueueMirrorItemSchema = z.object({
	id: z.string().min(1),
	text: z.string(),
	images: z.array(
		z.object({ mediaType: z.enum(REMOTE_IMAGE_MEDIA_TYPES), data: z.string() }),
	),
	queuedAt: z.number(),
	error: z.string().nullable(),
});
export type QueueMirrorItem = z.infer<typeof QueueMirrorItemSchema>;

export const QueueSyncPayloadSchema = z.object({
	sessionId: z.string().min(1),
	held: z.boolean(),
	items: z.array(QueueMirrorItemSchema),
});
export type QueueSyncPayload = z.infer<typeof QueueSyncPayloadSchema>;

export interface QueueEnqueuePayload {
	sessionId: string;
	id: string;
	text: string;
	images: RemoteImageAttachment[];
	queuedAt: number;
	switchModel?: RemoteModelChoice;
}

export interface QueueCancelPayload {
	sessionId: string;
	messageId: string;
}

export interface QueueReorderPayload {
	sessionId: string;
	ids: string[];
}

export const RemoteReorderQueueBodySchema = z.object({
	ids: z.array(z.string().min(1)).min(1).max(200),
});

export interface RemoteQueuedMessage {
	id: string;
	text: string;
	imageCount: number;
	queuedAt: number;
	error: string | null;
}

export interface RemoteSessionQueue {
	held: boolean;
	items: RemoteQueuedMessage[];
}

export interface RemoteSessionGit {
	branch: string | null;
	head: string | null;
	changed: number;
}

export interface RemoteBackgroundTask {
	id: string;
	type: string | null;
	description: string;
	startedAt: number;
	dueAt: number | null;
	schedule: string | null;
}

export interface RemoteTakenMessage {
	text: string;
	images: RemoteImageAttachment[];
}

const REMOTE_MAX_TITLE_LENGTH = 200;

export const RemoteRenameSessionBodySchema = z.object({
	title: z
		.string()
		.trim()
		.min(1)
		.transform((title) => title.slice(0, REMOTE_MAX_TITLE_LENGTH).trimEnd()),
});
export type RemoteRenameSessionBody = z.infer<typeof RemoteRenameSessionBodySchema>;
export type RemoteSendMessageBody = z.infer<typeof RemoteSendMessageBodySchema>;

export const RemoteSetSessionModelBodySchema = RemoteModelChoiceSchema.extend({
	resume: z.boolean().default(false),
});

export const RemotePermissionDecisionBodySchema = z.discriminatedUnion("behavior", [
	z.object({
		behavior: z.literal("allow"),
		answers: z.record(z.string(), z.string()).optional(),
		switchModel: RemoteModelChoiceSchema.optional(),
	}),
	z.object({
		behavior: z.literal("deny"),
		message: z.string().max(2000).optional(),
		switchModel: RemoteModelChoiceSchema.optional(),
	}),
]);
export type RemotePermissionDecisionBody = z.infer<
	typeof RemotePermissionDecisionBodySchema
>;

export const RemoteSetScheduleEnabledBodySchema = z.object({
	enabled: z.boolean(),
});

export const RemoteSetSessionBabysitBodySchema = z.object({
	config: BabysitConfigSchema.nullable(),
});

export const RemoteSetScheduleAlwaysShowBodySchema = z.object({
	alwaysShowStatus: z.boolean(),
});

export const RemoteScheduleInputSchema = z.object({
	title: z.string().max(200).optional(),
	prompt: z.string().min(1).max(100_000),
	cwd: z.string().min(1),
	model: z.string().min(1).optional(),
	kind: ScheduleKindSchema,
	babysit: BabysitConfigSchema.optional(),
	alwaysShowStatus: z.boolean().optional(),
	chimeOnYellow: z.boolean().optional(),
	chimeOnRed: z.boolean().optional(),
});
export type RemoteScheduleInput = z.infer<typeof RemoteScheduleInputSchema>;

export const RemoteModelSchema = z.object({
	value: z.string(),
	displayName: z.string(),
	description: z.string(),
});
export type RemoteModel = z.infer<typeof RemoteModelSchema>;

export const RemoteModelRowSchema = z.object({
	value: z.string().nullable(),
	title: z.string(),
	subtitle: z.string().nullable(),
	selected: z.boolean(),
});
export type RemoteModelRow = z.infer<typeof RemoteModelRowSchema>;

export interface RemoteScheduleDefaults {
	defaultModel: string | null;
	defaultBabysit: z.infer<typeof BabysitConfigSchema> | null;
	defaultCwd: string | null;
}

export type RemoteEvent =
	| { type: "session"; session: RemoteSessionSummary }
	| { type: "sessionRemoved"; sessionId: string }
	| { type: "transcript"; sessionId: string; item: RemoteTranscriptItem }
	| { type: "permissions"; requests: RemotePermissionRequest[] }
	| { type: "schedules"; schedules: RemoteScheduleSummary[] }
	| ({ type: "queue"; sessionId: string } & RemoteSessionQueue)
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
