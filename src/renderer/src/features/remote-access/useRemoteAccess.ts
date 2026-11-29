import { useCallback, useEffect, useState } from "react";
import type { RemoteState } from "@shared/remote";

function errorText(err: unknown): string {
	const raw = err instanceof Error ? err.message : String(err);
	return raw.replace(/^Error invoking remote method '[^']+': (Error: )?/, "");
}

export function useRemoteAccess() {
	const [state, setState] = useState<RemoteState | null>(null);
	const [loadError, setLoadError] = useState<string | null>(null);
	const [toggling, setToggling] = useState(false);
	const [toggleError, setToggleError] = useState<string | null>(null);
	const [resetting, setResetting] = useState(false);
	const [resetError, setResetError] = useState<string | null>(null);

	useEffect(() => {
		let cancelled = false;
		let pushed = false;
		const off = window.claude.remote.onChanged((next) => {
			pushed = true;
			setState(next);
		});
		window.claude.remote
			.getState()
			.then((initial) => {
				if (!cancelled && !pushed) setState(initial);
			})
			.catch((err: unknown) => {
				if (!cancelled) setLoadError(errorText(err));
			});
		return () => {
			cancelled = true;
			off();
		};
	}, []);

	const setEnabled = useCallback(async (enabled: boolean) => {
		setToggling(true);
		setToggleError(null);
		try {
			setState(await window.claude.remote.setEnabled(enabled));
		} catch (err) {
			setToggleError(errorText(err));
		} finally {
			setToggling(false);
		}
	}, []);

	const resetPairing = useCallback(async (): Promise<boolean> => {
		setResetting(true);
		setResetError(null);
		try {
			setState(await window.claude.remote.resetPairing());
			return true;
		} catch (err) {
			setResetError(errorText(err));
			return false;
		} finally {
			setResetting(false);
		}
	}, []);

	const clearResetError = useCallback(() => setResetError(null), []);

	return {
		state,
		loadError,
		toggling,
		toggleError,
		setEnabled,
		resetting,
		resetError,
		resetPairing,
		clearResetError,
	};
}
