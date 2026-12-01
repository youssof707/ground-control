import type { Schedule, ScheduleGroup } from "./schemas/schedules";

export interface ScheduleSection<T> {
	group: ScheduleGroup | null;
	schedules: T[];
}

type Sortable = Pick<Schedule, "order" | "nextFireAt" | "createdAt">;

export function compareScheduleOrder(a: Sortable, b: Sortable): number {
	const ao = a.order ?? Number.POSITIVE_INFINITY;
	const bo = b.order ?? Number.POSITIVE_INFINITY;
	if (ao !== bo) return ao - bo;
	const an = a.nextFireAt ?? Number.POSITIVE_INFINITY;
	const bn = b.nextFireAt ?? Number.POSITIVE_INFINITY;
	if (an !== bn) return an - bn;
	return b.createdAt - a.createdAt;
}

export function sortScheduleGroups(groups: ScheduleGroup[]): ScheduleGroup[] {
	return [...groups].sort(
		(a, b) => b.createdAt - a.createdAt || b.id.localeCompare(a.id),
	);
}

export function scheduleSections<T extends Sortable & Pick<Schedule, "groupId">>(
	schedules: T[],
	groups: Record<string, ScheduleGroup>,
): ScheduleSection<T>[] {
	const ungrouped: T[] = [];
	const members = new Map<string, T[]>();
	for (const s of schedules) {
		const group = s.groupId ? groups[s.groupId] : undefined;
		if (!group) {
			ungrouped.push(s);
			continue;
		}
		const list = members.get(group.id) ?? [];
		list.push(s);
		members.set(group.id, list);
	}
	const sections: ScheduleSection<T>[] = [
		{ group: null, schedules: ungrouped.sort(compareScheduleOrder) },
	];
	for (const group of sortScheduleGroups(Object.values(groups))) {
		const list = members.get(group.id);
		if (!list) continue;
		sections.push({ group, schedules: list.sort(compareScheduleOrder) });
	}
	return sections;
}
