import {
	useEffect,
	useLayoutEffect,
	useRef,
	useState,
	type CSSProperties,
	type PointerEvent as ReactPointerEvent,
} from "react";
import { formatModelName } from "@shared/claude-sessions/sessionModel";
import { T } from "../../../design/tokens";
import type {
	QueuedMessage,
	QueueError,
} from "../stores/useQueuedMessagesStore";

const GAP = 6;
const DRAG_THRESHOLD = 4;
const SETTLE_MS = 220;
const RUBBER = 0.2;
const EDGE = 36;
const SCROLL_SPEED = 9;
const EASE = "cubic-bezier(0.2, 0.9, 0.25, 1)";
const SPRING = "cubic-bezier(0.34, 1.4, 0.64, 1)";

interface Slot {
	left: number;
	width: number;
}

interface Drag {
	id: string;
	from: number;
	to: number;
	dx: number;
	slots: Slot[];
	settling: boolean;
}

function targetIndex(slots: Slot[], from: number, dx: number): number {
	const center = slots[from].left + slots[from].width / 2 + dx;
	return slots.reduce(
		(count, slot, i) =>
			i !== from && slot.left + slot.width / 2 < center ? count + 1 : count,
		0,
	);
}

function shiftFor(index: number, drag: Drag): number {
	const { from, to, slots } = drag;
	const size = slots[from].width + GAP;
	if (from < to && index > from && index <= to) return -size;
	if (to < from && index >= to && index < from) return size;
	return 0;
}

function restingOffset(drag: Drag): number {
	const { from, to, slots } = drag;
	if (to > from) {
		return slots[to].left + slots[to].width - (slots[from].left + slots[from].width);
	}
	if (to < from) return slots[to].left - slots[from].left;
	return 0;
}

function rubberBand(dx: number, min: number, max: number): number {
	if (dx < min) return min + (dx - min) * RUBBER;
	if (dx > max) return max + (dx - max) * RUBBER;
	return dx;
}

function moved(ids: string[], id: string, to: number): string[] {
	const rest = ids.filter((other) => other !== id);
	rest.splice(to, 0, id);
	return rest;
}

