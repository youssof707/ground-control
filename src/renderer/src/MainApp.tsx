import {
	useEffect,
	useRef,
	useState,
	type PointerEvent as ReactPointerEvent,
} from "react";
import { Route, Routes, useMatch, useParams } from "react-router-dom";
import { useSessionsBootstrap } from "./features/claude-sessions/hooks/useSessionsBootstrap";
import { useNotificationRouter } from "./features/claude-sessions/hooks/useNotificationRouter";
import { useDockUnreadBadge } from "./features/claude-sessions/hooks/useDockUnreadBadge";
import { useQueuedMessageFlusher } from "./features/claude-sessions/hooks/useQueuedMessageFlusher";
import { useRemoteQueueBridge } from "./features/claude-sessions/hooks/useRemoteQueueBridge";
import { useUpdater } from "./features/updater/hooks/useUpdater";
import { UpdateModal } from "./features/updater/components/UpdateModal";
import { SessionsList } from "./features/claude-sessions/components/SessionsList";
import { SessionChat } from "./features/claude-sessions/components/SessionChat";
import { InboxSidebar } from "./features/claude-sessions/components/InboxSidebar";
import { SidequestSidebarShell } from "./features/claude-sessions/components/sidequest/SidequestSidebarShell";
import { SourceControlModalHost } from "./features/source-control/SourceControlModal";
import { FileViewerModalHost } from "./features/file-viewer/FileViewerModal";
import { FileLinkProvider } from "./features/file-viewer/FileLinkContext";
import { BranchModalHost } from "./features/source-control/BranchModal";
import { useSourceControlRefresh } from "./features/source-control/useSourceControlRefresh";
import { SidebarFooter } from "./features/claude-sessions/components/SidebarFooter";
import { useSettingsStore } from "./features/claude-sessions/stores/useSettingsStore";
import {
	useActiveRightPanel,
	useRightPanelStore,
} from "./features/claude-sessions/stores/useRightPanelStore";
import { useSidequestHotkey } from "./features/claude-sessions/hooks/useSidequestHotkey";
import { useComposerFocusHotkey } from "./features/claude-sessions/hooks/useComposerFocusHotkey";
import { useCommandPaletteHotkey } from "./features/claude-sessions/hooks/useCommandPaletteHotkey";
import { useModelPickerHotkey } from "./features/claude-sessions/hooks/useModelPickerHotkey";
import { useStopSessionHotkey } from "./features/claude-sessions/hooks/useStopSessionHotkey";
import { useNewSessionHotkey } from "./features/claude-sessions/hooks/useNewSessionHotkey";
import { usePlanModeHotkey } from "./features/claude-sessions/hooks/usePlanModeHotkey";
import { useUndoHotkey } from "./features/claude-sessions/hooks/useUndoHotkey";
import { useDictationHotkey } from "./features/claude-sessions/hooks/useDictationHotkey";
import { useBabysitHotkey } from "./features/claude-sessions/hooks/useBabysitHotkey";
import { useSchedulerHotkey } from "./features/claude-sessions/hooks/useSchedulerHotkey";
import { useDeleteSessionHotkey } from "./features/claude-sessions/hooks/useDeleteSessionHotkey";
import { useHandoffLastMessageHotkey } from "./features/claude-sessions/hooks/useHandoffLastMessageHotkey";
import { CommandPaletteModal } from "./features/claude-sessions/components/CommandPaletteModal";
import { T } from "./design/tokens";
import {
	SIDEBAR_DEFAULT_WIDTH,
	SIDEBAR_WIDTH_VAR,
	TITLE_BAR_HEIGHT,
	TitleBar,
} from "./components/TitleBar";

const SIDEBAR_MIN_WIDTH = 260;

