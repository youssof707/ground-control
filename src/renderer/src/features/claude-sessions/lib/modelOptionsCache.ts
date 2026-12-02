import { create } from "zustand";
import {
	toModelOptions,
	type ModelOption,
} from "@shared/claude-sessions/modelOptions";

export type { ModelOption };

interface State {
	options: ModelOption[] | null;
	error: string | null;
	loading: boolean;
}

export const useModelOptionsStore = create<State>(() => ({
	options: null,
	error: null,
	loading: false,
}));

let inFlight: Promise<void> | null = null;

function describeError(err: unknown): string {
	return err instanceof Error && err.message
		? `Couldn't list models: ${err.message}`
		: "Couldn't reach the Claude CLI to list models. Try again.";
}

export function refreshModelOptions(sessionId?: string): Promise<void> {
	if (inFlight) return inFlight;
	useModelOptionsStore.setState({ loading: true, error: null });
	inFlight = (async () => {
		try {
			const list = await window.claude.getSupportedModels(sessionId);
			useModelOptionsStore.setState({ options: toModelOptions(list), error: null });
		} catch (err) {
			console.error("[ccw] getSupportedModels failed:", err);
			if (useModelOptionsStore.getState().options === null) {
				useModelOptionsStore.setState({ error: describeError(err) });
			}
		} finally {
			useModelOptionsStore.setState({ loading: false });
			inFlight = null;
		}
	})();
	return inFlight;
}

export function assignModelHotkeys(titles: string[]): (string | null)[] {
	const taken = new Set<string>();
	return titles.map((title) => {
		for (const ch of title.toLowerCase()) {
			if (ch < "a" || ch > "z" || taken.has(ch)) continue;
			taken.add(ch);
			return ch;
		}
		return null;
	});
}
