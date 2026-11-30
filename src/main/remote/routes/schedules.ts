import type { FastifyInstance } from "fastify";
import {
	RemoteScheduleInputSchema,
	RemoteSetScheduleAlwaysShowBodySchema,
	RemoteSetScheduleEnabledBodySchema,
} from "../../../shared/remote";
import { HttpError, parseBody } from "../httpError";
import { summarizeSchedule } from "../projection";
import type { RemoteDeps } from "../types";
import { listScheduleSummaries } from "../views";

type IdParams = { Params: { id: string } };

function conflict(err: unknown): HttpError {
	return new HttpError(409, err instanceof Error ? err.message : "Request failed");
}

function requireSchedule(deps: RemoteDeps, id: string) {
	const schedule = deps.getSchedule(id);
	if (!schedule) throw new HttpError(404, "Scheduled job not found");
	return schedule;
}

async function attempt<T>(work: () => Promise<T>): Promise<T> {
	try {
		return await work();
	} catch (err) {
		throw conflict(err);
	}
}

function summaryOf(deps: RemoteDeps, id: string) {
	return listScheduleSummaries(deps).find((s) => s.id === id) ?? null;
}

export function registerScheduleRoutes(app: FastifyInstance, deps: RemoteDeps): void {
	app.get("/v1/schedules", async () => ({ schedules: listScheduleSummaries(deps) }));

	app.get("/v1/schedules/defaults", async () => deps.scheduleDefaults());

	app.get("/v1/models", async () => ({
		models: await attempt(() => deps.listModels()),
	}));

	app.post("/v1/schedules", async (request) => {
		const body = parseBody(RemoteScheduleInputSchema, request.body);
		const created = await attempt(() => deps.createSchedule(body));
		return {
			schedule: summaryOf(deps, created.id) ?? summarizeSchedule(created, false),
		};
	});

	app.put<IdParams>("/v1/schedules/:id", async (request) => {
		const body = parseBody(RemoteScheduleInputSchema, request.body);
		const id = request.params.id;
		requireSchedule(deps, id);
		const updated = await attempt(() => deps.updateSchedule(id, body));
		return {
			schedule: summaryOf(deps, updated.id) ?? summarizeSchedule(updated, false),
		};
	});

	app.delete<IdParams>("/v1/schedules/:id", async (request, reply) => {
		const id = request.params.id;
		requireSchedule(deps, id);
		await attempt(() => deps.removeSchedule(id));
		return reply.code(204).send();
	});

	app.post<IdParams>("/v1/schedules/:id/run", async (request, reply) => {
		const id = request.params.id;
		requireSchedule(deps, id);
		await attempt(() => deps.runSchedule(id));
		return reply.code(204).send();
	});

	app.post<IdParams>("/v1/schedules/:id/stop", async (request, reply) => {
		const schedule = requireSchedule(deps, request.params.id);
		const sessionId = schedule.lastSessionId;
		if (!sessionId) throw new HttpError(409, "This scheduled job is not running");
		await attempt(() => deps.stopScheduledRun(sessionId));
		return reply.code(204).send();
	});

	app.post<IdParams>("/v1/schedules/:id/clear-status", async (request, reply) => {
		const id = request.params.id;
		requireSchedule(deps, id);
		await attempt(() => deps.clearScheduleStatus(id));
		return reply.code(204).send();
	});

	app.post<IdParams>("/v1/schedules/:id/always-show", async (request, reply) => {
		const body = parseBody(RemoteSetScheduleAlwaysShowBodySchema, request.body);
		const id = request.params.id;
		requireSchedule(deps, id);
		await attempt(() => deps.setScheduleAlwaysShow(id, body.alwaysShowStatus));
		return reply.code(204).send();
	});

	app.post<IdParams>("/v1/schedules/:id/enabled", async (request, reply) => {
		const body = parseBody(RemoteSetScheduleEnabledBodySchema, request.body);
		const id = request.params.id;
		requireSchedule(deps, id);
		await attempt(() => deps.setScheduleEnabled(id, body.enabled));
		return reply.code(204).send();
	});
}
