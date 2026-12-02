import {
	useEffect,
	useRef,
	useState,
	type PointerEvent as ReactPointerEvent,
} from "react";
import { useMatch } from "react-router-dom";
import type { TerminalInfo } from "@shared/schemas/terminals";
import { T } from "../../../design/tokens";
import { useSessionsStore } from "../stores/useSessionsStore";
import { useSettingsStore } from "../stores/useSettingsStore";
import {
	TERMINAL_DOT,
	type TerminalGroup,
	groupLabel,
	groupLastLine,
	groupTerminals,
	useTerminalsStore,
} from "../stores/useTerminalsStore";
import { useWorktreesStore } from "../stores/useWorktreesStore";
import { useInlineConfirm } from "../hooks/useInlineConfirm";
import { StatusDot } from "./SchedulerWidget";
import {
	CloseIcon,
	PlayIcon,
	StopIcon,
	TerminalModal,
} from "./TerminalModal";

const DEFAULT_VISIBLE_ROWS = 5;
const MIN_VISIBLE_ROWS = 3;
const ROW_HEIGHT = 28;
const ROW_GAP = 2;
const RESIZE_HANDLE_HEIGHT = 8;

function rowsHeight(rows: number): number {
	return rows * ROW_HEIGHT + Math.max(0, rows - 1) * ROW_GAP;
}

function clamp(value: number, min: number, max: number): number {
	return Math.min(max, Math.max(min, value));
}

const ELLIPSIS = {
	minWidth: 0,
	overflow: "hidden",
	textOverflow: "ellipsis",
	whiteSpace: "nowrap",
} as const;

const BARE_BUTTON = {
	appearance: "none",
	border: "none",
	background: "transparent",
	cursor: "pointer",
	font: "inherit",
} as const;

const ROW_ICON_BUTTON = {
	...BARE_BUTTON,
	display: "inline-flex",
	alignItems: "center",
	justifyContent: "center",
	width: 22,
	height: 22,
	borderRadius: 4,
	color: T.textMute,
	flexShrink: 0,
} as const;

function resolveTerminalCwd(
	activeSessionId: string | undefined,
): string | undefined {
	const session = activeSessionId
		? useSessionsStore.getState().sessions[activeSessionId]
		: undefined;
	if (!session) return useSettingsStore.getState().lastUsedWorkspace;
	const worktree = session.worktreeId
		? useWorktreesStore.getState().worktrees[session.worktreeId]
		: undefined;
	return worktree?.worktreePath ?? session.cwd;
}

