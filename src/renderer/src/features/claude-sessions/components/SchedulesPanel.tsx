import { useEffect, useMemo, useRef, useState } from "react";
import type { Schedule, ScheduleGroup } from "@shared/schemas/schedules";
import { scheduleSections } from "@shared/scheduleGroups";
import { T } from "../../../design/tokens";
import { WORKTREE_COLOR_MAP } from "../../../design/WorktreeChip";
import { placeSchedule } from "../lib/schedulePlacement";
import { useSchedulesStore } from "../stores/useSchedulesStore";
import { useScheduleControls } from "../hooks/useScheduleControls";
import { formatMessageTime } from "../lib/messageTime";
import { formatScheduleKind } from "../lib/scheduleFormat";
import { StatusDot } from "./SchedulerWidget";
import { Switch } from "../../../design/Switch";
import { promptPreview } from "./ShortcutForm";

export function scheduleLabel(s: Schedule): string {
	return s.title.trim() || promptPreview(s.prompt) || "Untitled scheduled job";
}

type DropTarget = { groupId: string | null; index: number };

export function SchedulesPanel({
	now,
	onEdit,
	onOpenSession,
	onAddToGroup,
	onEditGroup,
	onError,
}: {
	now: number;
	onEdit: (schedule: Schedule) => void;
	onOpenSession: (sessionId: string) => void;
	onAddToGroup: (schedule: Schedule) => void;
	onEditGroup: (groupId: string) => void;
	onError: (message: string) => void;
}) {
	const byId = useSchedulesStore((s) => s.byId);
	const groups = useSchedulesStore((s) => s.groups);
	const sections = useMemo(
		() => scheduleSections(Object.values(byId), groups),
		[byId, groups],
	);
	const [dragId, setDragId] = useState<string | null>(null);
	const [drop, setDrop] = useState<DropTarget | null>(null);

	if (Object.keys(byId).length === 0) {
		return (
			<div
				style={{
					padding: "28px 0",
					textAlign: "center",
					fontSize: 12.5,
					color: T.textMute,
				}}
			>
				No scheduled jobs yet.
			</div>
		);
	}

	const report = (err: unknown) =>
		onError(err instanceof Error ? err.message : String(err));

	const target = (groupId: string | null, index: number) => (e: React.DragEvent) => {
		if (!dragId) return;
		e.preventDefault();
		e.stopPropagation();
		e.dataTransfer.dropEffect = "move";
		if (drop?.groupId !== groupId || drop.index !== index) {
			setDrop({ groupId, index });
		}
	};

	const rowTarget =
		(groupId: string | null, index: number) => (e: React.DragEvent) => {
			const rect = e.currentTarget.getBoundingClientRect();
			const after = e.clientY > rect.top + rect.height / 2;
			target(groupId, after ? index + 1 : index)(e);
		};

	const endDrag = () => {
		setDragId(null);
		setDrop(null);
	};

	const commit = (e: React.DragEvent) => {
		e.preventDefault();
		e.stopPropagation();
		const id = dragId;
		const at = drop;
		endDrag();
		if (!id || !at) return;
		placeSchedule(id, at.groupId, at.index).catch(report);
	};

	const toggleGroup = (group: ScheduleGroup) => {
		const collapsed = !group.collapsed;
		useSchedulesStore.getState().upsertGroup({ ...group, collapsed });
		window.claude
			.setScheduleGroupCollapsed(group.id, collapsed)
			.catch(report);
	};

	const hasGroups = sections.some((s) => s.group);

	return (
		<div
			onDragOver={(e) => {
				if (dragId) e.preventDefault();
			}}
			onDrop={commit}
			style={{ display: "flex", flexDirection: "column", gap: 8 }}
		>
			{sections.map((section) => {
				const groupId = section.group?.id ?? null;
				const list = section.schedules;
				const collapsed = section.group?.collapsed ?? false;
				const lineAt = drop?.groupId === groupId ? drop.index : null;
				if (!section.group && list.length === 0) {
					return dragId && hasGroups ? (
						<UngroupDropZone
							key="ungrouped"
							active={lineAt !== null}
							onDragOver={target(null, 0)}
							onDrop={commit}
						/>
					) : null;
				}
				return (
					<div
						key={groupId ?? "ungrouped"}
						style={{ display: "flex", flexDirection: "column", gap: 8 }}
					>
						{section.group ? (
							<ScheduleGroupHeader
								group={section.group}
								count={list.length}
								dropActive={collapsed && lineAt !== null}
								onToggle={() => section.group && toggleGroup(section.group)}
								onEdit={() => section.group && onEditGroup(section.group.id)}
								onDragOver={target(groupId, collapsed ? list.length : 0)}
								onDrop={commit}
							/>
						) : null}
						{collapsed
							? null
							: list.map((s, index) => (
								<ScheduleRow
									key={s.id}
									schedule={s}
									now={now}
									dragging={dragId === s.id}
									dropLine={
										lineAt === index
											? "before"
											: lineAt === list.length && index === list.length - 1
												? "after"
												: null
									}
									onDragStart={() => setDragId(s.id)}
									onDragEnd={endDrag}
									onDragOver={rowTarget(groupId, index)}
									onDrop={commit}
									onEdit={() => onEdit(s)}
									onAddToGroup={() => onAddToGroup(s)}
									onRemoveFromGroup={
										section.group
											? () => placeSchedule(s.id, null).catch(report)
											: undefined
									}
									onOpenSession={onOpenSession}
								/>
							))}
					</div>
				);
			})}
		</div>
	);
}

