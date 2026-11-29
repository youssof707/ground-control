import type { z } from "zod";

export class HttpError extends Error {
	constructor(
		readonly statusCode: number,
		message: string,
	) {
		super(message);
	}
}

export function parseBody<T>(schema: z.ZodType<T>, body: unknown): T {
	const result = schema.safeParse(body ?? {});
	if (result.success) return result.data;
	const issue = result.error.issues[0];
	const where = issue?.path.length ? `${issue.path.join(".")}: ` : "";
	throw new HttpError(400, `${where}${issue?.message ?? "Invalid body"}`);
}
