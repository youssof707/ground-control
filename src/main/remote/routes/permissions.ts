import type { FastifyInstance } from "fastify";
import { RemotePermissionDecisionBodySchema } from "../../../shared/remote";
import type { PermissionDecision } from "../../../shared/schemas/claude_session";
import { HttpError, parseBody } from "../httpError";
import { permissionKindOf } from "../projection";
import type { RemoteDeps } from "../types";
import { listPermissions } from "../views";
import { interruptSession } from "./sessions";
import { resumeAfterToolResult, toolUseIds } from "../modelSwitch";

export const PLAN_DENY_MESSAGE = "Keep planning — don't exit plan mode yet.";
export const QUESTION_DENY_MESSAGE = "Stopped by user.";
export const TOOL_DENY_MESSAGE = "Denied by user";

export function registerPermissionRoutes(app: FastifyInstance, deps: RemoteDeps): void {
	app.get("/v1/permissions", async () => ({ requests: listPermissions(deps) }));

	app.post<{ Params: { requestId: string } }>(
		"/v1/permissions/:requestId",
		async (request, reply) => {
			const body = parseBody(RemotePermissionDecisionBodySchema, request.body);
			const requestId = request.params.requestId;
			const pending = deps.broker.listPending().find((p) => p.requestId === requestId);
			if (!pending) throw new HttpError(404, "Permission request not found");
			const kind = permissionKindOf(pending.toolName);
			let decision: PermissionDecision;
			if (body.behavior === "allow") {
				if (kind === "question") {
					if (!body.answers || Object.keys(body.answers).length === 0) {
						throw new HttpError(400, "answers is required for a question");
					}
					decision = {
						requestId,
						behavior: "allow",
						updatedInput: { ...pending.input, answers: body.answers },
					};
				} else {
					decision = { requestId, behavior: "allow" };
				}
			} else {
				const fallback =
					kind === "plan"
						? PLAN_DENY_MESSAGE
						: kind === "question"
							? QUESTION_DENY_MESSAGE
							: TOOL_DENY_MESSAGE;
				decision = {
					requestId,
					behavior: "deny",
					message: body.message?.trim() || fallback,
				};
			}
			const sessionId = pending.sessionId;
			const ids = body.switchModel ? toolUseIds(deps, sessionId, pending.toolName) : null;
			if (!deps.broker.respond(decision)) {
				throw new HttpError(404, "Permission request not found");
			}
			const deniedQuestion = kind === "question" && decision.behavior === "deny";
			if (deniedQuestion) {
				await interruptSession(deps, sessionId);
			}
			if (body.switchModel) {
				const model = body.switchModel.model ?? undefined;
				if (deniedQuestion || !ids) {
					await deps.manager.setModel(sessionId, model);
				} else {
					void resumeAfterToolResult(deps, sessionId, ids, model).catch((err: unknown) =>
						console.error("[remote] deferred model switch failed:", err),
					);
				}
			}
			return reply.code(204).send();
		},
	);
}
