import type { CSSProperties } from "react";
import { T } from "./tokens";

function trackStyle(checked: boolean, disabled?: boolean): CSSProperties {
	return {
		flexShrink: 0,
		width: 30,
		height: 18,
		padding: 2,
		borderRadius: 9,
		border: `0.5px solid ${checked ? T.ok : T.border}`,
		background: checked ? T.ok : T.surfaceLow,
		opacity: disabled ? 0.5 : 1,
		transition: "background 120ms ease, border-color 120ms ease",
	};
}

function Knob({ checked }: { checked: boolean }) {
	return (
		<span
			style={{
				display: "block",
				width: 12,
				height: 12,
				borderRadius: 6,
				background: checked ? T.bg : T.textDim,
				transform: `translateX(${checked ? 12 : 0}px)`,
				transition: "transform 120ms ease, background 120ms ease",
			}}
		/>
	);
}

export function SwitchGlyph({
	checked,
	disabled,
}: {
	checked: boolean;
	disabled?: boolean;
}) {
	return (
		<span
			aria-hidden
			style={{ ...trackStyle(checked, disabled), display: "inline-block" }}
		>
			<Knob checked={checked} />
		</span>
	);
}

export function Switch({
	checked,
	onChange,
	label,
	disabled,
}: {
	checked: boolean;
	onChange: (next: boolean) => void;
	label: string;
	disabled?: boolean;
}) {
	return (
		<button
			type="button"
			role="switch"
			aria-checked={checked}
			aria-label={label}
			disabled={disabled}
			onClick={() => onChange(!checked)}
			style={{
				...trackStyle(checked, disabled),
				cursor: disabled ? "default" : "pointer",
				outline: "none",
			}}
		>
			<Knob checked={checked} />
		</button>
	);
}