export default function MainApp() {
	useSessionsBootstrap();
	useNotificationRouter();
	useDockUnreadBadge();
	useUpdater();
	// Fires a session's queued pre-move the instant its turn is completely
	// done. Mounted app-level (not inside the composer) so a queue still
	// fires after navigating away from the session that queued it.
	useQueuedMessageFlusher();
	useRemoteQueueBridge();
	// Global ⌘S — opens/creates the sidequest panel. Mounted once, here.
	useSidequestHotkey();
	// Global ⌘R — focuses the main composer, quoting any highlighted
	// selection inline. Mounted once, here.
	useComposerFocusHotkey();
	// Global ⌘K — opens the Skills/Shortcuts palette: new-session mode
	// outside a composer, insert mode when a composer is focused. Mounted
	// once, here.
	useCommandPaletteHotkey();
	useModelPickerHotkey();
	useStopSessionHotkey();
	// Global ⌘N — opens a new session draft, pre-attached to the worktree
	// last used in the target workspace.
	useNewSessionHotkey();
	// ⌘P — toggles Plan ⇄ Auto-edit, but only while a session composer has
	// focus (scoped via the composer's data-composer-session-id attribute).
	usePlanModeHotkey();
	// ⇧⌘T — restores the most recently deleted/handed-off session. Falls
	// through entirely when there's nothing buffered.
	useUndoHotkey();
	// Global ⌘D — starts/stops voice dictation in the focused composer, or
	// stops whichever take is already running. No-op unless a session is open.
	useDictationHotkey();
	// Global ⌘⇧B — opens the Babysitter modal for the active session. No-op
	// off a session route, and on drafts (nothing to babysit yet).
	useBabysitHotkey();
	useSchedulerHotkey();
	useDeleteSessionHotkey();
	useHandoffLastMessageHotkey();
	return (
		<div
			style={{
				display: "flex",
				flexDirection: "column",
				height: "100vh",
				background: T.win,
				color: T.text,
				fontFamily: T.sans,
			}}
		>
			<TitleBar />
			<MainBody />
			<UpdateModal />
			<CommandPaletteModal />
		</div>
	);
}

function MainBody() {
	// The SessionsList sidebar is always rendered on the left. The right pane
	// holds the active session (`/sessions/:id`) and is empty at the index
	// route `/` — that's the "no session selected" state.
	const sessionMatch = useMatch("/sessions/:id/*");
	const activeSessionId = sessionMatch?.params.id;

	const rightPanel = useActiveRightPanel(activeSessionId);
	useSourceControlRefresh(activeSessionId);
	const setInboxOpen = useRightPanelStore((s) => s.setInboxOpen);
	const setSessionPanel = useRightPanelStore((s) => s.setSessionPanel);

	return (
		<div style={{ flex: 1, display: "flex", minHeight: 0 }}>
			<SessionsListSidebarShell />
			<div style={{ flex: 1, overflow: "auto", minHeight: 0 }}>
				<Routes>
					<Route path="/" element={null} />
					<Route path="/sessions/:id" element={<SessionRoute />} />
				</Routes>
			</div>
			{rightPanel === "inbox" ? (
				<InboxSidebar onClose={() => setInboxOpen(false)} />
			) : rightPanel === "sidequest" && activeSessionId ? (
				<FileLinkProvider sessionId={activeSessionId}>
					<SidequestSidebarShell
						sessionId={activeSessionId}
						onClose={() => setSessionPanel(activeSessionId, null)}
					/>
				</FileLinkProvider>
			) : null}
			<SourceControlModalHost />
			<FileViewerModalHost />
			<BranchModalHost />
		</div>
	);
}

/**
 * Owns the left-sidebar pane width and the drag-to-resize handle. Mirrors the
 * pointer-event pattern in SessionChat (input-divider) but horizontal. Width
 * is persisted across reloads in useSettingsStore (single IPC write per drag).
 */
