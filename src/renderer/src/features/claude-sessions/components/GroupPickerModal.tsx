import { useCallback, useEffect, useState } from "react";
import { useBackdropDismiss } from "../../../components/useBackdropDismiss";
import { T } from "../../../design/tokens";
import { WORKTREE_COLOR_MAP } from "../../../design/WorktreeChip";
import { ColorPicker, LabeledInput } from "../../../design/FormControls";
import {
	DEFAULT_WORKTREE_COLOR,
	type WorktreeColor,
} from "@shared/schemas/worktrees";
import type { SessionGroup } from "@shared/schemas/session_groups";

export interface NewGroupInput {
	name: string;
	color: WorktreeColor;
}

export function GroupPickerModal({
	open,
	groups,
	countLabel,
	onJoin,
	onCreate,
	onClose,
}: {
	open: boolean;
	groups: SessionGroup[];
	countLabel: (groupId: string) => string;
	onJoin: (groupId: string) => Promise<void>;
	onCreate: (input: NewGroupInput) => Promise<void>;
	onClose: () => void;
}) {
	const [name, setName] = useState("");
	const [color, setColor] = useState<WorktreeColor>(DEFAULT_WORKTREE_COLOR);
	const [busy, setBusy] = useState(false);
	const [error, setError] = useState<string | null>(null);

	useEffect(() => {
		if (!open) return;
		setName("");
		setColor(DEFAULT_WORKTREE_COLOR);
		setBusy(false);
		setError(null);
	}, [open]);

	useEffect(() => {
		if (!open) return;
		const handler = (e: KeyboardEvent) => {
			if (e.key === "Escape") {
				e.preventDefault();
				onClose();
			}
		};
		window.addEventListener("keydown", handler);
		return () => window.removeEventListener("keydown", handler);
	}, [open, onClose]);

	const handleJoin = useCallback(
		async (groupId: string) => {
			if (busy) return;
			setBusy(true);
			setError(null);
			try {
				await onJoin(groupId);
				onClose();
			} catch (err) {
				setError((err as Error).message || "Failed to add to group");
				setBusy(false);
			}
		},
		[busy, onJoin, onClose],
	);

	const canCreate = !busy && name.trim().length > 0;

	const handleCreate = useCallback(async () => {
		if (!canCreate) return;
		setBusy(true);
		setError(null);
		try {
			await onCreate({ name: name.trim(), color });
			onClose();
		} catch (err) {
			setError((err as Error).message || "Failed to create group");
			setBusy(false);
		}
	}, [canCreate, name, color, onCreate, onClose]);

	const backdropProps = useBackdropDismiss(onClose);

	if (!open) return null;

	return (
		<div className="modal-backdrop" {...backdropProps}>
			<div
				className="modal-card"
				role="dialog"
				aria-modal="true"
				aria-labelledby="add-to-group-title"
				style={{ width: "min(440px, calc(100vw - 32px))" }}
			>
				<h2 id="add-to-group-title" className="modal-title">
					Add to group
				</h2>

				{groups.length > 0 ? (
					<Section title="Existing groups">
						<div
							style={{
								display: "flex",
								flexDirection: "column",
								gap: 4,
							}}
						>
							{groups.map((g) => (
								<GroupRow
									key={g.id}
									group={g}
									countLabel={countLabel(g.id)}
									disabled={busy}
									onClick={() => void handleJoin(g.id)}
								/>
							))}
						</div>
					</Section>
				) : null}

				<Section
					title={groups.length > 0 ? "Or create a new group" : "New group"}
				>
					<div
						style={{
							display: "flex",
							flexDirection: "column",
							gap: 10,
						}}
					>
						<LabeledInput
							label="Name"
							value={name}
							onChange={setName}
							autoFocus
							disabled={busy}
							maxLength={60}
							mono={false}
							onEnter={handleCreate}
						/>
						<ColorPicker
							value={color}
							onChange={setColor}
							disabled={busy}
							label="Color"
						/>
					</div>
				</Section>

				{error ? <div className="modal-error">{error}</div> : null}

				<div className="modal-actions">
					<button className="btn" onClick={onClose} disabled={busy}>
						Cancel
					</button>
					<button
						className="btn btn-primary"
						disabled={!canCreate}
						onClick={() => void handleCreate()}
					>
						{busy ? "…" : "Create & add"}
					</button>
				</div>
			</div>
		</div>
	);
}

function Section({
	title,
	children,
}: {
	title: string;
	children: React.ReactNode;
}) {
	return (
		<div style={{ marginBottom: 16 }}>
			<div
				style={{
					fontSize: 10.5,
					fontWeight: 600,
					letterSpacing: 0.6,
					textTransform: "uppercase",
					color: T.textMute,
					marginBottom: 8,
				}}
			>
				{title}
			</div>
			{children}
		</div>
	);
}

function GroupRow({
	group,
	countLabel,
	disabled,
	onClick,
}: {
	group: SessionGroup;
	countLabel: string;
	disabled?: boolean;
	onClick: () => void;
}) {
	const [hover, setHover] = useState(false);
	const c = WORKTREE_COLOR_MAP[group.color];
	return (
		<button
			type="button"
			onClick={onClick}
			disabled={disabled}
			onMouseEnter={() => setHover(true)}
			onMouseLeave={() => setHover(false)}
			style={{
				appearance: "none",
				textAlign: "left",
				width: "100%",
				display: "flex",
				alignItems: "center",
				gap: 10,
				padding: "8px 10px",
				border: `0.5px solid ${hover ? T.accentBorder : T.border}`,
				borderRadius: 8,
				background: hover ? T.surfaceHi : T.surface,
				color: T.text,
				cursor: disabled ? "not-allowed" : "pointer",
				fontSize: 12.5,
				opacity: disabled ? 0.6 : 1,
				transition: "background 80ms ease, border-color 80ms ease",
				outline: "none",
			}}
		>
			<span
				aria-hidden
				style={{
					width: 8,
					height: 8,
					borderRadius: "50%",
					background: c.fg,
					flexShrink: 0,
				}}
			/>
			<span
				style={{
					fontWeight: 600,
					overflow: "hidden",
					textOverflow: "ellipsis",
					whiteSpace: "nowrap",
					minWidth: 0,
					flex: 1,
				}}
			>
				{group.name}
			</span>
			<span
				style={{
					fontSize: 11,
					color: T.textMute,
					flexShrink: 0,
				}}
			>
				{countLabel}
			</span>
		</button>
	);
}
