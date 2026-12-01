import { ipcMain } from "electron";
import * as schedulesStore from "../core/store/schedules";
import type {
	CreateScheduleInput,
	PlaceSchedulesInput,
	UpdateScheduleInput,
} from "../../shared/schemas/schedules";
import type {
	CreateSessionGroupInput,
	UpdateSessionGroupInput,
} from "../../shared/schemas/session_groups";
import type { ScheduleRunner } from "../sessions/ScheduleRunner";
import { clearStatus } from "../sessions/scheduleStatus";
import {
	createSchedule,
	createScheduleGroup,
	placeSchedules,
	pushSchedules as push,
	removeSchedule,
	setScheduleEnabled,
	setScheduleGroupCollapsed,
	updateSchedule,
	updateScheduleGroup,
} from "../sessions/scheduleMutations";

export function registerSchedulesHandlers(runner: ScheduleRunner): void {
	ipcMain.handle("schedules:list", () => schedulesStore.list());

	ipcMain.handle("schedules:create", (_e, raw: CreateScheduleInput) =>
		createSchedule(runner, raw),
	);

	ipcMain.handle("schedules:update", (_e, raw: UpdateScheduleInput) =>
		updateSchedule(runner, raw),
	);

	ipcMain.handle(
		"schedules:setEnabled",
		(_e, { id, enabled }: { id: string; enabled: boolean }) =>
			setScheduleEnabled(runner, id, enabled),
	);

	ipcMain.handle(
		"schedules:setAlwaysShowStatus",
		async (
			_e,
			{ id, alwaysShowStatus }: { id: string; alwaysShowStatus: boolean },
		) => {
			const updated = await schedulesStore.update(id, {
				alwaysShowStatus: alwaysShowStatus === true,
			});
			if (!updated) throw new Error("Scheduled job not found");
			runner.upsert(updated);
			push();
			return updated;
		},
	);

	ipcMain.handle("schedules:runNow", async (_e, id: string) => {
		const session = await runner.runNow(id);
		return session.id;
	});

	ipcMain.handle("schedules:clearStatus", (_e, id: string) =>
		clearStatus(id),
	);

	ipcMain.handle("schedules:remove", (_e, id: string) =>
		removeSchedule(runner, id),
	);

	ipcMain.handle("schedules:place", (_e, input: PlaceSchedulesInput) =>
		placeSchedules(input),
	);

	ipcMain.handle("scheduleGroups:list", () => schedulesStore.listGroups());

	ipcMain.handle(
		"scheduleGroups:create",
		(_e, input: CreateSessionGroupInput) => createScheduleGroup(input),
	);

	ipcMain.handle(
		"scheduleGroups:update",
		(_e, input: UpdateSessionGroupInput) => updateScheduleGroup(input),
	);

	ipcMain.handle(
		"scheduleGroups:setCollapsed",
		(_e, { groupId, collapsed }: { groupId: string; collapsed: boolean }) =>
			setScheduleGroupCollapsed(groupId, collapsed),
	);
}