function SessionsListSidebarShell() {
	const match = useMatch("/sessions/:id/*");
	const activeSessionId = match?.params.id;
	const persistedWidth = useSettingsStore((s) => s.sessionsSidebarWidth);
	const setPersistedWidth = useSettingsStore(
		(s) => s.setSessionsSidebarWidth,
	);
	const [width, setWidth] = useState<number>(
		persistedWidth ?? SIDEBAR_DEFAULT_WIDTH,
	);
	const dragRef = useRef<{ startX: number; startWidth: number } | null>(null);

	// Once the persisted value hydrates from IPC (undefined -> number), adopt
	// it. Skip while a drag is in progress so we don't clobber the live value.
	// `width` is intentionally NOT a dep — including it would re-run on every
	// drag tick and fight the local state.
	useEffect(() => {
		if (dragRef.current) return;
		if (persistedWidth !== undefined && persistedWidth !== width) {
			setWidth(persistedWidth);
		}
	}, [persistedWidth]);

	useEffect(() => {
		document.documentElement.style.setProperty(SIDEBAR_WIDTH_VAR, `${width}px`);
	}, [width]);

	const computeMax = () =>
		Math.min(560, Math.floor(window.innerWidth * 0.5));

	const onPointerDown = (e: ReactPointerEvent<HTMLDivElement>) => {
		e.preventDefault();
		dragRef.current = { startX: e.clientX, startWidth: width };
		e.currentTarget.setPointerCapture(e.pointerId);
		document.body.style.userSelect = "none";
		document.body.style.cursor = "ew-resize";
	};
	const onPointerMove = (e: ReactPointerEvent<HTMLDivElement>) => {
		const d = dragRef.current;
		if (!d) return;
		const max = computeMax();
		// Round to int — clientX is fractional on high-DPI displays, and we
		// persist this value through a Zod `int()` schema on pointer-up.
		const next = Math.round(
			Math.min(
				max,
				Math.max(SIDEBAR_MIN_WIDTH, d.startWidth + (e.clientX - d.startX)),
			),
		);
		setWidth(next);
	};
	const endDrag = (e: ReactPointerEvent<HTMLDivElement>) => {
		if (!dragRef.current) return;
		dragRef.current = null;
		e.currentTarget.releasePointerCapture(e.pointerId);
		document.body.style.userSelect = "";
		document.body.style.cursor = "";
		// Single IPC write per drag (no-op if value unchanged).
		setPersistedWidth(width);
	};

	return (
		<>
			<div
				style={{
					width,
					flexShrink: 0,
					height: "100%",
					minHeight: 0,
					display: "flex",
					flexDirection: "column",
					background: T.sidebar,
					// Positioning context for `SidebarFooter`, which anchors itself
					// `position: absolute` to the bottom of this pane.
					position: "relative",
				}}
			>
				<SessionsList activeSessionId={activeSessionId} />
				<SidebarFooter />
			</div>
			<div
				role="separator"
				aria-orientation="vertical"
				aria-label="Resize sessions sidebar"
				onPointerDown={onPointerDown}
				onPointerMove={onPointerMove}
				onPointerUp={endDrag}
				onPointerCancel={endDrag}
				style={{
					width: 1,
					flexShrink: 0,
					cursor: "ew-resize",
					touchAction: "none",
					background: T.borderSoft,
					position: "relative",
					zIndex: 1,
				}}
			>
				<div
					style={{
						position: "absolute",
						top: -TITLE_BAR_HEIGHT,
						height: TITLE_BAR_HEIGHT,
						left: 0,
						width: 1,
						background: T.borderSoft,
						pointerEvents: "none",
					}}
				/>
				<div
					style={{
						position: "absolute",
						top: 0,
						bottom: 0,
						left: -3,
						right: -3,
					}}
				/>
			</div>
		</>
	);
}

function SessionRoute() {
	const { id } = useParams<{ id: string }>();
	return id ? (
		<FileLinkProvider sessionId={id}>
			<SessionChat sessionId={id} />
		</FileLinkProvider>
	) : null;
}