export function QueueStrip({
	messages,
	error,
	maxWidth,
	onCancel,
	onRestore,
	onReorder,
}: {
	messages: QueuedMessage[];
	error: QueueError | undefined;
	maxWidth: number;
	onCancel: (msg: QueuedMessage) => void;
	onRestore: (msg: QueuedMessage) => void;
	onReorder: (ids: string[]) => void;
}) {
	const chipRefs = useRef(new Map<string, HTMLDivElement>());
	const stripRef = useRef<HTMLDivElement | null>(null);
	const [drag, setDrag] = useState<Drag | null>(null);
	const dragRef = useRef<Drag | null>(null);
	const idsRef = useRef<string[]>([]);
	const suppressClick = useRef(false);
	const settleTimer = useRef<number | undefined>(undefined);
	const detach = useRef<(() => void) | null>(null);
	const idsKey = messages.map((m) => m.id).join("\u0000");

	useLayoutEffect(() => {
		idsRef.current = messages.map((m) => m.id);
	});

	const update = (next: Drag | null) => {
		dragRef.current = next;
		setDrag(next);
	};

	useEffect(() => {
		const current = dragRef.current;
		if (!current) return;
		if (current.settling) return;
		detach.current?.();
		window.clearTimeout(settleTimer.current);
		update(null);
	}, [idsKey]);

	useEffect(
		() => () => {
			detach.current?.();
			window.clearTimeout(settleTimer.current);
		},
		[],
	);

	const settle = (current: Drag, commit: boolean) => {
		const final = commit ? current : { ...current, to: current.from };
		update({ ...final, dx: restingOffset(final), settling: true });
		settleTimer.current = window.setTimeout(() => {
			const ids = idsRef.current;
			update(null);
			if (final.to !== final.from && ids.includes(final.id)) {
				onReorder(moved(ids, final.id, final.to));
			}
		}, SETTLE_MS);
	};

	const onPointerDown = (e: ReactPointerEvent<HTMLDivElement>, id: string) => {
		if (e.button !== 0 || messages.length < 2 || dragRef.current) return;
		if ((e.target as HTMLElement).closest("button")) return;
		const el = e.currentTarget;
		const strip = stripRef.current;
		const startX = e.clientX;
		const startScroll = strip?.scrollLeft ?? 0;
		const maxScroll = strip ? strip.scrollWidth - strip.clientWidth : 0;
		const pointerId = e.pointerId;
		let active: Drag | null = null;
		let raw = 0;
		let pointerX = startX;
		let frame = 0;

		const apply = () => {
			if (!active) return;
			const { slots, from } = active;
			const last = slots[slots.length - 1];
			const min = slots[0].left - slots[from].left;
			const max = last.left + last.width - (slots[from].left + slots[from].width);
			const scrolled = (strip?.scrollLeft ?? startScroll) - startScroll;
			const dx = rubberBand(raw + scrolled, min, max);
			active = { ...active, dx, to: targetIndex(slots, from, dx) };
			update(active);
		};

		const autoScroll = () => {
			frame = 0;
			if (!active || !strip) return;
			const rect = strip.getBoundingClientRect();
			const lead = pointerX - rect.left;
			const trail = rect.right - pointerX;
			const speed =
				raw < 0 && lead < EDGE
					? -Math.ceil(((EDGE - lead) / EDGE) * SCROLL_SPEED)
					: raw > 0 && trail < EDGE
						? Math.ceil(((EDGE - trail) / EDGE) * SCROLL_SPEED)
						: 0;
			const before = strip.scrollLeft;
			const next = Math.min(maxScroll, Math.max(0, before + speed));
			if (next === before) return;
			strip.scrollLeft = next;
			apply();
			frame = requestAnimationFrame(autoScroll);
		};

		const move = (ev: PointerEvent) => {
			if (ev.pointerId !== pointerId) return;
			raw = ev.clientX - startX;
			pointerX = ev.clientX;
			if (!active) {
				if (Math.abs(raw) < DRAG_THRESHOLD) return;
				const ids = idsRef.current;
				const from = ids.indexOf(id);
				if (from < 0) {
					stop();
					return;
				}
				const slots = ids.map((other) => {
					const rect = chipRefs.current.get(other)?.getBoundingClientRect();
					return { left: rect?.left ?? 0, width: rect?.width ?? 0 };
				});
				active = { id, from, to: from, dx: 0, slots, settling: false };
				suppressClick.current = true;
				document.body.style.cursor = "grabbing";
				try {
					el.setPointerCapture(pointerId);
				} catch {
					void 0;
				}
			}
			ev.preventDefault();
			apply();
			if (!frame) frame = requestAnimationFrame(autoScroll);
		};

		const end = (ev: PointerEvent) => {
			if (ev.pointerId !== pointerId) return;
			stop();
			if (active) settle(active, ev.type === "pointerup");
			window.setTimeout(() => {
				suppressClick.current = false;
			}, 0);
		};

		const key = (ev: KeyboardEvent) => {
			if (ev.key !== "Escape" || !active) return;
			ev.preventDefault();
			ev.stopPropagation();
			stop();
			settle(active, false);
			window.setTimeout(() => {
				suppressClick.current = false;
			}, 0);
		};

		const stop = () => {
			cancelAnimationFrame(frame);
			frame = 0;
			document.body.style.cursor = "";
			window.removeEventListener("pointermove", move);
			window.removeEventListener("pointerup", end);
			window.removeEventListener("pointercancel", end);
			window.removeEventListener("keydown", key, true);
			detach.current = null;
		};

		window.addEventListener("pointermove", move);
		window.addEventListener("pointerup", end);
		window.addEventListener("pointercancel", end);
		window.addEventListener("keydown", key, true);
		detach.current = stop;
	};

	return (
		<div
			ref={stripRef}
			className="queue-strip"
			onClickCapture={(e) => {
				if (!suppressClick.current) return;
				e.stopPropagation();
				e.preventDefault();
			}}
			style={{
				display: "flex",
				gap: GAP,
				margin: "-8px -6px 2px",
				padding: "8px 6px",
				overflowX: "auto",
				scrollbarWidth: "none",
			}}
		>
			{messages.map((msg, i) => {
				const lifted = drag?.id === msg.id;
				const offset = drag ? (lifted ? drag.dx : shiftFor(i, drag)) : 0;
				const raised = lifted && !drag.settling;
				const owns = error
					? error.messageId
						? error.messageId === msg.id
						: i === 0
					: false;
				return (
					<QueuedMessageChip
						key={msg.id}
						ref={(node) => {
							if (node) chipRefs.current.set(msg.id, node);
							else chipRefs.current.delete(msg.id);
						}}
						message={msg}
						error={owns ? error?.message : undefined}
						maxWidth={maxWidth}
						draggable={messages.length > 1}
						lifted={raised}
						onPointerDown={(e) => onPointerDown(e, msg.id)}
						onCancel={() => onCancel(msg)}
						onRestore={() => onRestore(msg)}
						motion={{
							transform: `translate3d(${offset}px, 0, 0)`,
							scale: raised ? "1.06" : "1",
							zIndex: lifted ? 2 : undefined,
							transition: !drag
								? "none"
								: raised
									? `scale 180ms ${SPRING}, box-shadow 180ms ${EASE}, border-color 180ms ${EASE}, background 180ms ${EASE}`
									: `transform ${SETTLE_MS}ms ${EASE}, scale ${SETTLE_MS}ms ${EASE}, box-shadow ${SETTLE_MS}ms ${EASE}, border-color ${SETTLE_MS}ms ${EASE}, background ${SETTLE_MS}ms ${EASE}`,
						}}
					/>
				);
			})}
		</div>
	);
}