function UngroupDropZone({
	active,
	onDragOver,
	onDrop,
}: {
	active: boolean;
	onDragOver: (e: React.DragEvent) => void;
	onDrop: (e: React.DragEvent) => void;
}) {
	return (
		<div
			onDragOver={onDragOver}
			onDrop={onDrop}
			style={{
				padding: "10px 12px",
				border: `1px dashed ${active ? T.accent : T.border}`,
				borderRadius: 8,
				background: active ? T.accentSoft : "transparent",
				color: active ? T.text : T.textMute,
				fontSize: 12,
				textAlign: "center",
				transition: "background 80ms ease, border-color 80ms ease",
			}}
		>
			Drop here to remove from group
		</div>
	);
}

function ScheduleGroupHeader({
	group,
	count,
	dropActive,
	onToggle,
	onEdit,
	onDragOver,
	onDrop,
}: {
	group: ScheduleGroup;
	count: number;
	dropActive: boolean;
	onToggle: () => void;
	onEdit: () => void;
	onDragOver: (e: React.DragEvent) => void;
	onDrop: (e: React.DragEvent) => void;
}) {
	const [menuPos, setMenuPos] = useState<{ x: number; y: number } | null>(
		null,
	);
	return (
		<>
			<button
				type="button"
				onClick={onToggle}
				onContextMenu={(e) => {
					e.preventDefault();
					setMenuPos({ x: e.clientX, y: e.clientY });
				}}
				onDragOver={onDragOver}
				onDrop={onDrop}
				aria-expanded={!group.collapsed}
				style={{
					appearance: "none",
					display: "flex",
					alignItems: "center",
					gap: 7,
					marginTop: 6,
					padding: "4px 4px",
					border: "none",
					borderRadius: 6,
					background: dropActive ? T.accentSoft : "transparent",
					cursor: "pointer",
					textAlign: "left",
					outline: "none",
					transition: "background 80ms ease",
				}}
			>
				<svg
					width="8"
					height="8"
					viewBox="0 0 8 8"
					fill="none"
					aria-hidden
					style={{
						flexShrink: 0,
						color: T.textFaint,
						transform: group.collapsed ? "rotate(0deg)" : "rotate(90deg)",
						transition: "transform 120ms ease",
					}}
				>
					<path
						d="M2.5 1.5L6 4L2.5 6.5"
						stroke="currentColor"
						strokeWidth="1.4"
						strokeLinecap="round"
						strokeLinejoin="round"
					/>
				</svg>
				<span
					style={{
						fontSize: 10.5,
						fontWeight: 600,
						letterSpacing: 0.7,
						textTransform: "uppercase",
						color: `color-mix(in oklab, ${WORKTREE_COLOR_MAP[group.color].fg} 60%, ${T.textMute})`,
						overflow: "hidden",
						textOverflow: "ellipsis",
						whiteSpace: "nowrap",
						minWidth: 0,
					}}
				>
					{group.name}
				</span>
				<span style={{ fontSize: 11, color: T.textFaint, flexShrink: 0 }}>
					{count}
				</span>
			</button>
			{menuPos ? (
				<GroupHeaderMenu
					x={menuPos.x}
					y={menuPos.y}
					onClose={() => setMenuPos(null)}
					onEdit={() => {
						setMenuPos(null);
						onEdit();
					}}
				/>
			) : null}
		</>
	);
}

