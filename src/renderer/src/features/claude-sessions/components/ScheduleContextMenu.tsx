import {
	useEffect,
	useLayoutEffect,
	useRef,
	useState,
	type KeyboardEvent,
	type MouseEvent as ReactMouseEvent,
	type ReactNode,
} from "react";
import type { Schedule } from "@shared/schemas/schedules";
import { SwitchGlyph } from "../../../design/Switch";
import { useScheduleControls } from "../hooks/useScheduleControls";
import { useSchedulerModalStore } from "../stores/useSchedulerModalStore";
import { scheduleLabel } from "./SchedulesPanel";
import { PencilIcon, PlayIcon, StopIcon } from "./ScheduleHeaderStrip";

const EDGE = 8;

type Entry =
	| {
		kind: "action";
		key: string;
		label: string;
		icon: ReactNode;
		danger?: boolean;
		disabled?: boolean;
		run: () => void;
	}
	| {
		kind: "toggle";
		key: string;
		label: string;
		checked: boolean;
		toggle: () => void;
	};

function placeAxis(cursor: number, size: number, viewport: number): number {
	const opensForward = cursor + size + EDGE <= viewport;
	const start = opensForward ? cursor : cursor - size;
	return Math.max(EDGE, Math.min(start, viewport - size - EDGE));
}

function CheckIcon() {
	return (
		<svg width="11" height="11" viewBox="0 0 12 12" fill="none" aria-hidden>
			<path
				d="M2.5 6.3l2.3 2.3 4.7-5"
				stroke="currentColor"
				strokeWidth="1.3"
				strokeLinecap="round"
				strokeLinejoin="round"
			/>
		</svg>
	);
}

function CheckAllIcon() {
	return (
		<svg width="11" height="11" viewBox="0 0 12 12" fill="none" aria-hidden>
			<path
				d="M1 6.3l2.3 2.3 4.7-5M6.2 8.2l.4.4 4.7-5"
				stroke="currentColor"
				strokeWidth="1.3"
				strokeLinecap="round"
				strokeLinejoin="round"
			/>
		</svg>
	);
}