function QueuedMessageChip({
	ref,
	message,
	error,
	maxWidth,
	draggable,
	lifted,
	motion,
	onPointerDown,
	onCancel,
	onRestore,
}: {
	ref: (node: HTMLDivElement | null) => void;
	message: QueuedMessage;
	error: string | undefined;
	maxWidth: number;
	draggable: boolean;
	lifted: boolean;
	motion: CSSProperties;
	onPointerDown: (e: ReactPointerEvent<HTMLDivElement>) => void;
	onCancel: () => void;
	onRestore: () => void;
}) {
	const [hovered, setHovered] = useState(false);
	const danger = !!error;
	const label = error
		? `Failed to send — ${error}`
		: message.preview
			|| `${message.imageCount} image${message.imageCount === 1 ? "" : "s"}`;
	const modelLabel = message.switchModel
		? message.switchModel.model
			? formatModelName(message.switchModel.model)
			: "Default"
		: null;
	return (
		<div
			ref={ref}
			onClick={onRestore}
			onPointerDown={onPointerDown}
			onMouseEnter={() => setHovered(true)}
			onMouseLeave={() => setHovered(false)}
			style={{
				position: "relative",
				display: "inline-flex",
				alignItems: "center",
				gap: 6,
				flexShrink: 0,
				height: 22,
				padding: "0 4px 0 8px",
				borderRadius: 5,
				border: `0.5px solid ${
					danger
						? T.dangerBorder
						: lifted
							? "oklch(0.76 0.10 250 / 0.55)"
							: hovered
								? "oklch(0.36 0.010 60)"
								: T.border
				}`,
				background: danger
					? T.dangerSoft
					: lifted
						? "oklch(0.275 0.009 60)"
						: T.surfaceHi,
				color: danger ? T.danger : lifted ? T.text : T.textDim,
				boxShadow: lifted
					? "0 10px 24px -8px rgba(0,0,0,0.6), 0 2px 6px -2px rgba(0,0,0,0.4)"
					: "0 0 0 rgba(0,0,0,0)",
				fontSize: 11.5,
				cursor: lifted ? "grabbing" : draggable ? "grab" : "pointer",
				userSelect: "none",
				touchAction: "none",
				willChange: draggable ? "transform" : undefined,
				...motion,
			}}
		>
			<span
				style={{
					overflow: "hidden",
					textOverflow: "ellipsis",
					whiteSpace: "nowrap",
					maxWidth,
				}}
			>
				{label}
			</span>
			{modelLabel ? (
				<span
					style={{
						flexShrink: 0,
						fontFamily: T.mono,
						fontSize: 10.5,
						color: danger ? T.danger : T.textMute,
					}}
				>
					{modelLabel}
				</span>
			) : null}
			<button
				type="button"
				onClick={(e) => {
					e.stopPropagation();
					onCancel();
				}}
				aria-label="Cancel queued message"
				style={{
					display: "inline-flex",
					alignItems: "center",
					justifyContent: "center",
					flexShrink: 0,
					width: 16,
					height: 16,
					borderRadius: "50%",
					border: "none",
					background: "transparent",
					color: "inherit",
					fontSize: 12,
					lineHeight: 1,
					cursor: "pointer",
				}}
				onMouseEnter={(e) => {
					e.currentTarget.style.background = danger
						? "rgba(255,255,255,0.12)"
						: T.surface;
				}}
				onMouseLeave={(e) => {
					e.currentTarget.style.background = "transparent";
				}}
			>
				×
			</button>
		</div>
	);
}
