import type { FastifyInstance } from "fastify";
import { RemoteSetScheduleEnabledBodySchema } from "../../../shared/remote";
import { HttpError, parseBody } from "../httpError";
import type { RemoteDeps } from "../types";
import { listScheduleSummaries } from "../views";

type IdParams = { Params: { id: string } };

function conflict(err: unknown): HttpError {
	return new HttpError(409, err instanceof Error ? err.message : "Request failed");
}

export function registerScheduleRoutes(app: FastifyInstance, deps: RemoteDeps): void {
	app.get("/v1/schedules", async () => ({ schedules: listScheduleSummaries(deps) }));

	app.post<IdParams>("/v1/schedules/:id/run", async (request, reply) => {
		const id = request.params.id;
		if (!deps.getSchedule(id)) throw new HttpError(404, "Scheduled job not found");
		try {
			await deps.runSchedule(id);
		} catch (err) {
			throw conflict(err);
		}
		return reply.code(204).send();
	});

	app.post<IdParams>("/v1/schedules/:id/enabled", async (request, reply) => {
		const body = parseBody(RemoteSetScheduleEnabledBodySchema, request.body);
		const id = request.params.id;
		if (!deps.getSchedule(id)) throw new HttpError(404, "Scheduled job not found");
		try {
			await deps.setScheduleEnabled(id, body.enabled);
		} catch (err) {
			throw conflict(err);
		}
		return reply.code(204).send();
	});
}
