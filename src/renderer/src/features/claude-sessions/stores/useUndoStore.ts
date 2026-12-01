import { create } from "zustand";
import type { DeletedSessionEntry } from "@shared/claude-sessions/undo";

export type UndoEntry = DeletedSessionEntry;

interface State {
	entries: UndoEntry[];
	flashSessionId: string | null;

	hydrate: (entries: UndoEntry[]) => void;
	setFlash: (sessionId: string | null) => void;
}

export const useUndoStore = create<State>((set) => ({
	entries: [],
	flashSessionId: null,

	hydrate: (entries) => set({ entries }),

	setFlash: (sessionId) => set({ flashSessionId: sessionId }),
}));
