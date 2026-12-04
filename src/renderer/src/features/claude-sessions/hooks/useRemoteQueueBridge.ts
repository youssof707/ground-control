import { useEffect } from "react";
import type { UserContentBlock } from "@shared/claude-sessions/types";
import {
	QUEUE_IPC,
	REMOTE_IMAGE_MEDIA_TYPES,
	type QueueCancelPayload,
	type QueueEnqueuePayload,
	type QueueMirrorItem,
	type QueueReorderPayload,
	type QueueSyncPayload,
} from "@shared/remote";
import {
	useQueuedMessagesStore,
	type QueuedMessage,
	type QueueError,
} from "../stores/useQueuedMessagesStore";
import { isDraftId } from "../stores/useDraftSessionsStore";
import { isSidequestId } from "../stores/useSidequestsStore";
import { draftFromBlocks } from "../lib/composerImages";
import { HANDOFF_COMMAND } from "../lib/handoffCommand";
import { isPauseCommand } from "../lib/pauseCommand";

type MirrorMediaType = QueueMirrorItem["images"][number]["mediaType"];

const MIRRORABLE_MEDIA_TYPES: readonly string[] = REMOTE_IMAGE_MEDIA_TYPES;

function isMirrorable(sessionId: string): boolean {
	return !isSidequestId(sessionId) && !isDraftId(sessionId);
}

function blocksFor(payload: QueueEnqueuePayload): UserContentBlock[] {
	const blocks: UserContentBlock[] = payload.images.map((image) => ({
		type: "image",
		source: { type: "base64", media_type: image.mediaType, data: image.data },
	}));
	if (payload.text) blocks.push({ type: "text", text: payload.text });
	return blocks;
}

function mirrorItem(
	msg: QueuedMessage,
	index: number,
	error: QueueError | undefined,
): QueueMirrorItem {
	const draft = draftFromBlocks(msg.blocks);
	const ownsError = error
		? error.messageId
			? error.messageId === msg.id
			: index === 0
		: false;
	return {
		id: msg.id,
		text: msg.handoffAfter ? HANDOFF_COMMAND : draft.text,
		images: draft.images
			.filter((image) => MIRRORABLE_MEDIA_TYPES.includes(image.media_type))
			.map((image) => ({
				mediaType: image.media_type as MirrorMediaType,
				data: image.data,
			})),
		queuedAt: msg.queuedAt,
		error: ownsError ? (error?.message ?? null) : null,
	};
}

export function useRemoteQueueBridge() {
	useEffect(() => {
		if (!window.claude) return;
		const claude = window.claude;
		claude.resetQueueMirror();

		const snapshot = (sessionId: string): QueueSyncPayload => {
			const state = useQueuedMessagesStore.getState();
			const queue = state.queuesBySession[sessionId] ?? [];
			const error = state.errorsBySession[sessionId];
			return {
				sessionId,
				held: !!state.heldSessions[sessionId],
				items: queue.map((msg, i) => mirrorItem(msg, i, error)),
			};
		};

		const initial = useQueuedMessagesStore.getState();
		for (const sessionId of Object.keys(initial.queuesBySession)) {
			if (isMirrorable(sessionId)) claude.syncQueue(snapshot(sessionId));
		}

		const unsubscribe = useQueuedMessagesStore.subscribe((state, prev) => {
			const touched = new Set<string>();
			const collect = <T>(next: Record<string, T>, before: Record<string, T>) => {
				if (next === before) return;
				for (const id of new Set([...Object.keys(next), ...Object.keys(before)])) {
					if (next[id] !== before[id]) touched.add(id);
				}
			};
			collect(state.queuesBySession, prev.queuesBySession);
			collect(state.errorsBySession, prev.errorsBySession);
			collect(state.heldSessions, prev.heldSessions);
			for (const sessionId of touched) {
				if (isMirrorable(sessionId)) claude.syncQueue(snapshot(sessionId));
			}
		});

		const offEnqueue = claude.on(QUEUE_IPC.enqueue, (raw) => {
			const payload = raw as QueueEnqueuePayload;
			const store = useQueuedMessagesStore.getState();
			const existing = store.queuesBySession[payload.sessionId] ?? [];
			if (existing.some((msg) => msg.id === payload.id)) return;
			store.enqueue(payload.sessionId, {
				id: payload.id,
				blocks: blocksFor(payload),
				preview: payload.text,
				imageCount: payload.images.length,
				queuedAt: payload.queuedAt,
				switchModel: payload.switchModel
					? { model: payload.switchModel.model ?? undefined }
					: undefined,
				...(payload.images.length === 0 && isPauseCommand(payload.text)
					? { pause: true as const }
					: {}),
			});
			store.setError(payload.sessionId, null);
		});

		const offCancel = claude.on(QUEUE_IPC.cancel, (raw) => {
			const { sessionId, messageId } = raw as QueueCancelPayload;
			const store = useQueuedMessagesStore.getState();
			const error = store.errorsBySession[sessionId];
			store.cancel(sessionId, messageId);
			if (!error?.messageId || error.messageId === messageId) {
				store.setError(sessionId, null);
			}
		});

		const offReorder = claude.on(QUEUE_IPC.reorder, (raw) => {
			const { sessionId, ids } = raw as QueueReorderPayload;
			useQueuedMessagesStore.getState().reorder(sessionId, ids);
		});

		return () => {
			unsubscribe();
			offEnqueue();
			offCancel();
			offReorder();
		};
	}, []);
}
