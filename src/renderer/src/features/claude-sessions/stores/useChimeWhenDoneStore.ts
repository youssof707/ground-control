import { create } from "zustand";

interface State {
	armed: Record<string, true>;
	toggle: (sessionId: string) => void;
	disarm: (sessionId: string) => void;
}

export const useChimeWhenDoneStore = create<State>((set) => ({
	armed: {},
	toggle: (sessionId) =>
		set((s) => {
			const next = { ...s.armed };
			if (next[sessionId]) delete next[sessionId];
			else next[sessionId] = true;
			return { armed: next };
		}),
	disarm: (sessionId) =>
		set((s) => {
			if (!s.armed[sessionId]) return s;
			const next = { ...s.armed };
			delete next[sessionId];
			return { armed: next };
		}),
}));
