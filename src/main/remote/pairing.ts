import os from "node:os";
import { REMOTE_PAIR_SCHEME, type RemotePairing } from "../../shared/remote";

export function machineName(): string {
	const host = os.hostname().replace(/\.local$/i, "").trim();
	return host || "Mac";
}

export function pairingUrl(ip: string, port: number, token: string, name: string): string {
	const params = [
		`h=${encodeURIComponent(ip)}`,
		`p=${port}`,
		`t=${encodeURIComponent(token)}`,
		`n=${encodeURIComponent(name)}`,
	].join("&");
	return `${REMOTE_PAIR_SCHEME}://pair?${params}`;
}

export async function buildPairing(
	ip: string,
	port: number,
	token: string,
	name: string,
): Promise<RemotePairing> {
	const url = pairingUrl(ip, port, token, name);
	const { default: QRCode } = await import("qrcode");
	const qrDataUrl = await QRCode.toDataURL(url, {
		errorCorrectionLevel: "M",
		margin: 1,
		width: 512,
	});
	return { url, qrDataUrl };
}
