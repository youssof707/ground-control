import { describe, expect, it } from "vitest";
import { scheduleSections } from "./scheduleGroups";
import type { ScheduleGroup } from "./schemas/schedules";

const group = (id: string, createdAt: number): ScheduleGroup => ({
	id,
	name: id,
	color: "blue",
	createdAt,
	collapsed: false,
});

const job = (
	id: string,
	extra: { groupId?: string; order?: number; nextFireAt?: number } = {},
) => ({ id, createdAt: 0, ...extra });

describe("scheduleSections", () => {
	it("puts ungrouped jobs first, then groups newest first, skipping empty groups", () => {
		const sections = scheduleSections(
			[job("a", { groupId: "old" }), job("b"), job("c", { groupId: "new" })],
			{ old: group("old", 1), new: group("new", 2), empty: group("empty", 3) },
		);
		expect(sections.map((s) => s.group?.id ?? null)).toEqual([null, "new", "old"]);
		expect(sections.map((s) => s.schedules.map((x) => x.id))).toEqual([
			["b"],
			["c"],
			["a"],
		]);
	});

	it("orders by explicit order, then next run", () => {
		const [section] = scheduleSections(
			[
				job("late", { nextFireAt: 30 }),
				job("soon", { nextFireAt: 10 }),
				job("second", { order: 1 }),
				job("first", { order: 0, nextFireAt: 99 }),
			],
			{},
		);
		expect(section.schedules.map((s) => s.id)).toEqual([
			"first",
			"second",
			"soon",
			"late",
		]);
	});

	it("treats jobs pointing at a missing group as ungrouped", () => {
		const sections = scheduleSections([job("a", { groupId: "gone" })], {});
		expect(sections).toHaveLength(1);
		expect(sections[0].schedules.map((s) => s.id)).toEqual(["a"]);
	});
});
