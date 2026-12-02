import { ipcMain } from "electron";
import {
	QUEUE_IPC,
	QueueSyncPayloadSchema,
	type QueueMirrorItem,
	type RemoteSessionQueue,
} from "../../shared/remote";

interface MirroredQueue {
	held: boolean;
	items: QueueMirrorItem[];
}

type Listener = (sessionId: string) => void;

const queues = new Map<string, MirroredQueue>();
const listeners = new Set<Listener>();

function notify(sessionId: string): void {
	for (const listener of listeners) {
		try {
			listener(sessionId);
		} catch (err) {
			console.error("[remote] queue listener failed:", err);
		}
	}
}

export function onQueueChange(listener: Listener): () => void {
	listeners.add(listener);
	return () => {
		listeners.delete(listener);
	};
}

export function queueView(sessionId: string): RemoteSessionQueue {
	const queue = queues.get(sessionId);
	return {
		held: queue?.held ?? false,
		items: (queue?.items ?? []).map((item) => ({
			id: item.id,
			text: item.text,
			imageCount: item.images.length,
			queuedAt: item.queuedAt,
			error: item.error,
		})),
	};
}

export function queuedItem(sessionId: string, messageId: string): QueueMirrorItem | undefined {
	return queues.get(sessionId)?.items.find((item) => item.id === messageId);
}

export function dropFromMirror(sessionId: string, messageId: string): void {
	const queue = queues.get(sessionId);
	if (!queue) return;
	const items = queue.items.filter((item) => item.id !== messageId);
	if (items.length === queue.items.length) return;
	queues.set(sessionId, { ...queue, items });
	notify(sessionId);
}

export function reorderMirror(sessionId: string, ids: string[]): boolean {
	const queue = queues.get(sessionId);
	if (!queue || ids.length !== queue.items.length) return false;
	const byId = new Map(queue.items.map((item) => [item.id, item]));
	const items = ids.map((id) => byId.get(id));
	if (items.some((item) => !item) || new Set(ids).size !== ids.length) return false;
	queues.set(sessionId, { ...queue, items: items as QueueMirrorItem[] });
	notify(sessionId);
	return true;
}

export function addToMirror(sessionId: string, item: QueueMirrorItem): void {
	const queue = queues.get(sessionId) ?? { held: false, items: [] };
	if (queue.items.some((existing) => existing.id === item.id)) return;
	queues.set(sessionId, { ...queue, items: [...queue.items, item] });
	notify(sessionId);
}

function sync(raw: unknown): void {
	const parsed = QueueSyncPayloadSchema.safeParse(raw);
	if (!parsed.success) return;
	const { sessionId, held, items } = parsed.data;
	if (items.length === 0 && !held) queues.delete(sessionId);
	else queues.set(sessionId, { held, items });
	notify(sessionId);
}

function reset(): void {
	const known = [...queues.keys()];
	queues.clear();
	for (const sessionId of known) notify(sessionId);
}

export function registerQueueMirrorIpc(): () => void {
	const onSync = (_e: unknown, payload: unknown) => sync(payload);
	const onReset = () => reset();
	ipcMain.on(QUEUE_IPC.sync, onSync);
	ipcMain.on(QUEUE_IPC.reset, onReset);
	return () => {
		ipcMain.removeListener(QUEUE_IPC.sync, onSync);
		ipcMain.removeListener(QUEUE_IPC.reset, onReset);
	};
}
