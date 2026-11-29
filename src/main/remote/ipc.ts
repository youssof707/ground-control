import { ipcMain } from "electron";
import { REMOTE_IPC, type RemoteState } from "../../shared/remote";

export interface RemoteIpcTarget {
	getState(): Promise<RemoteState>;
	setEnabled(enabled: boolean): Promise<RemoteState>;
	resetPairing(): Promise<RemoteState>;
}

export function registerRemoteIpc(target: RemoteIpcTarget): () => void {
	ipcMain.handle(REMOTE_IPC.getState, () => target.getState());
	ipcMain.handle(REMOTE_IPC.setEnabled, (_e, enabled: unknown) => {
		if (typeof enabled !== "boolean") throw new Error("enabled must be a boolean");
		return target.setEnabled(enabled);
	});
	ipcMain.handle(REMOTE_IPC.resetPairing, () => target.resetPairing());
	return () => {
		ipcMain.removeHandler(REMOTE_IPC.getState);
		ipcMain.removeHandler(REMOTE_IPC.setEnabled);
		ipcMain.removeHandler(REMOTE_IPC.resetPairing);
	};
}
