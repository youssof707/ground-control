import { ulid } from "ulid";
import * as schedulesStore from "../core/store/schedules";
import { broadcast } from "../windows";
import {
	CreateScheduleInputSchema,
	PlaceSchedulesInputSchema,
	UpdateScheduleInputSchema,
	nextFireAfter,
	type CreateScheduleInput,
	type PlaceSchedulesInput,
	type Schedule,
	type ScheduleGroup,
	type ScheduleKind,
	type UpdateScheduleInput,
} from "../../shared/schemas/schedules";
import {
	CreateSessionGroupInputSchema,
	UpdateSessionGroupInputSchema,
	type CreateSessionGroupInput,
	type UpdateSessionGroupInput,
} from "../../shared/schemas/session_groups";
import type { ScheduleRunner } from "./ScheduleRunner";
import { requestAuthorization } from "./wakeScheduler";
import { directoryExists } from "./fsUtils";

export const pushSchedules = () =>
	broadcast("schedules:changed", schedulesStore.list());

const pushSchedulesAndGroups = () => {
	pushSchedules();
	broadcast("scheduleGroups:changed", schedulesStore.listGroups());
};

function groupName(raw: string): string {
	const name = raw.trim();
	if (!name) throw new Error("Group name is required");
	return name;
}

export async function createScheduleGroup(
	raw: CreateSessionGroupInput,
): Promise<ScheduleGroup> {
	const input = CreateSessionGroupInputSchema.parse(raw);
	const group = await schedulesStore.createGroup({
		id: ulid(),
		name: groupName(input.name),
		color: input.color,
		createdAt: Date.now(),
		collapsed: false,
	});
	pushSchedulesAndGroups();
	return group;
}

export async function updateScheduleGroup(
	raw: UpdateSessionGroupInput,
): Promise<void> {
	const input = UpdateSessionGroupInputSchema.parse(raw);
	await schedulesStore.updateGroup(input.groupId, {
		name: groupName(input.name),
		color: input.color,
	});
	pushSchedulesAndGroups();
}

export async function setScheduleGroupCollapsed(
	groupId: string,
	collapsed: boolean,
): Promise<void> {
	await schedulesStore.updateGroup(groupId, { collapsed: collapsed === true });
	pushSchedulesAndGroups();
}

export async function placeSchedules(raw: PlaceSchedulesInput): Promise<void> {
	const input = PlaceSchedulesInputSchema.parse(raw);
	await schedulesStore.place(input.groupId, input.ids);
	pushSchedulesAndGroups();
}

function assertFuture(kind: ScheduleKind, now: number): void {
	if (kind.type === "once" && kind.at <= now) {
		throw new Error("Pick a time in the future");
	}
}

function kindKey(kind: ScheduleKind): string {
	switch (kind.type) {
		case "once":
			return `once:${kind.at}`;
		case "repeat":
			return `repeat:${kind.everyMs}`;
		case "daily":
			return `daily:${kind.minuteOfDay}`;
		case "weekly":
			return `weekly:${[...kind.days].sort((a, b) => a - b).join(",")}:${kind.minuteOfDay}`;
	}
}

async function validPrompt(prompt: string, cwd: string): Promise<string> {
	const trimmed = prompt.trim();
	if (!trimmed) throw new Error("Prompt is required");
	if (!(await directoryExists(cwd))) {
		throw new Error("Folder does not exist");
	}
	return trimmed;
}

export async function createSchedule(
	runner: ScheduleRunner,
	raw: CreateScheduleInput,
): Promise<Schedule> {
	const input = CreateScheduleInputSchema.parse(raw);
	const prompt = await validPrompt(input.prompt, input.cwd);
	const now = Date.now();
	assertFuture(input.kind, now);
	const schedule = await schedulesStore.create({
		id: ulid(),
		title: (input.title ?? "").trim(),
		prompt,
		cwd: input.cwd,
		model: input.model,
		kind: input.kind,
		babysit: input.babysit,
		alwaysShowStatus: input.alwaysShowStatus ?? false,
		chimeOnYellow: input.chimeOnYellow ?? false,
		chimeOnRed: input.chimeOnRed ?? false,
		enabled: true,
		createdAt: now,
		nextFireAt: nextFireAfter(input.kind, now),
	});
	void requestAuthorization();
	runner.upsert(schedule);
	pushSchedules();
	return schedule;
}

export async function removeSchedule(
	runner: ScheduleRunner,
	id: string,
): Promise<void> {
	runner.remove(id);
	await schedulesStore.remove(id);
	pushSchedulesAndGroups();
}

export async function updateSchedule(
	runner: ScheduleRunner,
	raw: UpdateScheduleInput,
): Promise<Schedule> {
	const input = UpdateScheduleInputSchema.parse(raw);
	const current = schedulesStore.get(input.id);
	if (!current) throw new Error("Scheduled job not found");
	const prompt = await validPrompt(input.prompt, input.cwd);
	const now = Date.now();
	const timingChanged = kindKey(current.kind) !== kindKey(input.kind);
	const enabled =
		current.enabled ||
		(timingChanged && input.kind.type === "once" && input.kind.at > now);
	if (enabled && timingChanged) assertFuture(input.kind, now);
	const nextFireAt = !enabled
		? undefined
		: timingChanged
			? nextFireAfter(input.kind, now)
			: current.nextFireAt;
	const updated = await schedulesStore.update(input.id, {
		title: (input.title ?? "").trim(),
		prompt,
		cwd: input.cwd,
		model: input.model,
		kind: input.kind,
		babysit: input.babysit ?? current.babysit,
		alwaysShowStatus: input.alwaysShowStatus ?? current.alwaysShowStatus,
		chimeOnYellow: input.chimeOnYellow ?? current.chimeOnYellow,
		chimeOnRed: input.chimeOnRed ?? current.chimeOnRed,
		enabled,
		nextFireAt,
		lastError: undefined,
	});
	if (!updated) throw new Error("Scheduled job not found");
	runner.upsert(updated);
	pushSchedules();
	return updated;
}

export async function setScheduleEnabled(
	runner: ScheduleRunner,
	id: string,
	enabled: boolean,
): Promise<Schedule> {
	const current = schedulesStore.get(id);
	if (!current) throw new Error("Scheduled job not found");
	const now = Date.now();
	let patch: Parameters<typeof schedulesStore.update>[1];
	if (enabled) {
		if (current.kind.type === "once" && current.kind.at <= now) {
			throw new Error("This time has passed. Edit the scheduled job first.");
		}
		patch = {
			enabled: true,
			nextFireAt: nextFireAfter(current.kind, now),
			lastError: undefined,
		};
	} else {
		patch = { enabled: false, nextFireAt: undefined };
	}
	const updated = await schedulesStore.update(id, patch);
	if (!updated) throw new Error("Scheduled job not found");
	runner.upsert(updated);
	pushSchedules();
	return updated;
}
