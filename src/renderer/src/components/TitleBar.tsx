import {
	useEffect,
	useState,
	type CSSProperties,
	type MouseEvent,
	type ReactNode,
} from "react";
import { T } from "../design/tokens";

export const TITLE_BAR_HEIGHT = 30;
export const SIDEBAR_DEFAULT_WIDTH = 320;
export const SIDEBAR_WIDTH_VAR = "--sidebar-width";

const LIGHT_SIZE = 12;
const GLYPH = "rgba(0, 0, 0, 0.55)";

function useWindowFocused(): boolean {
	const [focused, setFocused] = useState(() => document.hasFocus());
	useEffect(() => {
		const onFocus = () => setFocused(true);
		const onBlur = () => setFocused(false);
		window.addEventListener("focus", onFocus);
		window.addEventListener("blur", onBlur);
		return () => {
			window.removeEventListener("focus", onFocus);
			window.removeEventListener("blur", onBlur);
		};
	}, []);
	return focused;
}

function useWindowTitle(): string {
	const [env, setEnv] = useState<"dev" | "prod" | null>(null);

	useEffect(() => {
		let alive = true;
		window.claude.getAppInfo().then((info) => {
			if (alive) setEnv(info.env);
		});
		return () => {
			alive = false;
		};
	}, []);

	const title = env ? `Ground Control v${__APP_VERSION__} · ${env}` : "Ground Control";

	useEffect(() => {
		document.title = title;
	}, [title]);

	return title;
}

function WindowLight({
	label,
	color,
	onClick,
	children,
}: {
	label: string;
	color: string;
	onClick: (e: MouseEvent<HTMLButtonElement>) => void;
	children: ReactNode;
}) {
	return (
		<button
			type="button"
			aria-label={label}
			className="title-bar-light"
			onClick={onClick}
			style={{
				"--light-color": color,
				width: LIGHT_SIZE,
				height: LIGHT_SIZE,
				padding: 0,
				border: "none",
				borderRadius: "50%",
				display: "flex",
				alignItems: "center",
				justifyContent: "center",
				cursor: "default",
				outlineOffset: 2,
			} as CSSProperties}
		>
			<svg
				className="title-bar-glyph"
				width={8}
				height={8}
				viewBox="0 0 8 8"
				aria-hidden="true"
				style={{ display: "block" }}
			>
				{children}
			</svg>
		</button>
	);
}

export function TitleBar() {
	const title = useWindowTitle();
	const focused = useWindowFocused();

	return (
		<div
			className="title-bar"
			style={{
				height: TITLE_BAR_HEIGHT,
				flexShrink: 0,
				display: "flex",
				alignItems: "center",
				gap: 14,
				padding: "0 12px",
				background: `linear-gradient(to right, ${T.sidebar} var(${SIDEBAR_WIDTH_VAR}, ${SIDEBAR_DEFAULT_WIDTH}px), ${T.win} 0)`,
				userSelect: "none",
			}}
		>
			<div
				className="title-bar-controls"
				data-focused={focused}
				style={{ display: "flex", alignItems: "center", gap: 8 }}
			>
				<WindowLight
					label="Close window"
					color="#ff5f57"
					onClick={() => void window.claude.closeWindow()}
				>
					<path
						d="M1.5 1.5 L6.5 6.5 M6.5 1.5 L1.5 6.5"
						stroke={GLYPH}
						strokeWidth={1.2}
						strokeLinecap="round"
					/>
				</WindowLight>
				<WindowLight
					label="Minimize window"
					color="#febc2e"
					onClick={() => void window.claude.minimizeWindow()}
				>
					<path
						d="M1 4 L7 4"
						stroke={GLYPH}
						strokeWidth={1.2}
						strokeLinecap="round"
					/>
				</WindowLight>
				<WindowLight
					label="Toggle full screen"
					color="#28c840"
					onClick={(e) =>
						void window.claude.zoomWindow(e.altKey ? "zoom" : "fullscreen")
					}
				>
					<path d="M1.5 1.5 L5.5 1.5 L1.5 5.5 Z M6.5 6.5 L2.5 6.5 L6.5 2.5 Z" fill={GLYPH} />
				</WindowLight>
			</div>
			<div
				style={{
					minWidth: 0,
					overflow: "hidden",
					textOverflow: "ellipsis",
					whiteSpace: "nowrap",
					fontSize: 13,
					fontWeight: 500,
					color: T.text,
				}}
			>
				{title}
			</div>
		</div>
	);
}
