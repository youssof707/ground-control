import Fastify, { type FastifyInstance } from "fastify";
import { bearerTokenOf, tokensMatch } from "./auth";
import type { EventHub } from "./events";
import { HttpError } from "./httpError";
import { registerInfoRoutes } from "./routes/info";
import { registerPermissionRoutes } from "./routes/permissions";
import { registerScheduleRoutes } from "./routes/schedules";
import { registerSessionRoutes } from "./routes/sessions";
import { isTailnetAddress } from "./tailnet";
import type { RemoteDeps } from "./types";

export const REMOTE_BODY_LIMIT = 1024 * 1024;

export interface RemoteServerOptions {
	deps: RemoteDeps;
	hub: EventHub;
	token: string;
	tailnetIp: string;
}

function stripProto(key: string, value: unknown): unknown {
	return key === "__proto__" || key === "constructor" ? undefined : value;
}

export function buildRemoteServer(options: RemoteServerOptions): FastifyInstance {
	const { deps, hub, token, tailnetIp } = options;
	const app = Fastify({
		logger: false,
		disableRequestLogging: true,
		bodyLimit: REMOTE_BODY_LIMIT,
		forceCloseConnections: true,
		return503OnClosing: true,
	});

	app.removeContentTypeParser("application/json");
	app.addContentTypeParser(
		"application/json",
		{ parseAs: "string", bodyLimit: REMOTE_BODY_LIMIT },
		(_request, body, done) => {
			const text = typeof body === "string" ? body : body.toString("utf8");
			if (text.trim() === "") {
				done(null, undefined);
				return;
			}
			try {
				done(null, JSON.parse(text, stripProto));
			} catch {
				done(new HttpError(400, "Body is not valid JSON"), undefined);
			}
		},
	);

	app.addHook("onRequest", async (request, reply) => {
		if (!isTailnetAddress(request.socket.remoteAddress)) {
			return reply.code(403).send({ error: "Forbidden" });
		}
		const presented = bearerTokenOf(request.headers.authorization);
		if (!tokensMatch(presented, token)) {
			return reply.code(401).send({ error: "Unauthorized" });
		}
	});

	app.setErrorHandler((err: unknown, _request, reply) => {
		const status =
			err instanceof HttpError
				? err.statusCode
				: typeof (err as { statusCode?: unknown }).statusCode === "number"
					? (err as { statusCode: number }).statusCode
					: 500;
		const safeStatus = status >= 400 && status < 600 ? status : 500;
		const message =
			safeStatus >= 500 && !(err instanceof HttpError)
				? "Internal error"
				: err instanceof Error
					? err.message
					: "Request failed";
		if (safeStatus >= 500) console.error("[remote] request failed:", err);
		return reply.code(safeStatus).send({ error: message });
	});

	app.setNotFoundHandler((_request, reply) =>
		reply.code(404).send({ error: "Not found" }),
	);

	registerInfoRoutes(app, deps, hub, tailnetIp);
	registerSessionRoutes(app, deps);
	registerPermissionRoutes(app, deps);
	registerScheduleRoutes(app, deps);
	return app;
}
