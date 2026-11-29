import { describe, expect, it } from "vitest";
import { detectTailnetIp, isTailnetAddress } from "./tailnet";

describe("isTailnetAddress", () => {
	it("accepts the edges of 100.64.0.0/10", () => {
		expect(isTailnetAddress("100.64.0.0")).toBe(true);
		expect(isTailnetAddress("100.64.0.1")).toBe(true);
		expect(isTailnetAddress("100.100.100.100")).toBe(true);
		expect(isTailnetAddress("100.127.255.255")).toBe(true);
	});

	it("rejects addresses just outside the range", () => {
		expect(isTailnetAddress("100.63.255.255")).toBe(false);
		expect(isTailnetAddress("100.128.0.0")).toBe(false);
		expect(isTailnetAddress("10.0.0.1")).toBe(false);
		expect(isTailnetAddress("192.168.1.5")).toBe(false);
		expect(isTailnetAddress("127.0.0.1")).toBe(false);
		expect(isTailnetAddress("0.0.0.0")).toBe(false);
	});

	it("handles the IPv4-mapped IPv6 form", () => {
		expect(isTailnetAddress("::ffff:100.101.102.103")).toBe(true);
		expect(isTailnetAddress("::FFFF:100.64.0.1")).toBe(true);
		expect(isTailnetAddress("::ffff:192.168.0.1")).toBe(false);
	});

	it("rejects malformed and non-IPv4 input", () => {
		expect(isTailnetAddress(undefined)).toBe(false);
		expect(isTailnetAddress(null)).toBe(false);
		expect(isTailnetAddress("")).toBe(false);
		expect(isTailnetAddress("100.64.0")).toBe(false);
		expect(isTailnetAddress("100.64.0.256")).toBe(false);
		expect(isTailnetAddress("100.64.0.1.2")).toBe(false);
		expect(isTailnetAddress("100.64.a.1")).toBe(false);
		expect(isTailnetAddress("fd7a:115c:a1e0::1")).toBe(false);
		expect(isTailnetAddress("::1")).toBe(false);
	});
});

describe("detectTailnetIp", () => {
	const iface = (address: string, family: "IPv4" | "IPv6" = "IPv4", internal = false) => ({
		address,
		family,
		internal,
		netmask: "",
		mac: "00:00:00:00:00:00",
		cidr: null,
		...(family === "IPv6" ? { scopeid: 0 } : {}),
	});

	it("returns the first non-internal IPv4 in the tailnet range", () => {
		const ip = detectTailnetIp({
			lo0: [iface("127.0.0.1", "IPv4", true)],
			en0: [iface("192.168.1.20"), iface("fe80::1", "IPv6")],
			utun4: [iface("fd7a:115c:a1e0::1", "IPv6"), iface("100.88.1.2")],
			utun5: [iface("100.99.1.2")],
		} as never);
		expect(ip).toBe("100.88.1.2");
	});

	it("returns null without a tailnet interface", () => {
		expect(
			detectTailnetIp({ en0: [iface("192.168.1.20")], lo0: [iface("100.64.0.1", "IPv4", true)] } as never),
		).toBeNull();
	});
});
