import type { FastifyInstance } from "fastify";
import type { RemoteInfo } from "../../../shared/remote";
import type { EventHub } from "../events";
import type { RemoteDeps } from "../types";
import { listWorkspaces } from "../views";

export function registerInfoRoutes(
	app: FastifyInstance,
	deps: RemoteDeps,
	hub: EventHub,
	tailnetIp: string,
): void {
	app.get("/v1/info", async (): Promise<RemoteInfo> => ({
		name: deps.machineName(),
		version: deps.appVersion(),
		tailnetIp,
	}));

	app.get("/v1/workspaces", async () => ({ workspaces: listWorkspaces(deps) }));

	app.get("/v1/events", (request, reply) => {
		hub.attach(request, reply);
	});
}
