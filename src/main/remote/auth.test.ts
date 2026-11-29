import { describe, expect, it } from "vitest";
import { bearerTokenOf, tokensMatch } from "./auth";
import { generateToken } from "./store";

describe("bearer auth helpers", () => {
	it("parses a bearer header", () => {
		expect(bearerTokenOf("Bearer abc")).toBe("abc");
		expect(bearerTokenOf("bearer abc")).toBe("abc");
		expect(bearerTokenOf("Basic abc")).toBeNull();
		expect(bearerTokenOf(undefined)).toBeNull();
		expect(bearerTokenOf(["Bearer abc"])).toBeNull();
	});

	it("compares tokens safely regardless of length", () => {
		const token = generateToken();
		expect(tokensMatch(token, token)).toBe(true);
		expect(tokensMatch(`${token}x`, token)).toBe(false);
		expect(tokensMatch(token.slice(1), token)).toBe(false);
		expect(tokensMatch("", token)).toBe(false);
		expect(tokensMatch(null, token)).toBe(false);
		expect(tokensMatch(token, "")).toBe(false);
	});

	it("generates 32 random bytes as base64url", () => {
		const token = generateToken();
		expect(token).toMatch(/^[A-Za-z0-9_-]{43}$/);
		expect(generateToken()).not.toBe(token);
	});
});
