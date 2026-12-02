import type {
	ClaudeSession,
	SessionMessage,
} from "../../shared/schemas/claude_session";
import type {
	RemoteDeletedSession,
	RemotePermissionRequest,
	RemoteScheduleSummary,
	RemoteSessionSummary,
	RemoteWorkspace,
} from "../../shared/remote";
import {
	folderNameOf,
	projectPermission,
	summarizeSchedule,
	summarizeSession,
	type SessionPlacement,
} from "./projection";
import type { RemoteDeps } from "./types";
import { scheduleSections } from "../../shared/scheduleGroups";

const ACTIVE_STATUSES = new Set(["running", "awaiting_permission"]);

function pendingCounts(deps: RemoteDeps): Map<string, number> {
	const counts = new Map<string, number>();
	for (const request of deps.broker.listPending()) {
		counts.set(request.sessionId, (counts.get(request.sessionId) ?? 0) + 1);
	}
	return counts;
}

function isSidequestSession(deps: RemoteDeps, sessionId: string): boolean {
	if (deps.manager.isSidequest(sessionId)) return true;
	return !!deps.getStoredSession(sessionId)?.sidequestParentId;
}

function isSidequestRow(deps: RemoteDeps, session: ClaudeSession): boolean {
	return !!session.sidequestParentId || deps.manager.isSidequest(session.id);
}

function placementOf(deps: RemoteDeps, session: ClaudeSession): SessionPlacement {
	const group = session.groupId ? deps.getGroup(session.groupId) : undefined;
	const worktree = session.worktreeId ? deps.getWorktree(session.worktreeId) : undefined;
	return {
		group: group
			? { id: group.id, name: group.name, color: group.color, createdAt: group.createdAt }
			: null,
		worktree: worktree
			? {
				id: worktree.id,
				name: worktree.displayName,
				baseDir: worktree.baseDir,
				color: worktree.color,
			}
			: null,
	};
}

export function sessionSummary(
	deps: RemoteDeps,
	id: string,
	overlay: Partial<ClaudeSession> = {},
	counts: Map<string, number> = pendingCounts(deps),
	backgroundTasks?: number,
): RemoteSessionSummary | null {
	const stored = deps.getStoredSession(id);
	const live = deps.manager.getSession(id);
	if (!stored && !live) return null;
	const base = (live ?? stored) as ClaudeSession;
	const merged: ClaudeSession & { messages: SessionMessage[] } = {
		...(stored ?? base),
		...(live ?? {}),
		...overlay,
		messages: stored?.messages ?? [],
	};
	if (isSidequestRow(deps, merged)) return null;
	const placed = stored
		? { ...merged, groupId: stored.groupId, worktreeId: stored.worktreeId ?? merged.worktreeId }
		: merged;
	return summarizeSession(
		merged,
		counts.get(id) ?? 0,
		placementOf(deps, placed),
		backgroundTasks ?? deps.manager.listBackgroundTasks(id).length,
		deps.babysitOf(id),
	);
}

export function listSessionSummaries(deps: RemoteDeps): RemoteSessionSummary[] {
	const counts = pendingCounts(deps);
	const out: RemoteSessionSummary[] = [];
	for (const stored of deps.listSessions()) {
		const summary = sessionSummary(deps, stored.id, {}, counts);
		if (summary) out.push(summary);
	}
	return out.sort((a, b) => b.createdAt - a.createdAt || b.id.localeCompare(a.id));
}

export function listPermissions(deps: RemoteDeps): RemotePermissionRequest[] {
	return deps.broker
		.listPending()
		.filter((p) => !isSidequestSession(deps, p.sessionId))
		.map(projectPermission);
}

function isScheduleRunning(deps: RemoteDeps, lastSessionId: string | undefined): boolean {
	if (!lastSessionId) return false;
	const status =
		deps.manager.getSession(lastSessionId)?.status ??
		deps.getStoredSession(lastSessionId)?.status;
	return status !== undefined && ACTIVE_STATUSES.has(status);
}

export function listScheduleSummaries(deps: RemoteDeps): RemoteScheduleSummary[] {
	const now = Date.now();
	const groups = Object.fromEntries(deps.listScheduleGroups().map((g) => [g.id, g]));
	return scheduleSections(deps.listSchedules(), groups).flatMap((section) =>
		section.schedules.map((s) =>
			summarizeSchedule(s, isScheduleRunning(deps, s.lastSessionId), now, section.group),
		),
	);
}

export function listWorkspaces(deps: RemoteDeps): RemoteWorkspace[] {
	const seen = new Set<string>();
	const out: RemoteWorkspace[] = [];
	const add = (cwd: string | undefined) => {
		if (!cwd || seen.has(cwd)) return;
		seen.add(cwd);
		out.push({ cwd, folderName: folderNameOf(cwd) });
	};
	add(deps.lastUsedWorkspace());
	const sessions = deps
		.listSessions()
		.filter((s) => !s.sidequestParentId)
		.map((s) => ({
			cwd: s.cwd,
			at: Math.max(
				s.messages.length > 0 ? s.messages[s.messages.length - 1].ts : 0,
				s.finishedAt ?? 0,
				s.createdAt,
			),
		}))
		.sort((a, b) => b.at - a.at);
	for (const s of sessions) add(s.cwd);
	return out;
}

export function listDeletedSessions(deps: RemoteDeps): RemoteDeletedSession[] {
	return deps.listDeletedSessions().map((entry) => ({
		id: entry.id,
		sessionId: entry.sessionId,
		title: entry.title,
		folderName: folderNameOf(entry.cwd),
		deletedAt: entry.deletedAt,
		worktreeDeleted: entry.worktreeDeleted,
	}));
}
