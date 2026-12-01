import { scheduleSections } from "@shared/scheduleGroups";
import { useSchedulesStore } from "../stores/useSchedulesStore";

function sectionIds(groupId: string | null): string[] {
	const { byId, groups } = useSchedulesStore.getState();
	const section = scheduleSections(Object.values(byId), groups).find(
		(s) => (s.group?.id ?? null) === groupId,
	);
	return section ? section.schedules.map((s) => s.id) : [];
}

export async function placeSchedule(
	scheduleId: string,
	groupId: string | null,
	index?: number,
): Promise<void> {
	const ids = sectionIds(groupId);
	const from = ids.indexOf(scheduleId);
	let at = index ?? ids.length;
	if (from !== -1) {
		ids.splice(from, 1);
		if (from < at) at -= 1;
		if (from === at) return;
	}
	ids.splice(at, 0, scheduleId);
	const store = useSchedulesStore.getState();
	ids.forEach((id, order) => {
		const current = store.byId[id];
		if (!current) return;
		store.upsert({ ...current, groupId: groupId ?? undefined, order });
	});
	try {
		await window.claude.placeSchedules({ groupId, ids });
	} catch (err) {
		const [list, groups] = await Promise.all([
			window.claude.listSchedules(),
			window.claude.listScheduleGroups(),
		]);
		useSchedulesStore.getState().hydrate(list);
		useSchedulesStore.getState().hydrateGroups(groups);
		throw err;
	}
}
