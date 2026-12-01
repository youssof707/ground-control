import * as fs from "node:fs/promises";
import path from "node:path";
import writeFileAtomic from "write-file-atomic";
import { z } from "zod";
import {
	ScheduleGroupSchema,
	ScheduleSchema,
	type Schedule,
	type ScheduleGroup,
	type SchedulePatch,
	type SchedulesFile,
} from "../../../shared/schemas/schedules";
import { enqueue } from "./write_queue";

let initialized = false;
let filePath: string | null = null;
let db: SchedulesFile = { items: {}, groups: {} };
const changeListeners = new Set<() => void>();

export function onChange(listener: () => void): () => void {
	changeListeners.add(listener);
	return () => changeListeners.delete(listener);
}

function notifyChange(): void {
	for (const listener of changeListeners) listener();
}

const RawFileSchema = z.object({
	items: z.record(z.string(), z.unknown()),
	groups: z.record(z.string(), z.unknown()).optional(),
});

function assertInitialized(): void {
	if (!initialized) {
		throw new Error(
			"Schedules store not initialized. Call initialize(dataDir) first.",
		);
	}
}

async function readJsonOrNull(p: string): Promise<unknown | null> {
	try {
		const text = await fs.readFile(p, "utf8");
		return JSON.parse(text);
	} catch (err: unknown) {
		if ((err as NodeJS.ErrnoException).code === "ENOENT") return null;
		throw err;
	}
}

async function persist(): Promise<void> {
	if (!filePath) throw new Error("filePath not set");
	await writeFileAtomic(filePath, JSON.stringify(db, null, 2));
}

function stripUndefined<T extends object>(obj: T): T {
	const out: Record<string, unknown> = {};
	for (const [k, v] of Object.entries(obj)) {
		if (v !== undefined) out[k] = v;
	}
	return out as T;
}

export async function initialize(dataDir: string): Promise<void> {
	await fs.mkdir(dataDir, { recursive: true });
	filePath = path.join(dataDir, "schedules.json");

	const raw = await readJsonOrNull(filePath);
	if (raw === null) {
		const empty: SchedulesFile = { items: {}, groups: {} };
		await writeFileAtomic(filePath, JSON.stringify(empty, null, 2));
		db = empty;
	} else {
		const parsed = RawFileSchema.parse(raw);
		const items: Record<string, Schedule> = {};
		let dropped = false;
		for (const [id, value] of Object.entries(parsed.items)) {
			const result = ScheduleSchema.safeParse(value);
			if (result.success) {
				items[id] = result.data;
			} else {
				dropped = true;
				console.warn(`[schedule] dropping unparseable schedule ${id}`);
			}
		}
		const groups: Record<string, ScheduleGroup> = {};
		for (const [id, value] of Object.entries(parsed.groups ?? {})) {
			const result = ScheduleGroupSchema.safeParse(value);
			if (result.success) {
				groups[id] = result.data;
			} else {
				dropped = true;
				console.warn(`[schedule] dropping unparseable group ${id}`);
			}
		}
		db = { items, groups };
		if (dropped) await persist();
	}

	initialized = true;
}

export function list(): Schedule[] {
	assertInitialized();
	return Object.values(db.items).map((s) => structuredClone(s));
}

export function get(id: string): Schedule | undefined {
	assertInitialized();
	const item = db.items[id];
	return item ? structuredClone(item) : undefined;
}

export async function create(entry: Schedule): Promise<Schedule> {
	assertInitialized();
	const validated = ScheduleSchema.parse(stripUndefined(entry));
	return enqueue(async () => {
		if (db.items[validated.id]) {
			throw new Error(`Schedule ${validated.id} already exists`);
		}
		db.items[validated.id] = validated;
		await persist();
		notifyChange();
		return structuredClone(validated);
	});
}

export async function update(
	id: string,
	patch: SchedulePatch,
): Promise<Schedule | null> {
	assertInitialized();
	return enqueue(async () => {
		const current = db.items[id];
		if (!current) return null;
		const merged = ScheduleSchema.parse(
			stripUndefined({ ...current, ...patch }),
		);
		db.items[id] = merged;
		await persist();
		notifyChange();
		return structuredClone(merged);
	});
}

export async function remove(id: string): Promise<Schedule | null> {
	assertInitialized();
	return enqueue(async () => {
		const current = db.items[id];
		if (!current) return null;
		delete db.items[id];
		pruneEmptyGroups();
		await persist();
		notifyChange();
		return structuredClone(current);
	});
}

function pruneEmptyGroups(): void {
	const used = new Set(
		Object.values(db.items)
			.map((s) => s.groupId)
			.filter((g): g is string => !!g),
	);
	for (const id of Object.keys(db.groups)) {
		if (!used.has(id)) delete db.groups[id];
	}
}

export function listGroups(): ScheduleGroup[] {
	assertInitialized();
	return Object.values(db.groups).map((g) => structuredClone(g));
}

export function getGroup(id: string): ScheduleGroup | undefined {
	assertInitialized();
	const group = db.groups[id];
	return group ? structuredClone(group) : undefined;
}

export async function createGroup(entry: ScheduleGroup): Promise<ScheduleGroup> {
	assertInitialized();
	const validated = ScheduleGroupSchema.parse(entry);
	return enqueue(async () => {
		if (db.groups[validated.id]) {
			throw new Error(`Schedule group ${validated.id} already exists`);
		}
		db.groups[validated.id] = validated;
		await persist();
		return structuredClone(validated);
	});
}

export async function updateGroup(
	id: string,
	patch: Partial<Pick<ScheduleGroup, "name" | "color" | "collapsed">>,
): Promise<ScheduleGroup | null> {
	assertInitialized();
	return enqueue(async () => {
		const current = db.groups[id];
		if (!current) return null;
		const merged = ScheduleGroupSchema.parse(
			stripUndefined({ ...current, ...patch }),
		);
		db.groups[id] = merged;
		await persist();
		return structuredClone(merged);
	});
}

export async function place(
	groupId: string | null,
	ids: string[],
): Promise<void> {
	assertInitialized();
	return enqueue(async () => {
		if (groupId !== null && !db.groups[groupId]) {
			throw new Error("That group no longer exists.");
		}
		ids.forEach((id, order) => {
			const current = db.items[id];
			if (!current) return;
			const next: Schedule = { ...current, order };
			if (groupId === null) delete next.groupId;
			else next.groupId = groupId;
			db.items[id] = next;
		});
		pruneEmptyGroups();
		await persist();
		notifyChange();
	});
}
