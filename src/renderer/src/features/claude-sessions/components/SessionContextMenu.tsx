import {
	useEffect,
	useLayoutEffect,
	useRef,
	useState,
	type KeyboardEvent,
	type MouseEvent as ReactMouseEvent,
} from "react";
import { SwitchGlyph } from "../../../design/Switch";

const EDGE = 8;

type Entry =
	| {
		kind: "action";
		key: string;
		label: string;
		danger?: boolean;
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

export function SessionContextMenu({
	title,
	x,
	y,
	babysitting,
	showMarkUnread,
	grouped,
	chimeWhenDone,
	onClose,
	onBabysit,
	onMarkUnread,
	onAddToGroup,
	onRemoveFromGroup,
	onDelete,
	onToggleChime,
}: {
	title: string;
	x: number;
	y: number;
	babysitting: boolean;
	showMarkUnread: boolean;
	grouped: boolean;
	chimeWhenDone: boolean;
	onClose: () => void;
	onBabysit: () => void;
	onMarkUnread: () => void;
	onAddToGroup: () => void;
	onRemoveFromGroup: () => void;
	onDelete: () => void;
	onToggleChime: () => void;
}) {
	const ref = useRef<HTMLDivElement>(null);
	const [active, setActive] = useState(-1);
	const [position, setPosition] = useState({ left: x, top: y });

	useLayoutEffect(() => {
		const el = ref.current;
		if (!el) return;
		const { width, height } = el.getBoundingClientRect();
		setPosition({
			left: placeAxis(x, width, window.innerWidth),
			top: placeAxis(y, height, window.innerHeight),
		});
	}, [x, y]);

	useLayoutEffect(() => {
		ref.current?.focus({ preventScroll: true });
	}, []);

	useEffect(() => {
		const onDown = (e: MouseEvent): void => {
			if (e.target instanceof Node && ref.current?.contains(e.target)) return;
			onClose();
		};
		const onScroll = (e: Event): void => {
			if (e.target instanceof Node && ref.current?.contains(e.target)) return;
			onClose();
		};
		window.addEventListener("mousedown", onDown, true);
		window.addEventListener("scroll", onScroll, true);
		window.addEventListener("blur", onClose);
		window.addEventListener("resize", onClose);
		return () => {
			window.removeEventListener("mousedown", onDown, true);
			window.removeEventListener("scroll", onScroll, true);
			window.removeEventListener("blur", onClose);
			window.removeEventListener("resize", onClose);
		};
	}, [onClose]);

	const closeThen = (fn: () => void) => () => {
		onClose();
		fn();
	};

	const actions: Entry[] = [
		{
			kind: "action",
			key: "babysit",
			label: babysitting ? "Babysitter" : "Babysit",
			run: closeThen(onBabysit),
		},
		...(showMarkUnread
			? [
				{
					kind: "action",
					key: "markUnread",
					label: "Mark as unread",
					run: closeThen(onMarkUnread),
				} as const,
			]
			: []),
		grouped
			? {
				kind: "action",
				key: "group",
				label: "Remove from group",
				run: closeThen(onRemoveFromGroup),
			}
			: {
				kind: "action",
				key: "group",
				label: "Add to group",
				run: closeThen(onAddToGroup),
			},
		{
			kind: "action",
			key: "delete",
			label: "Delete",
			danger: true,
			run: closeThen(onDelete),
		},
	];

	const toggles: Entry[] = [
		{
			kind: "toggle",
			key: "chime",
			label: "Chime when done",
			checked: chimeWhenDone,
			toggle: onToggleChime,
		},
	];

	const entries = [...actions, ...toggles];

	const activate = (entry: Entry | undefined): void => {
		if (!entry) return;
		if (entry.kind === "toggle") entry.toggle();
		else entry.run();
	};

	const step = (from: number, delta: 1 | -1): number =>
		(from + delta + entries.length) % entries.length;

	const onKeyDown = (e: KeyboardEvent<HTMLDivElement>): void => {
		if (e.key === "ArrowDown") {
			e.preventDefault();
			setActive(step(active, 1));
		} else if (e.key === "ArrowUp") {
			e.preventDefault();
			setActive(step(active < 0 ? entries.length : active, -1));
		} else if (e.key === "Home") {
			e.preventDefault();
			setActive(0);
		} else if (e.key === "End") {
			e.preventDefault();
			setActive(entries.length - 1);
		} else if (e.key === "Enter" || e.key === " ") {
			e.preventDefault();
			activate(entries[active]);
		} else if (e.key === "Escape" || e.key === "Tab") {
			e.preventDefault();
			e.stopPropagation();
			onClose();
		}
	};

	const renderEntry = (entry: Entry, index: number) => {
		const shared = {
			tabIndex: -1,
			"data-active": index === active || undefined,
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
				className={
					entry.danger
						? "scm-ctx-item sched-ctx-item scm-ctx-danger"
						: "scm-ctx-item sched-ctx-item"
				}
				{...shared}
			>
				<span className="sched-ctx-label">{entry.label}</span>
			</div>
		);
	};

	return (
		<div
			ref={ref}
			className="scm-ctx-menu sched-ctx-menu"
			role="menu"
			aria-label={`${title} actions`}
			tabIndex={-1}
			style={position}
			onKeyDown={onKeyDown}
			onContextMenu={(e) => e.preventDefault()}
			onMouseLeave={() => setActive(-1)}
		>
			<div className="sched-ctx-head" role="presentation">
				{title}
			</div>
			{actions.map((entry, i) => renderEntry(entry, i))}
			<div className="sched-ctx-sep" role="separator" />
			{toggles.map((entry, i) => renderEntry(entry, actions.length + i))}
		</div>
	);
}
