import path from "node:path";
import {
	autoResumeMarkerText,
	interruptMarkerText,
	isConversationSkipped,
	isSubagentContent,
} from "../../shared/claude-sessions/transcript";
import type {
	ClaudeSession,
	PermissionRequest,
	SessionMessage,
} from "../../shared/schemas/claude_session";
import type { Schedule, ScheduleGroup } from "../../shared/schemas/schedules";
import { deriveDisplayedModel } from "../../shared/claude-sessions/sessionModel";
import {
	estimateUsageFromTranscript,
	usageTotal,
} from "../../shared/claude-sessions/sessionUsage";
import { formatScheduleKind } from "../../shared/scheduleFormat";
import { REMOTE_IMAGE_MEDIA_TYPES } from "../../shared/remote";
import type {
	RemotePermissionKind,
	RemotePermissionRequest,
	RemoteScheduleSummary,
	RemoteSessionGroup,
	RemoteSessionSummary,
	RemoteSessionWorktree,
	RemoteTranscriptImage,
	RemoteTranscriptItem,
} from "../../shared/remote";

export const TOOL_SUMMARY_MAX = 200;
const TOOL_ERROR_TEXT_MAX = 2000;
const SUMMARY_KEYS = [
	"file_path",
	"notebook_path",
	"command",
	"pattern",
	"url",
	"query",
	"path",
	"description",
] as const;

type Block = Record<string, unknown>;

function isRecord(value: unknown): value is Record<string, unknown> {
	return typeof value === "object" && value !== null && !Array.isArray(value);
}

function rawContentOf(content: unknown): unknown {
	if (!isRecord(content)) return undefined;
	const message = content.message;
	return isRecord(message) ? message.content : undefined;
}

function blocksOf(content: unknown): Block[] {
	const raw = rawContentOf(content);
	return Array.isArray(raw) ? raw.filter(isRecord) : [];
}

function asString(value: unknown): string {
	return typeof value === "string" ? value : "";
}

function clip(text: string, max: number): string {
	return text.length > max ? `${text.slice(0, max - 1)}…` : text;
}

export function toolSummaryOf(input: unknown): string | undefined {
	if (!isRecord(input)) return undefined;
	for (const key of SUMMARY_KEYS) {
		const value = input[key];
		if (typeof value !== "string") continue;
		const collapsed = value.replace(/\s+/g, " ").trim();
		if (collapsed) return clip(collapsed, TOOL_SUMMARY_MAX);
	}
	return undefined;
}

function toolResultText(block: Block): string {
	const content = block.content;
	if (typeof content === "string") return content;
	if (!Array.isArray(content)) return "";
	return content
		.map((c) => (isRecord(c) && typeof c.text === "string" ? c.text : ""))
		.filter(Boolean)
		.join("\n");
}

function transcriptImageOf(block: Block): RemoteTranscriptImage | null {
	const source = block.source;
	if (!isRecord(source) || source.type !== "base64") return null;
	const data = asString(source.data);
	const mediaType = REMOTE_IMAGE_MEDIA_TYPES.find((type) => type === source.media_type);
	return data && mediaType ? { mediaType, data } : null;
}

export interface ProjectionContext {
	toolNames: Map<string, string>;
	toolItems?: Map<string, RemoteTranscriptItem>;
	permissionSessions?: Map<string, string>;
}

export function newProjectionContext(): ProjectionContext {
	return { toolNames: new Map(), toolItems: new Map() };
}

function projectUser(message: SessionMessage, ctx: ProjectionContext): RemoteTranscriptItem[] {
	const content = message.content;
	const marker = interruptMarkerText(content) ?? autoResumeMarkerText(content);
	if (marker !== null) {
		return [{ id: message.id, ts: message.ts, kind: "marker", text: marker }];
	}
	const items: RemoteTranscriptItem[] = [];
	const blocks = blocksOf(content);
	blocks.forEach((block, index) => {
		if (block.type !== "tool_result" || block.is_error !== true) return;
		const toolUseId = asString(block.tool_use_id);
		const text = clip(toolResultText(block), TOOL_ERROR_TEXT_MAX);
		const existing = toolUseId ? ctx.toolItems?.get(toolUseId) : undefined;
		if (existing) {
			existing.isError = true;
			if (text) existing.text = text;
			return;
		}
		items.push({
			id: `${message.id}:${index}`,
			ts: message.ts,
			kind: "tool",
			text,
			toolName: (toolUseId && ctx.toolNames.get(toolUseId)) || "Tool",
			isError: true,
		});
	});
	if (isConversationSkipped("user", content)) return items;
	const raw = rawContentOf(content);
	const parts: string[] = [];
	const images: RemoteTranscriptImage[] = [];
	if (typeof raw === "string") {
		parts.push(raw);
	} else {
		for (const block of blocks) {
			if (block.type === "text") parts.push(asString(block.text));
			else if (block.type === "image") {
				parts.push("[Image]");
				const image = transcriptImageOf(block);
				if (image) images.push(image);
			}
		}
	}
	const text = parts.join("\n").trim();
	if (text) {
		items.unshift({
			id: message.id,
			ts: message.ts,
			kind: "user",
			text,
			...(images.length > 0 ? { images } : {}),
		});
	}
	return items;
}

