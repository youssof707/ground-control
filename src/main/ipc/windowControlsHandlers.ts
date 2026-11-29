import { BrowserWindow, ipcMain } from "electron";

function senderWindow(event: Electron.IpcMainInvokeEvent): BrowserWindow | null {
	const win = BrowserWindow.fromWebContents(event.sender);
	return win && !win.isDestroyed() ? win : null;
}

function toggleZoom(win: BrowserWindow): void {
	if (win.isMaximized()) win.unmaximize();
	else win.maximize();
}

export function registerWindowControlsHandlers(): void {
	ipcMain.handle("window:close", (event) => {
		senderWindow(event)?.close();
	});

	ipcMain.handle("window:minimize", (event) => {
		const win = senderWindow(event);
		if (!win || win.isFullScreen()) return;
		win.minimize();
	});

	ipcMain.handle("window:zoom", (event, mode: "fullscreen" | "zoom") => {
		const win = senderWindow(event);
		if (!win) return;
		if (mode === "zoom" && !win.isFullScreen()) toggleZoom(win);
		else win.setFullScreen(!win.isFullScreen());
	});
}
