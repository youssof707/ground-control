import { is } from "@electron-toolkit/utils";
import { REMOTE_IPC, REMOTE_PORT_DEV, REMOTE_PORT_PROD, type RemoteState } from "../../shared/remote";
import { resolveDataDir } from "../core/store/data_dir";
import type { SessionsRuntime } from "../ipc/sessionsHandlers";
import { addBroadcastTap, broadcast } from "../windows";
import { createRemoteController, type RemoteController } from "./controller";
import { registerRemoteIpc } from "./ipc";
import { machineName } from "./pairing";
import { registerQueueMirrorIpc } from "./queueMirror";
import { buildRemoteDeps } from "./runtimeDeps";
import { openRemoteAccessStore } from "./store";
import { detectTailnetIp } from "./tailnet";

export const REMOTE_PORT = is.dev ? REMOTE_PORT_DEV : REMOTE_PORT_PROD;

let controllerReady: Promise<RemoteController | null> | null = null;
let unregisterIpc: (() => void) | null = null;
let unregisterQueueMirror: (() => void) | null = null;

const offState = (): RemoteState => ({
	enabled: false,
	status: "off",
	tailnetIp: null,
	port: REMOTE_PORT,
	error: null,
	pairing: null,
});

async function createController(runtime: SessionsRuntime): Promise<RemoteController | null> {
	try {
		const store = await openRemoteAccessStore(resolveDataDir());
		const controller = createRemoteController({
			store,
			remoteDeps: buildRemoteDeps(runtime),
			port: REMOTE_PORT,
			detectIp: () => detectTailnetIp(),
			addBroadcastTap,
			notify: (state) => broadcast(REMOTE_IPC.changed, state),
			machineName,
		});
		await controller.start();
		return controller;
	} catch (err) {
		console.error("[remote] failed to initialize remote access:", err);
		return null;
	}
}

export function initRemoteAccess(runtime: SessionsRuntime | null): void {
	if (controllerReady || !runtime) return;
	unregisterQueueMirror = registerQueueMirrorIpc();
	const ready = createController(runtime);
	controllerReady = ready;
	const withController = async (
		fn: (c: RemoteController) => RemoteState | Promise<RemoteState>,
	): Promise<RemoteState> => {
		const controller = await ready;
		return controller ? fn(controller) : offState();
	};
	unregisterIpc = registerRemoteIpc({
		getState: () => withController((c) => c.getState()),
		setEnabled: (enabled) => withController((c) => c.setEnabled(enabled)),
		resetPairing: () => withController((c) => c.resetPairing()),
	});
}

export async function stopRemoteAccess(): Promise<void> {
	const ready = controllerReady;
	controllerReady = null;
	unregisterIpc?.();
	unregisterIpc = null;
	unregisterQueueMirror?.();
	unregisterQueueMirror = null;
	const controller = ready ? await ready : null;
	await controller?.stop();
}