export function TerminalsCard() {
	const activeSessionId = useMatch("/sessions/:id/*")?.params.id;
	const terminals = useTerminalsStore((s) => s.terminals);
	const openGroupId = useTerminalsStore((s) => s.openGroupId);
	const [frozenOrder, setFrozenOrder] = useState<string[] | null>(null);
	const pointerInList = useRef(false);
	const pendingActions = useRef(0);
	const sortedGroups = groupTerminals(terminals);
	const groups = frozenOrder
		? keepOrder(sortedGroups, frozenOrder)
		: sortedGroups;

	const releaseOrder = () => {
		if (!pointerInList.current && pendingActions.current === 0) {
			setFrozenOrder(null);
		}
	};

	const runRowAction = (action: Promise<void>) => {
		pendingActions.current += 1;
		void action.finally(() => {
			pendingActions.current -= 1;
			releaseOrder();
		});
	};

	useEffect(() => {
		const { refresh, setTerminals } = useTerminalsStore.getState();
		const off = window.claude.on("terminals:changed", (payload) =>
			setTerminals(payload as TerminalInfo[]),
		);
		void refresh();
		return off;
	}, []);

	const listEmpty = groups.length === 0;
	useEffect(() => {
		if (!listEmpty) return;
		pointerInList.current = false;
		setFrozenOrder(null);
	}, [listEmpty]);

	const openGroup = groups.find((g) => g.id === openGroupId);

	const persistedHeight = useSettingsStore((s) => s.terminalsListHeight);
	const [dragHeight, setDragHeight] = useState<number | null>(null);
	const dragRef = useRef<{ startY: number; startHeight: number } | null>(
		null,
	);
	const minHeight = rowsHeight(Math.min(MIN_VISIBLE_ROWS, groups.length));
	const contentHeight = rowsHeight(groups.length);
	const listHeight = clamp(
		dragHeight ?? persistedHeight ?? rowsHeight(DEFAULT_VISIBLE_ROWS),
		minHeight,
		contentHeight,
	);
	const resizable = contentHeight > minHeight;

	const onResizeStart = (e: ReactPointerEvent<HTMLDivElement>) => {
		e.preventDefault();
		dragRef.current = { startY: e.clientY, startHeight: listHeight };
		e.currentTarget.setPointerCapture(e.pointerId);
		document.body.style.userSelect = "none";
		document.body.style.cursor = "ns-resize";
	};
	const onResizeMove = (e: ReactPointerEvent<HTMLDivElement>) => {
		const drag = dragRef.current;
		if (!drag) return;
		setDragHeight(
			Math.round(
				clamp(
					drag.startHeight - (e.clientY - drag.startY),
					minHeight,
					contentHeight,
				),
			),
		);
	};
	const onResizeEnd = (e: ReactPointerEvent<HTMLDivElement>) => {
		if (!dragRef.current) return;
		dragRef.current = null;
		e.currentTarget.releasePointerCapture(e.pointerId);
		document.body.style.userSelect = "";
		document.body.style.cursor = "";
		if (dragHeight !== null) {
			useSettingsStore.getState().setTerminalsListHeight(dragHeight);
		}
		setDragHeight(null);
	};

	return (
		<>
			<div
				style={{
					display: "flex",
					flexDirection: "column",
					gap: ROW_GAP,
					position: "relative",
				}}
			>
				{resizable ? (
					<div
						role="separator"
						aria-orientation="horizontal"
						aria-label="Resize terminals list"
						onPointerDown={onResizeStart}
						onPointerMove={onResizeMove}
						onPointerUp={onResizeEnd}
						onPointerCancel={onResizeEnd}
						style={{
							position: "absolute",
							top: -6,
							left: 0,
							right: 0,
							height: RESIZE_HANDLE_HEIGHT,
							cursor: "ns-resize",
							touchAction: "none",
							zIndex: 1,
						}}
					/>
				) : null}
				<div
					style={{
						display: "flex",
						alignItems: "center",
						gap: 8,
						height: 30,
						padding: "0 6px 0 12px",
						fontSize: 13,
						fontWeight: 500,
						color: T.textDim,
					}}
				>
					<span
						style={{
							display: "inline-flex",
							justifyContent: "center",
							width: 14,
							color: T.textMute,
							flexShrink: 0,
						}}
					>
						<TerminalIcon />
					</span>
					<span style={{ flexShrink: 0 }}>Terminals</span>
					{groups.length > 0 ? (
						<span
							style={{
								color: T.textFaint,
								fontSize: 11,
								fontFamily: T.mono,
							}}
						>
							{groups.length}
						</span>
					) : null}
					<button
						type="button"
						className="gc-bare-icon-btn"
						aria-label="Add terminal"
						onClick={() =>
							void useTerminalsStore
								.getState()
								.add(resolveTerminalCwd(activeSessionId))
						}
						style={{
							...BARE_BUTTON,
							marginLeft: "auto",
							display: "inline-flex",
							alignItems: "center",
							justifyContent: "center",
							width: 24,
							height: 24,
							borderRadius: 6,
							flexShrink: 0,
						}}
					>
						<svg
							width="13"
							height="13"
							viewBox="0 0 14 14"
							fill="none"
							aria-hidden
						>
							<path
								d="M7 3v8M3 7h8"
								stroke="currentColor"
								strokeWidth="1.6"
								strokeLinecap="round"
							/>
						</svg>
					</button>
				</div>
				{groups.length > 0 ? (
					<div
						onMouseEnter={() => {
							pointerInList.current = true;
							setFrozenOrder((order) => order ?? groups.map((g) => g.id));
						}}
						onMouseLeave={() => {
							pointerInList.current = false;
							releaseOrder();
						}}
						style={{
							display: "flex",
							flexDirection: "column",
							gap: ROW_GAP,
							maxHeight: listHeight,
							overflowY: "auto",
						}}
					>
						{groups.map((group) => (
							<TerminalRow
								key={group.id}
								group={group}
								active={group.id === openGroupId}
								onAction={runRowAction}
							/>
						))}
					</div>
				) : null}
			</div>
			{openGroup ? <TerminalModal group={openGroup} /> : null}
		</>
	);
}

function keepOrder(groups: TerminalGroup[], order: string[]): TerminalGroup[] {
	const rank = (group: TerminalGroup) => {
		const index = order.indexOf(group.id);
		return index === -1 ? order.length : index;
	};
	return [...groups].sort((a, b) => rank(a) - rank(b));
}

