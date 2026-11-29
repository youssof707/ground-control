import { createHash, timingSafeEqual } from "node:crypto";

function digest(value: string): Buffer {
	return createHash("sha256").update(value, "utf8").digest();
}

export function bearerTokenOf(header: string | string[] | undefined): string | null {
	if (typeof header !== "string") return null;
	const match = /^Bearer\s+(\S+)\s*$/i.exec(header);
	return match ? match[1] : null;
}

export function tokensMatch(presented: string | null, expected: string): boolean {
	if (!presented || !expected) return false;
	const sameLength = presented.length === expected.length;
	const equal = timingSafeEqual(digest(presented), digest(expected));
	return sameLength && equal;
}
