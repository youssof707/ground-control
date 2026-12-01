import { vi } from "vitest";
import type {
	ClaudeSession,
	ClaudeSessionFull,
	PermissionRequest,
	SessionMessage,
} from "../../shared/schemas/claude_session";
import type { Schedule } from "../../shared/schemas/schedules";
import type { SessionGroup } from "../../shared/schemas/session_groups";
import type { Worktree } from "../../shared/schemas/worktrees";
import type { BroadcastTap, RemoteDeps } from "./types";

export function makeSession(overrides: Partial<ClaudeSessionFull> = {}): ClaudeSessionFull {
	return {
		id: "s1",
		title: "Fix the bug",
		titleLocked: false,
		prompt: "",
		cwd: "/Users/me/proj",
		status: "done",
		createdAt: 1_000,
		mode: "plan",
		messages: [],
		...overrides,
	};
}

export function makeSchedule(overrides: Partial<Schedule> = {}): Schedule {
	return {
		id: "sch1",
		title: "Nightly",
		prompt: "Run the nightly checks",
		cwd: "/Users/me/proj",
		kind: { type: "repeat", everyMs: 3_600_000 },
		enabled: true,
		createdAt: 1_000,
		nextFireAt: 5_000,
		...overrides,
	};
}

export function userMessage(id: string, text: string, ts = 2_000): SessionMessage {
	return {
		id,
		role: "user",
		ts,
		content: { type: "user", message: { role: "user", content: [{ type: "text", text }] } },
	};
}

export interface FakeWorld {
	deps: RemoteDeps;
	sessions: Map<string, ClaudeSessionFull>;
	live: Map<string, ClaudeSession>;
	pending: PermissionRequest[];
	schedules: Schedule[];
	groups: Map<string, SessionGroup>;
	worktrees: Map<string, Worktree>;
	taps: Set<BroadcastTap>;
	emit(channel: string, payload: unknown): void;
	manager: {
		getSession: ReturnType<typeof vi.fn>;
		run: ReturnType<typeof vi.fn>;
		resume: ReturnType<typeof vi.fn>;
		pushUserMessage: ReturnType<typeof vi.fn>;
		interrupt: ReturnType<typeof vi.fn>;
		isSidequest: ReturnType<typeof vi.fn>;
	};
	broker: { listPending: ReturnType<typeof vi.fn>; respond: ReturnType<typeof vi.fn> };
	runSchedule: ReturnType<typeof vi.fn>;
	setScheduleEnabled: ReturnType<typeof vi.fn>;
	createSchedule: ReturnType<typeof vi.fn>;
	updateSchedule: ReturnType<typeof vi.fn>;
	removeSchedule: ReturnType<typeof vi.fn>;
	stopScheduledRun: ReturnType<typeof vi.fn>;
	clearScheduleStatus: ReturnType<typeof vi.fn>;
	setScheduleAlwaysShow: ReturnType<typeof vi.fn>;
	directoryExists: ReturnType<typeof vi.fn>;
	holdQueuedMessages: ReturnType<typeof vi.fn>;
	renameSession: ReturnType<typeof vi.fn>;
	deleteSession: ReturnType<typeof vi.fn>;
}

export function makeWorld(): FakeWorld {
	const sessions = new Map<string, ClaudeSessionFull>();
	const live = new Map<string, ClaudeSession>();
	const pending: PermissionRequest[] = [];
	const schedules: Schedule[] = [];
	const groups = new Map<string, SessionGroup>();
	const worktrees = new Map<string, Worktree>();
	const taps = new Set<BroadcastTap>();
	const emit = (channel: string, payload: unknown) => {
		for (const tap of [...taps]) tap(channel, payload);
	};
	const manager = {
		getSession: vi.fn((id: string) => live.get(id)),
		run: vi.fn(async () => new Promise<ClaudeSession>(() => undefined)),
		resume: vi.fn(async () => undefined),
		pushUserMessage: vi.fn(),
		interrupt: vi.fn(async () => undefined),
		isSidequest: vi.fn(() => false),
	};
	const broker = {
		listPending: vi.fn(() => [...pending]),
		respond: vi.fn((decision: { requestId: string }) => {
			const index = pending.findIndex((p) => p.requestId === decision.requestId);
			if (index < 0) return false;
			pending.splice(index, 1);
			return true;
		}),
	};
	const runSchedule = vi.fn(async () => undefined);
	const setScheduleEnabled = vi.fn(async () => undefined);
	const createSchedule = vi.fn(async (input: Partial<Schedule>) => {
		const schedule = makeSchedule({ ...input, id: "sch-new" });
		schedules.push(schedule);
		return schedule;
	});
	const updateSchedule = vi.fn(async (id: string, input: Partial<Schedule>) => {
		const index = schedules.findIndex((s) => s.id === id);
		schedules[index] = { ...schedules[index], ...input };
		return schedules[index];
	});
	const removeSchedule = vi.fn(async () => undefined);
	const stopScheduledRun = vi.fn(async () => undefined);
	const clearScheduleStatus = vi.fn(async () => undefined);
	const setScheduleAlwaysShow = vi.fn(async () => undefined);
	const directoryExists = vi.fn(async () => true);
	const holdQueuedMessages = vi.fn();
	const renameSession = vi.fn(async () => undefined);
	const deleteSession = vi.fn(async () => undefined);
	const deps: RemoteDeps = {
		manager: manager as unknown as RemoteDeps["manager"],
		broker: broker as unknown as RemoteDeps["broker"],
		listSessions: () => [...sessions.values()],
		getStoredSession: (id) => sessions.get(id) ?? null,
		getGroup: (id) => groups.get(id),
		getWorktree: (id) => worktrees.get(id),
		renameSession,
		deleteSession,
		lastUsedWorkspace: () => "/Users/me/proj",
		defaultModel: () => undefined,
		directoryExists,
		listSchedules: () => [...schedules],
		listScheduleGroups: () => [],
		getSchedule: (id) => schedules.find((s) => s.id === id),
		runSchedule,
		setScheduleEnabled,
		createSchedule: createSchedule as unknown as RemoteDeps["createSchedule"],
		updateSchedule: updateSchedule as unknown as RemoteDeps["updateSchedule"],
		removeSchedule,
		stopScheduledRun,
		clearScheduleStatus,
		setScheduleAlwaysShow,
		scheduleDefaults: () => ({
			defaultModel: null,
			defaultBabysit: null,
			defaultCwd: "/Users/me/proj",
		}),
		listModels: async () => [{ value: "opus", displayName: "Opus", description: "" }],
		addBroadcastTap: (tap) => {
			taps.add(tap);
			return () => {
				taps.delete(tap);
			};
		},
		holdQueuedMessages,
		appVersion: () => "1.2.3",
		machineName: () => "Test Mac",
	};
	return {
		deps,
		sessions,
		live,
		pending,
		schedules,
		groups,
		worktrees,
		taps,
		emit,
		manager,
		broker,
		runSchedule,
		setScheduleEnabled,
		createSchedule,
		updateSchedule,
		removeSchedule,
		stopScheduledRun,
		clearScheduleStatus,
		setScheduleAlwaysShow,
		directoryExists,
		holdQueuedMessages,
		renameSession,
		deleteSession,
	};
}
