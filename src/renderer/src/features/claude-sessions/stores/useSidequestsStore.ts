import { create } from "zustand";
import type { ClaudeSessionFull } from "@shared/schemas/claude_session";
import type {
	SessionMessage,
	SessionMode,
	SessionUsage,
	SessionStatus,
} from "@shared/claude-sessions/types";

const discardedIds = new Set<string>();

export function newSidequestId(): string {
	return crypto.randomUUID();
}

export interface SidequestState {
	sidequestId: string;
	parentSessionId: string;
	/** Wrapper message id in the parent thread this sidequest branched at. */
	forkMessageId: string | null;
	messages: SessionMessage[];
	/** "starting" covers the window between the IPC call and `sidequest:started`. */
	status: "starting" | SessionStatus;
	mode: SessionMode;
	/** Model override, or undefined = the CLI default. */
	model?: string;
	/** When the override was last requested — gates the "pending" label. */
	modelChangedAt?: number;
	contextTokens?: number;
	usage?: SessionUsage;
	error?: string;
	createdAt: number;
}

interface State {
	byParent: Record<string, SidequestState>;
	/**
	 * Bumped whenever something wants the sidequest composer focused with the
	 * caret at the end (Cmd+S, Clear). The panel watches this rather than a
	 * boolean so repeated requests always re-fire.
	 */
	focusNonce: number;
	register: (input: {
		sidequestId: string;
		parentSessionId: string;
		forkMessageId: string | null;
		mode: SessionMode;
		model?: string;
	}) => void;
	upsertFromStarted: (input: {
		parentSessionId: string;
		sidequestId: string;
		mode: SessionMode;
		model?: string;
	}) => void;
	appendMessage: (sidequestId: string, message: SessionMessage) => void;
	/** Apply a `sidequest:patch` (mode / model / context sync from main). */
	patch: (
		sidequestId: string,
		fields: {
			mode?: SessionMode;
			model?: string;
			modelChangedAt?: number;
			contextTokens?: number;
			usage?: SessionUsage;
		},
	) => void;
	setStatus: (sidequestId: string, status: SessionStatus) => void;
	setError: (sidequestId: string, error: string) => void;
	discard: (parentSessionId: string) => void;
	hydrate: (rows: ClaudeSessionFull[]) => void;
	parentOf: (sidequestId: string) => string | undefined;
	bumpFocus: () => void;
}