function TerminalRow({
	group,
	active,
	onAction,
}: {
	group: TerminalGroup;
	active: boolean;
	onAction: (action: Promise<void>) => void;
}) {
	const [hovered, setHovered] = useState(false);
	const label = groupLabel(group);
	const canStop = group.terminals.some((t) => t.status === "running");
	const canStart = group.terminals.some(
		(t) => t.status === "idle" && Boolean(t.lastCommand),
	);
	const kill = useInlineConfirm(
		() => void useTerminalsStore.getState().killGroup(group.id),
		group.terminals.some((t) => t.status !== "crashed"),
	);
	return (
		<div
			className="gc-bare-row gc-bare-row-sub"
			data-active={active}
			onMouseEnter={() => setHovered(true)}
			onMouseLeave={() => {
				setHovered(false);
				kill.reset();
			}}
			style={{
				display: "flex",
				alignItems: "center",
				height: ROW_HEIGHT,
				flexShrink: 0,
			}}
		>
			<button
				type="button"
				onClick={() => useTerminalsStore.getState().open(group.id)}
				style={{
					...BARE_BUTTON,
					display: "flex",
					alignItems: "center",
					gap: 8,
					flex: 1,
					minWidth: 0,
					height: "100%",
					padding: "0 4px 0 12px",
					textAlign: "left",
					fontSize: 12,
					color: "inherit",
				}}
			>
				<span
					style={{
						display: "inline-flex",
						alignItems: "center",
						justifyContent: "center",
						gap: 3,
						minWidth: 14,
						flexShrink: 0,
					}}
				>
					{group.terminals.map((terminal) => (
						<StatusDot key={terminal.id} color={TERMINAL_DOT[terminal.status]} />
					))}
				</span>
				<span
					style={{
						...ELLIPSIS,
						color: active ? T.text : T.textDim,
						flexShrink: 0,
						maxWidth: "45%",
					}}
				>
					{label}
				</span>
				<span style={{ ...ELLIPSIS, flex: 1 }}>{groupLastLine(group)}</span>
			</button>
			{!kill.confirming && canStart ? (
				<button
					type="button"
					className="terminal-row-control"
					aria-label={`Start terminal ${label}`}
					onClick={() =>
						onAction(useTerminalsStore.getState().rerunGroup(group.id))
					}
					style={{ ...ROW_ICON_BUTTON, opacity: hovered ? 1 : 0 }}
				>
					<PlayIcon />
				</button>
			) : null}
			{!kill.confirming && canStop ? (
				<button
					type="button"
					className="terminal-row-control"
					aria-label={`Stop terminal ${label}`}
					onClick={(e) => {
						const store = useTerminalsStore.getState();
						onAction(
							e.detail >= 2
								? store.restartGroup(group.id)
								: store.stopGroup(group.id),
						);
					}}
					style={{ ...ROW_ICON_BUTTON, opacity: hovered ? 1 : 0 }}
				>
					<StopIcon />
				</button>
			) : null}
			{kill.confirming ? (
				<button
					type="button"
					aria-label={`Confirm delete terminal ${label}`}
					onClick={kill.click}
					style={{
						...BARE_BUTTON,
						display: "inline-flex",
						alignItems: "center",
						height: 20,
						padding: "0 8px",
						marginRight: 6,
						borderRadius: 5,
						border: `0.5px solid ${T.dangerBorder}`,
						background: T.dangerSoft,
						color: T.danger,
						fontSize: 11,
						fontWeight: 500,
						flexShrink: 0,
					}}
				>
					Delete?
				</button>
			) : (
				<button
					type="button"
					className="terminal-row-control"
					aria-label={`Delete terminal ${label}`}
					onClick={kill.click}
					style={{
						...ROW_ICON_BUTTON,
						marginRight: 7,
						opacity: hovered ? 1 : 0,
					}}
				>
					<CloseIcon />
				</button>
			)}
		</div>
	);
}

function TerminalIcon() {
	return (
		<svg width="14" height="14" viewBox="0 0 14 14" fill="none" aria-hidden>
			<rect
				x="1.6"
				y="2.6"
				width="10.8"
				height="8.8"
				rx="1.8"
				stroke="currentColor"
				strokeWidth="1.2"
			/>
			<path
				d="M4.2 5.6l1.8 1.5-1.8 1.5M7.4 8.7h2.4"
				stroke="currentColor"
				strokeWidth="1.2"
				strokeLinecap="round"
				strokeLinejoin="round"
			/>
		</svg>
	);
}