export function ScheduleContextMenu({
	schedule,
	x,
	y,
	unread,
	anyUnread,
	onClose,
	onMarkRead,
	onMarkAllRead,
}: {
	schedule: Schedule;
	x: number;
	y: number;
	unread: boolean;
	anyUnread: boolean;
	onClose: (restoreFocus: boolean) => void;
	onMarkRead: () => void;
	onMarkAllRead: () => void;
}) {
	const ref = useRef<HTMLDivElement>(null);
	const mounted = useRef(true);
	const [active, setActive] = useState(-1);
	const [position, setPosition] = useState({ left: x, top: y });
	const {
		error,
		running,
		stopping,
		canStop,
		setEnabled,
		setAlwaysShowStatus,
		runNow,
		stopRun,
	} = useScheduleControls(schedule);

	useEffect(() => {
		mounted.current = true;
		return () => {
			mounted.current = false;
		};
	}, []);

	useLayoutEffect(() => {
		const el = ref.current;
		if (!el) return;
		const { width, height } = el.getBoundingClientRect();
		setPosition({
			left: placeAxis(x, width, window.innerWidth),
			top: placeAxis(y, height, window.innerHeight),
		});
	}, [x, y, error]);

	useLayoutEffect(() => {
		ref.current?.focus({ preventScroll: true });
	}, []);

	useEffect(() => {
		const dismiss = (): void => onClose(false);
		const onDown = (e: MouseEvent): void => {
			if (e.target instanceof Node && ref.current?.contains(e.target)) return;
			dismiss();
		};
		const onScroll = (e: Event): void => {
			if (e.target instanceof Node && ref.current?.contains(e.target)) return;
			dismiss();
		};
		window.addEventListener("mousedown", onDown, true);
		window.addEventListener("scroll", onScroll, true);
		window.addEventListener("blur", dismiss);
		window.addEventListener("resize", dismiss);
		return () => {
			window.removeEventListener("mousedown", onDown, true);
			window.removeEventListener("scroll", onScroll, true);
			window.removeEventListener("blur", dismiss);
			window.removeEventListener("resize", dismiss);
		};
	}, [onClose]);

	const closeAfter = async (action: () => Promise<boolean>) => {
		const ok = await action();
		if (ok && mounted.current) onClose(false);
	};

	const runEntry: Entry = canStop
		? {
			kind: "action",
			key: "run",
			label: stopping ? "Stopping…" : "Stop",
			icon: <StopIcon />,
			danger: true,
			disabled: stopping,
			run: () => void closeAfter(stopRun),
		}
		: {
			kind: "action",
			key: "run",
			label: running ? "Starting…" : "Run now",
			icon: <PlayIcon />,
			disabled: running,
			run: () => void closeAfter(runNow),
		};

	const actions: Entry[] = [
		runEntry,
		{
			kind: "action",
			key: "edit",
			label: "Edit",
			icon: <PencilIcon />,
			run: () => {
				onClose(false);
				useSchedulerModalStore.getState().openEdit(schedule.id);
			},
		},
		{
			kind: "action",
			key: "markRead",
			label: "Mark as read",
			icon: <CheckIcon />,
			disabled: !unread,
			run: () => {
				onMarkRead();
				onClose(false);
			},
		},
	];

	const toggles: Entry[] = [
		{
			kind: "toggle",
			key: "enabled",
			label: "On",
			checked: schedule.enabled,
			toggle: () => {
				onMarkRead();
				void setEnabled(!schedule.enabled);
			},
		},
		{
			kind: "toggle",
			key: "alwaysShow",
			label: "Always show",
			checked: schedule.alwaysShowStatus === true,
			toggle: () => {
				onMarkRead();
				void setAlwaysShowStatus(schedule.alwaysShowStatus !== true);
			},
		},
	];

	const footer: Entry[] = [
		{
			kind: "action",
			key: "markAllRead",
			label: "Mark all as read",
			icon: <CheckAllIcon />,
			disabled: !anyUnread,
			run: () => {
				onMarkAllRead();
				onClose(false);
			},
		},
	];

	const entries = [...actions, ...toggles, ...footer];

	const activate = (entry: Entry | undefined): void => {
		if (!entry) return;
		if (entry.kind === "toggle") entry.toggle();
		else if (!entry.disabled) entry.run();
	};

	const step = (from: number, delta: 1 | -1): number => {
		const count = entries.length;
		let i = from;
		for (let n = 0; n < count; n++) {
			i = (i + delta + count) % count;
			const entry = entries[i];
			if (entry && !(entry.kind === "action" && entry.disabled)) return i;
		}
		return from;
	};

	const onKeyDown = (e: KeyboardEvent<HTMLDivElement>): void => {
		if (e.key === "ArrowDown") {
			e.preventDefault();
			setActive(step(active, 1));
		} else if (e.key === "ArrowUp") {
			e.preventDefault();
			setActive(step(active < 0 ? entries.length : active, -1));
		} else if (e.key === "Home") {
			e.preventDefault();
			setActive(step(-1, 1));
		} else if (e.key === "End") {
			e.preventDefault();
			setActive(step(entries.length, -1));
		} else if (e.key === "Enter" || e.key === " ") {
			e.preventDefault();
			activate(entries[active]);
		} else if (e.key === "Escape" || e.key === "Tab") {
			e.preventDefault();
			e.stopPropagation();
			onClose(true);
		}
	};

	const renderEntry = (entry: Entry, index: number) => {
		const highlighted = index === active || undefined;
		const shared = {
			tabIndex: -1,
			"data-active": highlighted,
			onMouseMove: () => {
				if (index !== active) setActive(index);
			},
			onMouseDown: (e: ReactMouseEvent) => e.preventDefault(),
			onClick: () => activate(entry),
		};
		if (entry.kind === "toggle") {
			return (
				<div
					key={entry.key}
					role="menuitemcheckbox"
					aria-checked={entry.checked}
					className="scm-ctx-item sched-ctx-item"
					{...shared}
				>
					<span className="sched-ctx-label">{entry.label}</span>
					<span className="sched-ctx-switch">
						<SwitchGlyph checked={entry.checked} />
					</span>
				</div>
			);
		}
		return (
			<div
				key={entry.key}
				role="menuitem"
				aria-disabled={entry.disabled || undefined}
				className={
					entry.danger
						? "scm-ctx-item sched-ctx-item scm-ctx-danger"
						: "scm-ctx-item sched-ctx-item"
				}
				{...shared}
			>
				<span className="sched-ctx-icon">{entry.icon}</span>
				<span className="sched-ctx-label">{entry.label}</span>
			</div>
		);
	};

	return (
		<div
			ref={ref}
			className="scm-ctx-menu sched-ctx-menu"
			role="menu"
			aria-label={`${scheduleLabel(schedule)} actions`}
			tabIndex={-1}
			style={position}
			onKeyDown={onKeyDown}
			onContextMenu={(e) => e.preventDefault()}
			onMouseLeave={() => setActive(-1)}
		>
			<div className="sched-ctx-head" role="presentation">
				{scheduleLabel(schedule)}
			</div>
			{actions.map((entry, i) => renderEntry(entry, i))}
			<div className="sched-ctx-sep" role="separator" />
			{toggles.map((entry, i) => renderEntry(entry, actions.length + i))}
			<div className="sched-ctx-sep" role="separator" />
			{footer.map((entry, i) =>
				renderEntry(entry, actions.length + toggles.length + i),
			)}
			{error ? (
				<div className="sched-ctx-error" role="alert">
					{error}
				</div>
			) : null}
		</div>
	);
}
