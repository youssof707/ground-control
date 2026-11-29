import { MINUTES_PER_DAY } from "@shared/schemas/schedules";
import {
	DAY_MS,
	HOUR_MS,
	MINUTE_MS,
	pad2,
} from "@shared/scheduleFormat";

export {
	formatScheduleKind,
	HOUR_MS,
	MINUTE_MS,
	WEEKDAYS_MONDAY_FIRST,
} from "@shared/scheduleFormat";

function plural(n: number, unit: string): string {
	return `${n} ${unit}${n === 1 ? "" : "s"}`;
}

export function toTimeValue(minuteOfDay: number): string {
	return `${pad2(Math.floor(minuteOfDay / 60))}:${pad2(minuteOfDay % 60)}`;
}

export function fromTimeValue(value: string): number | null {
	const m = /^(\d{2}):(\d{2})/.exec(value);
	if (!m) return null;
	const minute = Number(m[1]) * 60 + Number(m[2]);
	return minute < MINUTES_PER_DAY ? minute : null;
}

export function formatNextFire(
	nextFireAt: number | undefined,
	now: number,
): string {
	if (nextFireAt === undefined) return "Paused";
	const delta = nextFireAt - now;
	if (delta <= 0) return "due now";
	if (delta < HOUR_MS) {
		return `in ${Math.max(1, Math.round(delta / MINUTE_MS))} min`;
	}
	if (delta < DAY_MS) return `in ${plural(Math.round(delta / HOUR_MS), "hour")}`;
	return `in ${plural(Math.round(delta / DAY_MS), "day")}`;
}

export function toDatetimeLocalValue(ms: number): string {
	const d = new Date(ms);
	return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}T${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
}

export function fromDatetimeLocalValue(value: string): number | null {
	if (!value) return null;
	const ms = new Date(value).getTime();
	return Number.isNaN(ms) ? null : ms;
}