function projectAssistant(
	message: SessionMessage,
	ctx: ProjectionContext,
): RemoteTranscriptItem[] {
	const raw = rawContentOf(message.content);
	if (typeof raw === "string") {
		const text = raw.trim();
		return text ? [{ id: message.id, ts: message.ts, kind: "assistant", text }] : [];
	}
	const items: RemoteTranscriptItem[] = [];
	blocksOf(message.content).forEach((block, index) => {
		const id = `${message.id}:${index}`;
		const type = asString(block.type);
		if (type === "text") {
			const text = asString(block.text).trim();
			if (text) items.push({ id, ts: message.ts, kind: "assistant", text });
			return;
		}
		if (type === "thinking") {
			const text = asString(block.thinking).trim();
			if (text) items.push({ id, ts: message.ts, kind: "thinking", text });
			return;
		}
		if (type === "tool_use" || type.endsWith("_tool_use")) {
			const toolName = asString(block.name) || "Tool";
			const toolSummary = toolSummaryOf(block.input);
			const item: RemoteTranscriptItem = {
				id,
				ts: message.ts,
				kind: "tool",
				text: toolSummary ?? "",
				toolName,
				...(toolSummary ? { toolSummary } : {}),
			};
			const toolUseId = asString(block.id);
			if (toolUseId) {
				ctx.toolNames.set(toolUseId, toolName);
				ctx.toolItems?.set(toolUseId, item);
			}
			items.push(item);
		}
	});
	return items;
}

export function projectMessage(
	message: SessionMessage,
	ctx: ProjectionContext = newProjectionContext(),
): RemoteTranscriptItem[] {
	try {
		if (!message || typeof message !== "object") return [];
		if (isSubagentContent(message.content)) return [];
		if (message.role === "user") return projectUser(message, ctx);
		if (message.role === "assistant") return projectAssistant(message, ctx);
		return [];
	} catch {
		return [];
	}
}

export function projectTranscript(messages: SessionMessage[]): RemoteTranscriptItem[] {
	const ctx = newProjectionContext();
	const items: RemoteTranscriptItem[] = [];
	for (const message of Array.isArray(messages) ? messages : []) {
		items.push(...projectMessage(message, ctx));
	}
	return items;
}

export function folderNameOf(cwd: string): string {
	return path.basename(cwd) || cwd;
}

export interface SessionPlacement {
	group: RemoteSessionGroup | null;
	worktree: RemoteSessionWorktree | null;
}

export function summarizeSession(
	session: ClaudeSession & { messages?: SessionMessage[] },
	pendingPermissions: number,
	placement: SessionPlacement = { group: null, worktree: null },
	backgroundTasks = 0,
	babysit: RemoteSessionSummary["babysit"] = null,
): RemoteSessionSummary {
	const messages = Array.isArray(session.messages) ? session.messages : [];
	const lastTs = messages.length > 0 ? messages[messages.length - 1].ts : undefined;
	const displayed = deriveDisplayedModel({
		messages,
		model: session.model,
		modelChangedAt: session.modelChangedAt,
	});
	const usage = session.usage ?? estimateUsageFromTranscript(messages);
	return {
		id: session.id,
		title: session.title || "Untitled session",
		status: session.status,
		mode: session.mode ?? "plan",
		cwd: session.cwd,
		folderName: folderNameOf(session.cwd),
		model: session.model ?? null,
		displayedModel: displayed.model ?? null,
		modelPending: displayed.pending,
		contextTokens: session.contextTokens ?? null,
		usage: usageTotal(usage) > 0 ? usage : null,
		createdAt: session.createdAt,
		updatedAt: Math.max(lastTs ?? 0, session.finishedAt ?? 0, session.createdAt),
		pendingPermissions,
		backgroundTasks,
		isScheduled: !!session.scheduleId,
		group: placement.group,
		worktree: placement.worktree,
		babysit,
	};
}

export function permissionKindOf(toolName: string): RemotePermissionKind {
	if (toolName === "ExitPlanMode") return "plan";
	if (toolName === "AskUserQuestion") return "question";
	return "tool";
}

export function projectPermission(request: PermissionRequest): RemotePermissionRequest {
	return {
		requestId: request.requestId,
		sessionId: request.sessionId,
		toolName: request.toolName,
		input: isRecord(request.input) ? request.input : {},
		kind: permissionKindOf(request.toolName),
	};
}

function promptPreview(prompt: string, max = 48): string {
	const line = prompt.split("\n").find((l) => l.trim()) ?? "";
	const trimmed = line.trim();
	return trimmed.length > max ? `${trimmed.slice(0, max - 1)}…` : trimmed;
}

export function scheduleName(schedule: Schedule): string {
	return (
		schedule.title.trim() || promptPreview(schedule.prompt) || "Untitled scheduled job"
	);
}

export function summarizeSchedule(
	schedule: Schedule,
	running: boolean,
	now = Date.now(),
	group: ScheduleGroup | null = null,
): RemoteScheduleSummary {
	return {
		id: schedule.id,
		name: scheduleName(schedule),
		enabled: schedule.enabled,
		timingLabel: formatScheduleKind(schedule.kind, now),
		nextRunAt: schedule.nextFireAt ?? null,
		lastStatus: schedule.status
			? {
				color: schedule.status.color,
				line: schedule.status.line,
				at: schedule.status.at,
			}
			: null,
		lastRunAt: schedule.lastFiredAt ?? null,
		running,
		title: schedule.title,
		prompt: schedule.prompt,
		cwd: schedule.cwd,
		folderName: folderNameOf(schedule.cwd),
		model: schedule.model ?? null,
		kind: schedule.kind,
		babysit: schedule.babysit ?? null,
		alwaysShowStatus: schedule.alwaysShowStatus ?? false,
		chimeOnYellow: schedule.chimeOnYellow ?? false,
		chimeOnRed: schedule.chimeOnRed ?? false,
		sessionId: schedule.lastSessionId ?? null,
		lastSkipReason: schedule.lastSkipReason ?? null,
		lastError: schedule.lastError ?? null,
		group: group
			? { id: group.id, name: group.name, color: group.color, createdAt: group.createdAt }
			: null,
	};
}