export const useSidequestsStore = create<State>((set, get) => ({
	byParent: {},
	focusNonce: 0,

	// Called by the renderer *before* invoking `sidequest:start`, using an id
	// it minted itself. That gives the panel an instant "starting" state and
	// removes any race with the synchronous `sidequest:started` broadcast.
	register: ({ sidequestId, parentSessionId, forkMessageId, mode, model }) =>
		set((s) => ({
			byParent: {
				...s.byParent,
				[parentSessionId]: {
					sidequestId,
					parentSessionId,
					forkMessageId,
					messages: [],
					status: "starting",
					// Seeded from the parent so the composer's toggle and model
					// label are correct during the "starting" window, before
					// `sidequest:started` echoes main's copy of the same values.
					mode,
					model,
					createdAt: Date.now(),
				},
			},
		})),

	// `sidequest:started` only confirms what `register` already recorded, so
	// this is a no-op unless the entry went missing (other window, reload).
	upsertFromStarted: ({ parentSessionId, sidequestId, mode, model }) =>
		set((s) => {
			const prev = s.byParent[parentSessionId];
			if (prev?.sidequestId === sidequestId) {
				return {
					byParent: {
						...s.byParent,
						[parentSessionId]: {
							...prev,
							status: "idle",
							mode,
							model,
							// A sidequest that just started successfully has no
							// error — without this the banner from a previous
							// failed start outlives the fork that fixed it.
							error: undefined,
						},
					},
				};
			}
			return {
				byParent: {
					...s.byParent,
					[parentSessionId]: {
						sidequestId,
						parentSessionId,
						forkMessageId: prev?.forkMessageId ?? null,
						messages: [],
						status: "idle",
						mode,
						model,
						createdAt: Date.now(),
					},
				},
			};
		}),

	appendMessage: (sidequestId, message) =>
		set((s) => {
			const parentId = findParent(s.byParent, sidequestId);
			if (!parentId) return s;
			const sq = s.byParent[parentId];
			// Dedupe by message id — a refetch or double-broadcast must not
			// duplicate a turn in the transcript.
			if (sq.messages.some((m) => m.id === message.id)) return s;
			return {
				byParent: {
					...s.byParent,
					[parentId]: { ...sq, messages: [...sq.messages, message] },
				},
			};
		}),

	// `model` is intentionally assigned unconditionally when the key is
	// present: `undefined` is a meaningful value (clear the override), so a
	// `?? prev` fallback would make "switch back to Default" impossible.
	patch: (sidequestId, fields) =>
		set((s) => {
			const parentId = findParent(s.byParent, sidequestId);
			if (!parentId) return s;
			const sq = s.byParent[parentId];
			return {
				byParent: {
					...s.byParent,
					[parentId]: {
						...sq,
						...("mode" in fields && fields.mode ? { mode: fields.mode } : {}),
						...("model" in fields ? { model: fields.model } : {}),
						...("modelChangedAt" in fields
							? { modelChangedAt: fields.modelChangedAt }
							: {}),
						...("contextTokens" in fields
							? { contextTokens: fields.contextTokens }
							: {}),
						...("usage" in fields ? { usage: fields.usage } : {}),
					},
				},
			};
		}),

	setStatus: (sidequestId, status) =>
		set((s) => {
			const parentId = findParent(s.byParent, sidequestId);
			if (!parentId) return s;
			return {
				byParent: {
					...s.byParent,
					[parentId]: { ...s.byParent[parentId], status },
				},
			};
		}),

	setError: (sidequestId, error) =>
		set((s) => {
			const parentId = findParent(s.byParent, sidequestId);
			if (!parentId) return s;
			return {
				byParent: {
					...s.byParent,
					[parentId]: { ...s.byParent[parentId], status: "errored", error },
				},
			};
		}),

	discard: (parentSessionId) =>
		set((s) => {
			if (!(parentSessionId in s.byParent)) return s;
			discardedIds.add(s.byParent[parentSessionId].sidequestId);
			const rest = { ...s.byParent };
			delete rest[parentSessionId];
			return { byParent: rest };
		}),

	hydrate: (rows) =>
		set((s) => {
			const byParent = { ...s.byParent };
			for (const row of rows) {
				const parentId = row.sidequestParentId;
				if (!parentId || discardedIds.has(row.id)) continue;
				const prev = byParent[parentId];
				if (prev && prev.sidequestId !== row.id) continue;
				const known = new Set(row.messages.map((m) => m.id));
				const live = prev?.messages.filter((m) => !known.has(m.id)) ?? [];
				byParent[parentId] = {
					sidequestId: row.id,
					parentSessionId: parentId,
					forkMessageId: row.sidequestForkMessageId ?? null,
					messages: [...row.messages, ...live],
					status: prev && prev.status !== "starting" ? prev.status : row.status,
					mode: prev?.mode ?? row.mode,
					model: prev ? prev.model : row.model,
					modelChangedAt: prev ? prev.modelChangedAt : row.modelChangedAt,
					contextTokens: prev?.contextTokens ?? row.contextTokens,
					usage: prev?.usage ?? row.usage,
					error: prev ? prev.error : row.error,
					createdAt: row.createdAt,
				};
			}
			return { byParent };
		}),

	parentOf: (sidequestId) => findParent(get().byParent, sidequestId),

	bumpFocus: () => set((s) => ({ focusNonce: s.focusNonce + 1 })),
}));

export function isSidequestId(id: string | undefined | null): id is string {
	return !!id && findParent(useSidequestsStore.getState().byParent, id) !== undefined;
}

/**
 * Reverse lookup: broadcasts are keyed by sidequest id, the store by parent id.
 * At most one sidequest per parent and rarely more than a handful of parents,
 * so a linear scan is cheaper than maintaining a second index.
 */
function findParent(
	byParent: Record<string, SidequestState>,
	sidequestId: string,
): string | undefined {
	for (const [parentId, sq] of Object.entries(byParent)) {
		if (sq.sidequestId === sidequestId) return parentId;
	}
	return undefined;
}

/**
 * Same reverse lookup as `findParent`, but returns the row itself rather
 * than the parent id. Exported (unlike `findParent`) so composer-side
 * scalar selectors — e.g. `useSidequestsStore(s => sidequestByChildId(s.byParent, id)?.mode)`
 * — can read a single field of a sidequest by its *own* id without
 * subscribing to the whole `SidequestState` object, which is rebuilt on
 * every streamed message (see `appendMessage`) and would otherwise
 * re-render the composer per token.
 */
export function sidequestByChildId(
	byParent: Record<string, SidequestState>,
	sidequestId: string,
): SidequestState | undefined {
	const parentId = findParent(byParent, sidequestId);
	return parentId ? byParent[parentId] : undefined;
}