function GroupHeaderMenu({
	x,
	y,
	onClose,
	onEdit,
}: {
	x: number;
	y: number;
	onClose: () => void;
	onEdit: () => void;
}) {
	const ref = useRef<HTMLDivElement | null>(null);
	useEffect(() => {
		const onDown = (e: MouseEvent) => {
			if (ref.current && !ref.current.contains(e.target as Node)) onClose();
		};
		document.addEventListener("mousedown", onDown);
		return () => document.removeEventListener("mousedown", onDown);
	}, [onClose]);
	return (
		<div
			ref={ref}
			role="menu"
			style={{
				position: "fixed",
				top: y,
				left: x,
				minWidth: 160,
				background: T.surfaceHi,
				border: `0.5px solid ${T.border}`,
				borderRadius: 8,
				padding: 4,
				zIndex: 1000,
				boxShadow: "0 8px 24px rgba(0,0,0,0.18)",
			}}
		>
			<ScheduleMenuItem label="Edit…" onClick={onEdit} />
		</div>
	);
}

function DragHandle({
	onDragStart,
	onDragEnd,
}: {
	onDragStart: () => void;
	onDragEnd: () => void;
}) {
	const startTimer = useRef<number | null>(null);
	const cancelStart = () => {
		if (startTimer.current === null) return;
		window.clearTimeout(startTimer.current);
		startTimer.current = null;
	};
	useEffect(() => cancelStart, []);
	return (
		<span
			draggable
			role="button"
			aria-label="Drag to reorder"
			onClick={(e) => e.stopPropagation()}
			onDragStart={(e) => {
				e.stopPropagation();
				e.dataTransfer.effectAllowed = "move";
				e.dataTransfer.setData("text/plain", "schedule");
				const row = e.currentTarget.closest("[data-schedule-row]");
				if (row instanceof HTMLElement) {
					const rect = row.getBoundingClientRect();
					e.dataTransfer.setDragImage(
						row,
						e.clientX - rect.left,
						e.clientY - rect.top,
					);
				}
				cancelStart();
				startTimer.current = window.setTimeout(() => {
					startTimer.current = null;
					onDragStart();
				}, 0);
			}}
			onDragEnd={() => {
				cancelStart();
				onDragEnd();
			}}
			style={{
				display: "inline-flex",
				alignItems: "center",
				justifyContent: "center",
				alignSelf: "stretch",
				width: 14,
				flexShrink: 0,
				color: T.textFaint,
				cursor: "grab",
			}}
		>
			<svg width="8" height="12" viewBox="0 0 8 12" fill="currentColor" aria-hidden>
				<circle cx="2" cy="2" r="1.1" />
				<circle cx="6" cy="2" r="1.1" />
				<circle cx="2" cy="6" r="1.1" />
				<circle cx="6" cy="6" r="1.1" />
				<circle cx="2" cy="10" r="1.1" />
				<circle cx="6" cy="10" r="1.1" />
			</svg>
		</span>
	);
}

