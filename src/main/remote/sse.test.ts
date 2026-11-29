import http from "node:http";
import type { AddressInfo } from "node:net";
import { describe, expect, it, vi } from "vitest";

vi.mock("./tailnet", () => ({ isTailnetAddress: () => true }));

import { createEventHub } from "./events";
import { buildRemoteServer } from "./server";
import { makeWorld } from "./testDeps";

describe("SSE over a real socket", () => {
	it("streams events and is torn down by closeAll + close", async () => {
		const world = makeWorld();
		const hub = createEventHub(world.deps);
		const app = buildRemoteServer({ deps: world.deps, hub, token: "tok", tailnetIp: "127.0.0.1" });
		await app.listen({ host: "127.0.0.1", port: 0 });
		const { port } = app.server.address() as AddressInfo;

		const received: string[] = [];
		const ended = new Promise<void>((resolve) => {
			const req = http.get(
				{ host: "127.0.0.1", port, path: "/v1/events", headers: { authorization: "Bearer tok" } },
				(res) => {
					expect(res.statusCode).toBe(200);
					expect(res.headers["content-type"]).toBe("text/event-stream");
					res.setEncoding("utf8");
					res.on("data", (chunk: string) => {
						received.push(chunk);
						if (chunk.includes(": connected")) hub.tap("state:changed", undefined);
					});
					res.on("close", () => resolve());
					res.on("error", () => resolve());
				},
			);
			req.on("error", () => resolve());
		});

		await vi.waitFor(() => expect(received.join("")).toContain('"type":"resync"'));
		expect(hub.clientCount()).toBe(1);
		hub.closeAll();
		await app.close();
		await ended;
		expect(hub.clientCount()).toBe(0);
	});
});
