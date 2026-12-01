import { create } from "zustand";
import type { Schedule, ScheduleGroup } from "@shared/schemas/schedules";

interface State {
	byId: Record<string, Schedule>;
	groups: Record<string, ScheduleGroup>;
	hydrate: (list: Schedule[]) => void;
	hydrateGroups: (list: ScheduleGroup[]) => void;
	upsert: (s: Schedule) => void;
	upsertGroup: (g: ScheduleGroup) => void;
	remove: (id: string) => void;
}

export const useSchedulesStore = create<State>((set) => ({
	byId: {},
	groups: {},
	hydrate: (list) => {
		const map: Record<string, Schedule> = {};
		for (const s of list) map[s.id] = s;
		set({ byId: map });
	},
	hydrateGroups: (list) => {
		const map: Record<string, ScheduleGroup> = {};
		for (const g of list) map[g.id] = g;
		set({ groups: map });
	},
	upsert: (s) => set((state) => ({ byId: { ...state.byId, [s.id]: s } })),
	upsertGroup: (g) =>
		set((state) => ({ groups: { ...state.groups, [g.id]: g } })),
	remove: (id) =>
		set((state) => {
			if (!(id in state.byId)) return state;
			const next = { ...state.byId };
			delete next[id];
			return { byId: next };
		}),
}));