function ScheduleRow({
	schedule,
	now,
	dragging,
	dropLine,
	onDragStart,
	onDragEnd,
	onDragOver,
	onDrop,
	onEdit,
	onAddToGroup,
	onRemoveFromGroup,
	onOpenSession,
}: {
	schedule: Schedule;
	now: number;
	dragging: boolean;
	dropLine: "before" | "after" | null;
	onDragStart: () => void;
	onDragEnd: () => void;
	onDragOver: (e: React.DragEvent) => void;
	onDrop: (e: React.DragEvent) => void;
	onEdit: () => void;
	onAddToGroup: () => void;
	onRemoveFromGroup?: () => void;
	onOpenSession: (sessionId: string) => void;
}) {
	const [hover, setHover] = useState(false);
	const {
		error,
		lastSession,
		running,
		stopping,
		canStop,
		setEnabled,
		runNow,
		stopRun,
		remove,
		clearStatus,
	} = useScheduleControls(schedule);
	const targetId = lastSession?.id;
	const open = targetId ? () => onOpenSession(targetId) : undefined;
	const stop = (e: React.SyntheticEvent) => e.stopPropagation();
	const shownError = error ?? schedule.lastError;
	const skippedRecently =
		schedule.lastSkippedAt !== undefined &&
		schedule.lastSkippedAt > (schedule.lastFiredAt ?? 0);

	return (
		<div
			data-schedule-row
			role={open ? "button" : undefined}
			tabIndex={open ? 0 : undefined}
			onClick={open}
			onDragOver={onDragOver}
			onDrop={onDrop}
			onKeyDown={(e) => {
				if (open && (e.key === "Enter" || e.key === " ")) {
					e.preventDefault();
					open();
				}
			}}
			onMouseEnter={() => setHover(true)}
			onMouseLeave={() => setHover(false)}
			style={{
				position: "relative",
				textAlign: "left",
				width: "100%",
				boxSizing: "border-box",
				display: "flex",
				alignItems: "center",
				gap: 10,
				padding: "8px 8px 8px 4px",
				border: `0.5px solid ${T.border}`,
				borderRadius: 8,
				background: hover && open ? "oklch(0.23 0.0075 60)" : T.surface,
				color: T.text,
				cursor: open ? "pointer" : "default",
				fontSize: 12.5,
				transition: "background 80ms ease",
				outline: "none",
				opacity: dragging ? 0.4 : schedule.enabled ? 1 : 0.7,
			}}
		>
			{dropLine ? <DropLine edge={dropLine} /> : null}
			<DragHandle onDragStart={onDragStart} onDragEnd={onDragEnd} />
			<span
				style={{
					display: "inline-flex",
					marginLeft: -6,
					width: 12,
					justifyContent: "center",
					flexShrink: 0,
				}}
			>
				{schedule.status ? (
					<StatusDot color={schedule.status.color} pulse={running} />
				) : (
					<span
						aria-hidden
						style={{
							width: 6,
							height: 6,
							borderRadius: "50%",
							background: T.textFaint,
						}}
					/>
				)}
			</span>
			<div
				style={{
					flex: 1,
					minWidth: 0,
					display: "flex",
					flexDirection: "column",
					gap: 3,
				}}
			>
				<div
					style={{
						display: "flex",
						alignItems: "baseline",
						gap: 8,
						minWidth: 0,
					}}
				>
					<span
						style={{
							fontWeight: 600,
							overflow: "hidden",
							textOverflow: "ellipsis",
							whiteSpace: "nowrap",
							minWidth: 0,
						}}
					>
						{scheduleLabel(schedule)}
					</span>
					<span
						style={{
							fontSize: 11,
							color: T.textFaint,
							whiteSpace: "nowrap",
							flexShrink: 0,
						}}
					>
						{formatScheduleKind(schedule.kind, now)}
					</span>
				</div>
				<span
					style={{
						fontSize: 11,
						color: shownError ? T.danger : T.textDim,
						overflow: "hidden",
						textOverflow: "ellipsis",
						whiteSpace: "nowrap",
					}}
				>
					{shownError ??
						(running
							? "Running…"
							: (schedule.status?.line ?? "No status yet"))}
				</span>
				{schedule.lastFiredAt || schedule.lastSkippedAt ? (
					<span style={{ fontSize: 11, color: T.textFaint }}>
						{schedule.lastFiredAt
							? `Last run ${formatMessageTime(schedule.lastFiredAt)}`
							: "Not run yet"}
						{skippedRecently
							? ` · skipped ${formatMessageTime(schedule.lastSkippedAt ?? 0)} (${
								schedule.lastSkipReason === "usageLimit"
									? "usage limit"
									: "still running"
							})`
							: ""}
					</span>
				) : null}
			</div>
			<div
				onClick={stop}
				onKeyDown={stop}
				style={{ display: "flex", alignItems: "center", gap: 6, flexShrink: 0 }}
			>
				<Switch
					label={schedule.enabled ? "Turn scheduled job off" : "Turn scheduled job on"}
					checked={schedule.enabled}
					onChange={(next) => void setEnabled(next)}
				/>
				<ScheduleMenu
					running={running}
					stopping={stopping}
					onRunNow={() => void runNow()}
					onStop={canStop ? () => void stopRun() : undefined}
					onEdit={onEdit}
					onAddToGroup={onRemoveFromGroup ? undefined : onAddToGroup}
					onRemoveFromGroup={onRemoveFromGroup}
					hasStatus={!!schedule.status}
					onClearStatus={() => void clearStatus()}
					onDelete={() => void remove()}
				/>
			</div>
		</div>
	);
}

