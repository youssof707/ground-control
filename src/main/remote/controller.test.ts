import net from "node:net";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import type { FastifyInstance } from "fastify";
import type { RemoteState } from "../../shared/remote";
import { createRemoteController, type ControllerDeps } from "./controller";
import type { RemoteAccessStore, RemoteAccessFile } from "./store";
import { makeWorld } from "./testDeps";

function memoryStore(initial: Partial<RemoteAccessFile> = {}): RemoteAccessStore {
	let data: RemoteAccessFile = { enabled: false, token: "", ...initial };
	let n = 0;
	return {
		get: () => ({ ...data }),
		setEnabled: async (enabled) => {
			data = { ...data, enabled };
		},
		token: async () => {
			if (!data.token) data = { ...data, token: `token-${++n}` };
			return data.token;
		},
		regenerateToken: async () => {
			data = { ...data, token: `token-${++n}` };
			return data.token;
		},
	};
}

function setup(overrides: Partial<ControllerDeps> = {}) {
	const world = makeWorld();
	const states: RemoteState[] = [];
	const untaps: ReturnType<typeof vi.fn>[] = [];
	const addBroadcastTap = vi.fn(() => {
		const untap = vi.fn();
		untaps.push(untap);
		return untap;
	});
	const listened: FastifyInstance[] = [];
	const listen = vi.fn(async (app: FastifyInstance) => {
		listened.push(app);
	});
	const deps: ControllerDeps = {
		store: memoryStore(),
		remoteDeps: world.deps,
		port: 41752,
		detectIp: vi.fn(() => "100.64.1.1"),
		addBroadcastTap,
		notify: (state) => states.push(state),
		machineName: () => "Test Mac",
		watchMs: 10_000,
		listen,
		pairing: vi.fn(async (ip: string, port: number, token: string, name: string) => ({
			url: `gcremote://pair?h=${ip}&p=${port}&t=${token}&n=${name}`,
			qrDataUrl: "data:image/png;base64,AAAA",
		})),
		...overrides,
	};
	return { deps, states, untaps, addBroadcastTap, listen, listened };
}

describe("remote controller (fake listen)", () => {
	beforeEach(() => vi.useFakeTimers());
	afterEach(() => vi.useRealTimers());

	it("disabled: opens no socket, adds no tap, starts no interval", async () => {
		const { deps, listen, addBroadcastTap } = setup();
		const controller = createRemoteController(deps);
		const state = await controller.start();
		expect(state).toMatchObject({ enabled: false, status: "off", tailnetIp: null, pairing: null });
		expect(listen).not.toHaveBeenCalled();
		expect(addBroadcastTap).not.toHaveBeenCalled();
		expect(deps.detectIp).not.toHaveBeenCalled();
		expect(vi.getTimerCount()).toBe(0);
	});

	it("on then off: listens, taps, watches, then tears everything down", async () => {
		const { deps, listen, addBroadcastTap, untaps, listened, states } = setup();
		const controller = createRemoteController(deps);
		await controller.start();
		const on = await controller.setEnabled(true);
		expect(on).toMatchObject({ enabled: true, status: "listening", tailnetIp: "100.64.1.1", port: 41752 });
		expect(on.pairing?.url).toBe("gcremote://pair?h=100.64.1.1&p=41752&t=token-1&n=Test Mac");
		expect(listen).toHaveBeenCalledWith(expect.anything(), "100.64.1.1", 41752);
		expect(addBroadcastTap).toHaveBeenCalledTimes(1);
		expect(vi.getTimerCount()).toBe(1);
		const closeSpy = vi.spyOn(listened[0], "close");

		const off = await controller.setEnabled(false);
		expect(off).toMatchObject({ enabled: false, status: "off", pairing: null, tailnetIp: null });
		expect(untaps[0]).toHaveBeenCalled();
		expect(closeSpy).toHaveBeenCalled();
		expect(vi.getTimerCount()).toBe(0);
		expect(states.map((s) => s.status)).toEqual(["off", "listening", "off"]);
	});

	it("waits for Tailscale and binds once an address appears", async () => {
		let ip: string | null = null;
		const { deps, listen } = setup({ detectIp: () => ip, store: memoryStore({ enabled: true }) });
		const controller = createRemoteController(deps);
		expect(await controller.start()).toMatchObject({ status: "waiting", tailnetIp: null });
		expect(listen).not.toHaveBeenCalled();
		ip = "100.90.0.1";
		await vi.advanceTimersByTimeAsync(10_000);
		expect(controller.getState()).toMatchObject({ status: "listening", tailnetIp: "100.90.0.1" });
		ip = "100.90.0.2";
		await vi.advanceTimersByTimeAsync(10_000);
		expect(listen).toHaveBeenLastCalledWith(expect.anything(), "100.90.0.2", 41752);
		ip = null;
		await vi.advanceTimersByTimeAsync(10_000);
		expect(controller.getState()).toMatchObject({ status: "waiting", pairing: null });
		await controller.stop();
		expect(vi.getTimerCount()).toBe(0);
	});

	it("reports bind errors without throwing", async () => {
		const err = Object.assign(new Error("listen EADDRINUSE"), { code: "EADDRINUSE" });
		const { deps, addBroadcastTap } = setup({
			store: memoryStore({ enabled: true }),
			listen: vi.fn(async () => {
				throw err;
			}),
		});
		const controller = createRemoteController(deps);
		const state = await controller.start();
		expect(state).toMatchObject({ status: "error", error: "Port 41752 is already in use", pairing: null });
		expect(addBroadcastTap).not.toHaveBeenCalled();
		await controller.setEnabled(false);
		expect(vi.getTimerCount()).toBe(0);
	});

	it("reset pairing rotates the token and restarts the server", async () => {
		const { deps, listen, untaps } = setup({ store: memoryStore({ enabled: true }) });
		const controller = createRemoteController(deps);
		await controller.start();
		const state = await controller.resetPairing();
		expect(state.pairing?.url).toContain("t=token-2");
		expect(listen).toHaveBeenCalledTimes(2);
		expect(untaps[0]).toHaveBeenCalled();
		await controller.stop();
	});
});

describe("remote controller (real socket)", () => {
	function canConnect(port: number): Promise<boolean> {
		return new Promise((resolve) => {
			const socket = net.connect({ host: "127.0.0.1", port });
			socket.once("connect", () => {
				socket.destroy();
				resolve(true);
			});
			socket.once("error", () => resolve(false));
		});
	}

	it("closes the listening socket when turned off", async () => {
		const port = 41000 + Math.floor(Math.random() * 500);
		const { deps } = setup({
			detectIp: () => "127.0.0.1",
			port,
			listen: undefined,
		});
		const controller = createRemoteController(deps);
		await controller.start();
		expect(await controller.setEnabled(true)).toMatchObject({ status: "listening" });
		expect(await canConnect(port)).toBe(true);
		const res = await fetch(`http://127.0.0.1:${port}/v1/info`);
		expect(res.status).toBe(403);
		await controller.setEnabled(false);
		expect(await canConnect(port)).toBe(false);
	});
});
