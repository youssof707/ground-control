import os from "node:os";

const CGNAT_BASE = (100 << 24) | (64 << 16);
const CGNAT_MASK = 0xffc00000;

function parseIpv4(addr: string): number | null {
	const parts = addr.split(".");
	if (parts.length !== 4) return null;
	let value = 0;
	for (const part of parts) {
		if (!/^\d{1,3}$/.test(part)) return null;
		const n = Number(part);
		if (n > 255) return null;
		value = value * 256 + n;
	}
	return value;
}

function stripMapped(addr: string): string {
	const lower = addr.toLowerCase();
	return lower.startsWith("::ffff:") ? addr.slice(7) : addr;
}

export function isTailnetAddress(addr: string | null | undefined): boolean {
	if (typeof addr !== "string" || addr.length === 0) return false;
	const value = parseIpv4(stripMapped(addr.trim()));
	if (value === null) return false;
	return ((value & CGNAT_MASK) >>> 0) === CGNAT_BASE >>> 0;
}

type InterfaceMap = ReturnType<typeof os.networkInterfaces>;

export function detectTailnetIp(
	interfaces: InterfaceMap = os.networkInterfaces(),
): string | null {
	for (const entries of Object.values(interfaces)) {
		for (const entry of entries ?? []) {
			const isV4 = entry.family === "IPv4" || (entry.family as unknown) === 4;
			if (!isV4 || entry.internal) continue;
			if (isTailnetAddress(entry.address)) return entry.address;
		}
	}
	return null;
}
