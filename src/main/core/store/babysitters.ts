import * as fs from "node:fs/promises";
import path from "node:path";
import writeFileAtomic from "write-file-atomic";
import { z } from "zod";
import { BabysitConfigSchema } from "../../../shared/schemas/app_settings";
import type { BabysitConfig } from "../../../shared/claude-sessions/babysit";
import { enqueue } from "./write_queue";

const RawFileSchema = z.object({
	items: z.record(z.string(), z.unknown()),
});

let filePath: string | null = null;
let items: Record<string, BabysitConfig> = {};

async function readJsonOrNull(p: string): Promise<unknown | null> {
	try {
		return JSON.parse(await fs.readFile(p, "utf8"));
	} catch (err: unknown) {
		if ((err as NodeJS.ErrnoException).code === "ENOENT") return null;
		throw err;
	}
}

async function persist(): Promise<void> {
	if (!filePath) return;
	await writeFileAtomic(filePath, JSON.stringify({ items }, null, 2));
}

export async function initialize(dataDir: string): Promise<void> {
	await fs.mkdir(dataDir, { recursive: true });
	filePath = path.join(dataDir, "babysitters.json");
	const raw = await readJsonOrNull(filePath);
	items = {};
	if (raw === null) return;
	const parsed = RawFileSchema.safeParse(raw);
	if (!parsed.success) {
		console.warn("[babysitter] dropping unparseable babysitters.json");
		return;
	}
	for (const [id, value] of Object.entries(parsed.data.items)) {
		const result = BabysitConfigSchema.safeParse(value);
		if (result.success) items[id] = result.data;
	}
}

export function list(): Record<string, BabysitConfig> {
	return { ...items };
}

export function save(sessionId: string, config: BabysitConfig): Promise<void> {
	return enqueue(async () => {
		items[sessionId] = config;
		await persist();
	});
}

export function remove(sessionId: string): Promise<void> {
	return enqueue(async () => {
		if (!items[sessionId]) return;
		delete items[sessionId];
		await persist();
	});
}
