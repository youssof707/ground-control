import * as fs from "node:fs/promises";
import * as os from "node:os";
import path from "node:path";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import * as store from "./schedules";

const job = (id: string) => ({
	id,
	title: id,
	prompt: "p",
	cwd: "/tmp",
	kind: { type: "repeat" as const, everyMs: 60_000 },
	enabled: true,
	createdAt: 0,
});

let dir: string;

beforeEach(async () => {
	dir = await fs.mkdtemp(path.join(os.tmpdir(), "gc-schedules-"));
	await store.initialize(dir);
	await store.create(job("a"));
	await store.create(job("b"));
	await store.createGroup({
		id: "g",
		name: "G",
		color: "blue",
		createdAt: 1,
		collapsed: false,
	});
});

afterEach(async () => {
	await fs.rm(dir, { recursive: true, force: true });
});

describe("schedule groups", () => {
	it("places jobs into a group in order and persists it", async () => {
		await store.place("g", ["b", "a"]);
		expect(store.get("b")).toMatchObject({ groupId: "g", order: 0 });
		expect(store.get("a")).toMatchObject({ groupId: "g", order: 1 });
		await store.initialize(dir);
		expect(store.get("a")?.groupId).toBe("g");
		expect(store.listGroups().map((g) => g.id)).toEqual(["g"]);
	});

	it("deletes a group once its last job leaves", async () => {
		await store.place("g", ["a"]);
		await store.place(null, ["b", "a"]);
		expect(store.get("a")?.groupId).toBeUndefined();
		expect(store.getGroup("g")).toBeUndefined();
	});

	it("deletes a group when its last job is removed", async () => {
		await store.place("g", ["a"]);
		await store.remove("a");
		expect(store.getGroup("g")).toBeUndefined();
	});

	it("rejects placing into a missing group", async () => {
		await expect(store.place("nope", ["a"])).rejects.toThrow(
			"That group no longer exists.",
		);
	});
});
