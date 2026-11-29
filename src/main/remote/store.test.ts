import { mkdtemp, readFile, rm, stat, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { openRemoteAccessStore } from "./store";

let dir: string;

beforeEach(async () => {
	dir = await mkdtemp(path.join(os.tmpdir(), "gc-remote-"));
});

afterEach(async () => {
	await rm(dir, { recursive: true, force: true });
});

describe("remote access store", () => {
	it("defaults to disabled without writing a file", async () => {
		const store = await openRemoteAccessStore(dir);
		expect(store.get()).toEqual({ enabled: false, token: "" });
		await expect(stat(path.join(dir, "remote_access.json"))).rejects.toThrow();
	});

	it("generates the token lazily, persists it with mode 0600, and regenerates it", async () => {
		const store = await openRemoteAccessStore(dir);
		const token = await store.token();
		expect(token).toMatch(/^[A-Za-z0-9_-]{43}$/);
		expect(await store.token()).toBe(token);
		await store.setEnabled(true);
		const file = path.join(dir, "remote_access.json");
		expect(JSON.parse(await readFile(file, "utf8"))).toEqual({ enabled: true, token });
		expect((await stat(file)).mode & 0o777).toBe(0o600);
		const next = await store.regenerateToken();
		expect(next).not.toBe(token);
		const reopened = await openRemoteAccessStore(dir);
		expect(reopened.get()).toEqual({ enabled: true, token: next });
	});

	it("falls back to defaults on a corrupt file", async () => {
		await writeFile(path.join(dir, "remote_access.json"), "{oops");
		const store = await openRemoteAccessStore(dir);
		expect(store.get()).toEqual({ enabled: false, token: "" });
	});
});
