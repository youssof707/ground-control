import type { FastifyInstance } from "fastify";
import type { RemotePairing, RemoteState, RemoteStatus } from "../../shared/remote";
import { createEventHub, type EventHub } from "./events";
import { buildPairing } from "./pairing";
import { buildRemoteServer } from "./server";
import type { RemoteAccessStore } from "./store";
import type { BroadcastTap, RemoteDeps } from "./types";

export const WATCH_INTERVAL_MS = 10_000;

export interface ControllerDeps {
	store: RemoteAccessStore;
	remoteDeps: RemoteDeps;
	port: number;
	detectIp: () => string | null;
	addBroadcastTap: (tap: BroadcastTap) => () => void;
	notify: (state: RemoteState) => void;
	machineName: () => string;
	watchMs?: number;
	listen?: (app: FastifyInstance, host: string, port: number) => Promise<void>;
	pairing?: typeof buildPairing;
}

export interface RemoteController {
	start(): Promise<RemoteState>;
	getState(): RemoteState;
	setEnabled(enabled: boolean): Promise<RemoteState>;
	resetPairing(): Promise<RemoteState>;
	stop(): Promise<void>;
}

interface Running {
	app: FastifyInstance;
	hub: EventHub;
	untap: () => void;
	ip: string;
}

function describeBindError(err: unknown, port: number): string {
	const code = (err as NodeJS.ErrnoException | null)?.code;
	if (code === "EADDRINUSE") return `Port ${port} is already in use`;
	if (code === "EADDRNOTAVAIL") return "The Tailscale address is not available";
	if (code === "EACCES") return `Not allowed to listen on port ${port}`;
	return err instanceof Error ? err.message : "Could not start the remote server";
}

const defaultListen = async (app: FastifyInstance, host: string, port: number) => {
	await app.listen({ host, port });
};

export function createRemoteController(deps: ControllerDeps): RemoteController {
	const watchMs = deps.watchMs ?? WATCH_INTERVAL_MS;
	const listen = deps.listen ?? defaultListen;
	const makePairing = deps.pairing ?? buildPairing;
	let running: Running | null = null;
	let watcher: NodeJS.Timeout | null = null;
	let status: RemoteStatus = "off";
	let tailnetIp: string | null = null;
	let error: string | null = null;
	let pairing: RemotePairing | null = null;
	let lastEmitted = "";
	let stopped = false;
	let queue: Promise<unknown> = Promise.resolve();

	const serial = <T>(fn: () => Promise<T>): Promise<T> => {
		const next = queue.then(fn);
		queue = next.catch(() => undefined);
		return next;
	};

	const snapshot = (): RemoteState => ({
		enabled: deps.store.get().enabled,
		status,
		tailnetIp,
		port: deps.port,
		error,
		pairing: status === "listening" ? pairing : null,
	});

	const emit = (): RemoteState => {
		const state = snapshot();
		const key = JSON.stringify(state);
		if (key !== lastEmitted) {
			lastEmitted = key;
			try {
				deps.notify(state);
			} catch (err) {
				console.error("[remote] notify failed:", err);
			}
		}
		return state;
	};

	const stopWatcher = () => {
		if (watcher) clearInterval(watcher);
		watcher = null;
	};

	const ensureWatcher = () => {
		if (watcher || stopped) return;
		watcher = setInterval(() => {
			void serial(reconcile).catch((err) =>
				console.error("[remote] watcher reconcile failed:", err),
			);
		}, watchMs);
		watcher.unref?.();
	};

	const teardown = async () => {
		const current = running;
		running = null;
		pairing = null;
		if (!current) return;
		current.untap();
		current.hub.closeAll();
		try {
			await current.app.close();
		} catch (err) {
			console.error("[remote] closing server failed:", err);
		}
	};

	const bringUp = async (ip: string) => {
		const token = await deps.store.token();
		const hub = createEventHub(deps.remoteDeps);
		const app = buildRemoteServer({ deps: deps.remoteDeps, hub, token, tailnetIp: ip });
		try {
			await listen(app, ip, deps.port);
		} catch (err) {
			hub.closeAll();
			await app.close().catch(() => undefined);
			throw err;
		}
		const untap = deps.addBroadcastTap(hub.tap);
		running = { app, hub, untap, ip };
		try {
			pairing = await makePairing(ip, deps.port, token, deps.machineName());
		} catch (err) {
			console.error("[remote] building pairing QR failed:", err);
			pairing = null;
		}
	};

	async function reconcile(): Promise<RemoteState> {
		if (stopped || !deps.store.get().enabled) {
			stopWatcher();
			await teardown();
			status = "off";
			tailnetIp = null;
			error = null;
			return emit();
		}
		ensureWatcher();
		const nextIp = deps.detectIp();
		if (running && running.ip === nextIp) return emit();
		await teardown();
		tailnetIp = nextIp;
		if (!nextIp) {
			status = "waiting";
			error = null;
			return emit();
		}
		try {
			await bringUp(nextIp);
			status = "listening";
			error = null;
		} catch (err) {
			const message = describeBindError(err, deps.port);
			if (status !== "error" || error !== message) {
				console.error("[remote] could not start remote server:", message);
			}
			status = "error";
			error = message;
		}
		return emit();
	}

	return {
		start: () => serial(reconcile),
		getState: snapshot,
		setEnabled: (enabled) =>
			serial(async () => {
				await deps.store.setEnabled(enabled);
				return reconcile();
			}),
		resetPairing: () =>
			serial(async () => {
				await teardown();
				await deps.store.regenerateToken();
				return reconcile();
			}),
		stop: () =>
			serial(async () => {
				stopped = true;
				stopWatcher();
				await teardown();
				status = "off";
				tailnetIp = null;
				error = null;
			}),
	};
}
