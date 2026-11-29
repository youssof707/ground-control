import { useEffect, useRef, useState } from "react";
import type { RemotePairing, RemoteState } from "@shared/remote";
import { ConfirmModal } from "../../components/ConfirmModal";
import { Switch } from "../../design/Switch";
import { T } from "../../design/tokens";
import { Section } from "../claude-sessions/components/SettingsSection";
import { useRemoteAccess } from "./useRemoteAccess";

const COPIED_MS = 1500;
const QR_SIZE = 180;

type CopyState = "idle" | "copied" | "failed";

function tint(tone: string, percent: number): string {
	return `color-mix(in oklab, ${tone} ${percent}%, transparent)`;
}

export function RemoteAccessPanel() {
	const remote = useRemoteAccess();
	const { state } = remote;
	const [confirmingReset, setConfirmingReset] = useState(false);

	const closeReset = () => {
		setConfirmingReset(false);
		remote.clearResetError();
	};

	const confirmReset = async () => {
		if (remote.resetting) return;
		if (await remote.resetPairing()) setConfirmingReset(false);
	};

	useEffect(() => {
		if (!confirmingReset) return;
		const handler = (e: KeyboardEvent) => {
			if (e.key !== "Escape") return;
			e.stopImmediatePropagation();
			setConfirmingReset(false);
			remote.clearResetError();
		};
		window.addEventListener("keydown", handler, { capture: true });
		return () => window.removeEventListener("keydown", handler, { capture: true });
	}, [confirmingReset, remote.clearResetError]);

	return (
		<>
			<Section title="Remote access">
				<div style={{ display: "flex", alignItems: "flex-start", gap: 12 }}>
					<div style={{ minWidth: 0, flex: 1 }}>
						<div style={{ fontSize: 13, fontWeight: 600, color: T.text }}>
							Allow remote control
						</div>
						<div
							style={{
								marginTop: 4,
								fontSize: 12,
								lineHeight: 1.5,
								color: T.textMute,
							}}
						>
							Control Ground Control from the iOS app over Tailscale.
						</div>
					</div>
					<Switch
						label="Allow remote control"
						checked={state?.enabled ?? false}
						disabled={!state || remote.toggling}
						onChange={(next) => void remote.setEnabled(next)}
					/>
				</div>
				<StatusLine state={state} loadError={remote.loadError} />
				{remote.toggleError ? (
					<div
						role="alert"
						style={{
							marginTop: 6,
							fontSize: 11.5,
							lineHeight: 1.45,
							color: T.danger,
						}}
					>
						{remote.toggleError}
					</div>
				) : null}
			</Section>

			{state?.pairing ? (
				<PairingSection
					pairing={state.pairing}
					onReset={() => setConfirmingReset(true)}
				/>
			) : null}

			<ConfirmModal
				open={confirmingReset}
				title="Reset pairing?"
				message="Paired devices will be disconnected and must scan the new code."
				confirmLabel="Reset pairing"
				destructive
				busy={remote.resetting}
				error={remote.resetError}
				onConfirm={() => void confirmReset()}
				onCancel={closeReset}
			/>
		</>
	);
}

function statusView(
	state: RemoteState | null,
	loadError: string | null,
): { tone: string; text: React.ReactNode } {
	if (!state) {
		return loadError
			? { tone: T.danger, text: loadError }
			: { tone: T.textFaint, text: "Loading…" };
	}
	switch (state.status) {
		case "off":
			return { tone: T.textMute, text: "Off" };
		case "waiting":
			return {
				tone: T.warn,
				text: "Waiting for Tailscale — open Tailscale on this Mac and sign in",
			};
		case "listening":
			return {
				tone: T.ok,
				text: (
					<>
						Listening on{" "}
						<span style={{ fontFamily: T.mono, fontSize: 11.5, color: T.text }}>
							{state.tailnetIp ?? "—"}:{state.port}
						</span>
					</>
				),
			};
		case "error":
			return { tone: T.danger, text: state.error ?? "Remote access failed to start" };
	}
}

function StatusLine({
	state,
	loadError,
}: {
	state: RemoteState | null;
	loadError: string | null;
}) {
	const { tone, text } = statusView(state, loadError);
	return (
		<div
			role="status"
			style={{
				display: "flex",
				alignItems: "flex-start",
				gap: 8,
				marginTop: 12,
				fontSize: 12,
				lineHeight: "18px",
				color: tone === T.danger ? T.danger : T.textDim,
			}}
		>
			<span
				aria-hidden
				style={{
					display: "flex",
					alignItems: "center",
					justifyContent: "center",
					width: 12,
					height: 18,
					flexShrink: 0,
				}}
			>
				<span
					style={{
						width: 6,
						height: 6,
						borderRadius: "50%",
						background: tone,
						boxShadow: `0 0 0 3px ${tint(tone, 16)}`,
					}}
				/>
			</span>
			<span style={{ minWidth: 0, overflowWrap: "anywhere" }}>{text}</span>
		</div>
	);
}

function PairingSection({
	pairing,
	onReset,
}: {
	pairing: RemotePairing;
	onReset: () => void;
}) {
	const [copy, setCopy] = useState<CopyState>("idle");
	const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

	useEffect(
		() => () => {
			if (timer.current) clearTimeout(timer.current);
		},
		[],
	);

	const onCopy = async () => {
		let next: CopyState = "copied";
		try {
			await navigator.clipboard.writeText(pairing.url);
		} catch {
			next = "failed";
		}
		setCopy(next);
		if (timer.current) clearTimeout(timer.current);
		timer.current = setTimeout(() => setCopy("idle"), COPIED_MS);
	};

	return (
		<Section title="Pair your iPhone">
			<div style={{ display: "flex", alignItems: "flex-start", gap: 16 }}>
				<div
					style={{
						flexShrink: 0,
						padding: 10,
						borderRadius: 10,
						background: "#fff",
						lineHeight: 0,
					}}
				>
					<img
						src={pairing.qrDataUrl}
						alt="Pairing QR code"
						width={QR_SIZE}
						height={QR_SIZE}
						draggable={false}
						style={{ display: "block", imageRendering: "pixelated" }}
					/>
				</div>
				<div
					style={{
						minWidth: 0,
						flex: 1,
						display: "flex",
						flexDirection: "column",
						gap: 12,
					}}
				>
					<div style={{ fontSize: 12, lineHeight: 1.5, color: T.textMute }}>
						Open Ground Control on your iPhone and scan this code. Both devices
						must be signed in to the same tailnet.
					</div>
					<div style={{ display: "flex", flexWrap: "wrap", gap: 8 }}>
						<button
							type="button"
							className="btn"
							onClick={() => void onCopy()}
							style={{ minWidth: 148 }}
						>
							{copy === "copied"
								? "Copied"
								: copy === "failed"
									? "Couldn't copy"
									: "Copy pairing link"}
						</button>
						<button
							type="button"
							className="btn btn-destructive"
							onClick={onReset}
						>
							Reset pairing
						</button>
					</div>
				</div>
			</div>
		</Section>
	);
}