function DropLine({ edge }: { edge: "before" | "after" }) {
	return (
		<span
			aria-hidden
			style={{
				position: "absolute",
				left: 0,
				right: 0,
				height: 2,
				borderRadius: 1,
				background: T.accent,
				pointerEvents: "none",
				...(edge === "before" ? { top: -5 } : { bottom: -5 }),
			}}
		/>
	);
}

function ScheduleMenu({
	running,
	stopping,
	onRunNow,
	onStop,
	onEdit,
	onAddToGroup,
	onRemoveFromGroup,
	hasStatus,
	onClearStatus,
	onDelete,
}: {
	running: boolean;
	stopping: boolean;
	onRunNow: () => void;
	onStop?: () => void;
	onEdit: () => void;
	onAddToGroup?: () => void;
	onRemoveFromGroup?: () => void;
	hasStatus: boolean;
	onClearStatus: () => void;
	onDelete: () => void;
}) {
	const [anchor, setAnchor] = useState<{ top: number; left: number } | null>(
		null,
	);
	const [confirmingDelete, setConfirmingDelete] = useState(false);
	const ref = useRef<HTMLDivElement>(null);
	const btnRef = useRef<HTMLButtonElement>(null);

	const close = () => {
		setAnchor(null);
		setConfirmingDelete(false);
	};

	const toggle = () => {
		if (anchor) {
			close();
			return;
		}
		const rect = btnRef.current?.getBoundingClientRect();
		if (!rect) return;
		setAnchor({ top: rect.bottom + 4, left: rect.right });
	};

	useEffect(() => {
		if (!anchor) return;
		const onDocClick = (e: MouseEvent) => {
			if (ref.current && !ref.current.contains(e.target as Node)) close();
		};
		const onViewportChange = () => close();
		document.addEventListener("mousedown", onDocClick);
		window.addEventListener("scroll", onViewportChange, true);
		window.addEventListener("resize", onViewportChange);
		return () => {
			document.removeEventListener("mousedown", onDocClick);
			window.removeEventListener("scroll", onViewportChange, true);
			window.removeEventListener("resize", onViewportChange);
		};
	}, [anchor]);

	const pick = (fn: () => void) => () => {
		close();
		fn();
	};

	return (
		<div ref={ref} style={{ display: "inline-flex" }}>
			<button
				ref={btnRef}
				type="button"
				onClick={toggle}
				aria-haspopup="menu"
				aria-expanded={anchor !== null}
				aria-label="Scheduled job actions"
				style={{
					display: "inline-flex",
					alignItems: "center",
					justifyContent: "center",
					width: 24,
					height: 24,
					border: "none",
					background: anchor ? T.surfaceHi : "transparent",
					color: anchor ? T.text : T.textFaint,
					cursor: "pointer",
					borderRadius: 4,
					padding: 0,
				}}
			>
				<svg
					width="14"
					height="14"
					viewBox="0 0 14 14"
					fill="currentColor"
					aria-hidden
				>
					<circle cx="7" cy="3" r="1.3" />
					<circle cx="7" cy="7" r="1.3" />
					<circle cx="7" cy="11" r="1.3" />
				</svg>
			</button>
			{anchor ? (
				<div
					role="menu"
					style={{
						position: "fixed",
						top: anchor.top,
						left: anchor.left,
						transform: "translateX(-100%)",
						minWidth: 160,
						background: T.surfaceHi,
						border: `0.5px solid ${T.border}`,
						borderRadius: 8,
						padding: 4,
						zIndex: 1000,
						boxShadow: "0 8px 24px rgba(0,0,0,0.18)",
					}}
				>
					{onStop ? (
						<ScheduleMenuItem
							label={stopping ? "Stopping…" : "Stop"}
							danger
							disabled={stopping}
							onClick={pick(onStop)}
						/>
					) : (
						<ScheduleMenuItem
							label={running ? "Starting…" : "Run now"}
							disabled={running}
							onClick={pick(onRunNow)}
						/>
					)}
					<ScheduleMenuItem label="Edit" onClick={pick(onEdit)} />
					{onRemoveFromGroup ? (
						<ScheduleMenuItem
							label="Remove from group"
							onClick={pick(onRemoveFromGroup)}
						/>
					) : null}
					{onAddToGroup ? (
						<ScheduleMenuItem
							label="Add to group"
							onClick={pick(onAddToGroup)}
						/>
					) : null}
					{hasStatus ? (
						<ScheduleMenuItem
							label="Clear status"
							onClick={pick(onClearStatus)}
						/>
					) : null}
					<ScheduleMenuItem
						label={confirmingDelete ? "Confirm delete" : "Delete"}
						danger
						onClick={
							confirmingDelete
								? pick(onDelete)
								: () => setConfirmingDelete(true)
						}
					/>
				</div>
			) : null}
		</div>
	);
}

function ScheduleMenuItem({
	label,
	danger,
	disabled,
	onClick,
}: {
	label: string;
	danger?: boolean;
	disabled?: boolean;
	onClick: () => void;
}) {
	const [hover, setHover] = useState(false);
	return (
		<button
			type="button"
			role="menuitem"
			disabled={disabled}
			onClick={onClick}
			onMouseEnter={() => setHover(true)}
			onMouseLeave={() => setHover(false)}
			style={{
				display: "flex",
				width: "100%",
				textAlign: "left",
				padding: "6px 10px",
				borderRadius: 6,
				border: "none",
				background:
					hover && !disabled
						? danger
							? T.dangerSoft
							: T.surface
						: "transparent",
				color: disabled ? T.textMute : danger ? T.danger : T.text,
				fontSize: 13,
				cursor: disabled ? "default" : "pointer",
			}}
		>
			{label}
		</button>
	);
}
