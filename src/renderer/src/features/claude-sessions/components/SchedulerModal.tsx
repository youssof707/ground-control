import { useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import type { Schedule } from "@shared/schemas/schedules";
import { useBackdropDismiss } from "../../../components/useBackdropDismiss";
import { T } from "../../../design/tokens";
import { useSchedulerModalStore } from "../stores/useSchedulerModalStore";
import { useSchedulesStore } from "../stores/useSchedulesStore";
import {
	ScheduleFormFields,
	draftFromSchedule,
	validateDraft,
	type ScheduleDraft,
} from "./ScheduleForm";
import { SchedulesPanel } from "./SchedulesPanel";
import { ModelPickerModal } from "./ModelPickerModal";
import { GroupPickerModal, type NewGroupInput } from "./GroupPickerModal";
import { GroupEditModal } from "./GroupEditModal";
import { placeSchedule } from "../lib/schedulePlacement";
import { sortScheduleGroups } from "@shared/scheduleGroups";
import type { WorktreeColor } from "@shared/schemas/worktrees";

const NOW_TICK_MS = 30_000;

type View =
	| { kind: "list" }
	| { kind: "create" }
	| { kind: "edit"; schedule: Schedule };

function useNowTick(intervalMs: number): number {
	const [now, setNow] = useState(() => Date.now());
	useEffect(() => {
		const timer = setInterval(() => setNow(Date.now()), intervalMs);
		return () => clearInterval(timer);
	}, [intervalMs]);
	return now;
}

function errorMessage(err: unknown): string {
	const raw = err instanceof Error ? err.message : String(err);
	return raw.replace(/^Error invoking remote method '[^']+': Error: /, "");
}

export function SchedulerModal() {
	const isOpen = useSchedulerModalStore((s) => s.isOpen);
	const close = useSchedulerModalStore((s) => s.close);
	const editScheduleId = useSchedulerModalStore((s) => s.editScheduleId);
	const editSchedule = useSchedulesStore((s) =>
		editScheduleId ? s.byId[editScheduleId] : undefined,
	);
	if (!isOpen) return null;
	return (
		<SchedulerDialog
			key={editSchedule?.id ?? "list"}
			onClose={close}
			directEdit={editSchedule}
		/>
	);
}

function SchedulerDialog({
	onClose,
	directEdit,
}: {
	onClose: () => void;
	directEdit?: Schedule;
}) {
	const [view, setView] = useState<View>(() =>
		directEdit ? { kind: "edit", schedule: directEdit } : { kind: "list" },
	);
	const [draft, setDraft] = useState<ScheduleDraft>(() =>
		draftFromSchedule(directEdit),
	);
	const [busy, setBusy] = useState(false);
	const [modelPickerOpen, setModelPickerOpen] = useState(false);
	const [groupingId, setGroupingId] = useState<string | null>(null);
	const [editingGroupId, setEditingGroupId] = useState<string | null>(null);
	const groups = useSchedulesStore((s) => s.groups);
	const byId = useSchedulesStore((s) => s.byId);
	const overlayOpen =
		modelPickerOpen || groupingId !== null || editingGroupId !== null;
	const overlayOpenRef = useRef(false);
	overlayOpenRef.current = overlayOpen;
	const [error, setError] = useState<string | null>(null);
	const now = useNowTick(NOW_TICK_MS);
	const navigate = useNavigate();
	const openCreate = () => {
		setDraft(draftFromSchedule());
		setError(null);
		setView({ kind: "create" });
	};
	const openEdit = (schedule: Schedule) => {
		setDraft(draftFromSchedule(schedule));
		setError(null);
		setView({ kind: "edit", schedule });
	};
	const backToList = () => {
		if (busy) return;
		if (directEdit) {
			onClose();
			return;
		}
		setError(null);
		setView({ kind: "list" });
	};
	const openSession = (sessionId: string) => {
		navigate(`/sessions/${sessionId}`);
		onClose();
	};

	const joinGroup = async (groupId: string) => {
		if (!groupingId) return;
		await placeSchedule(groupingId, groupId);
	};
	const createGroup = async (input: NewGroupInput) => {
		if (!groupingId) return;
		const group = await window.claude.createScheduleGroup(input);
		useSchedulesStore.getState().upsertGroup(group);
		await placeSchedule(groupingId, group.id);
	};
	const saveGroup = async (name: string, color: WorktreeColor) => {
		const group = editingGroupId ? groups[editingGroupId] : undefined;
		if (!group) return;
		await window.claude.updateScheduleGroup({ groupId: group.id, name, color });
		useSchedulesStore.getState().upsertGroup({ ...group, name, color });
	};

	const validation = validateDraft(draft);
	const canSave = view.kind !== "list" && validation.ok && !busy;

	const save = async () => {
		if (view.kind === "list" || !validation.ok || busy) return;
		setBusy(true);
		setError(null);
		try {
			if (view.kind === "create") {
				const created = await window.claude.createSchedule(validation.input);
				useSchedulesStore.getState().upsert(created);
			} else {
				const updated = await window.claude.updateSchedule({
					id: view.schedule.id,
					...validation.input,
				});
				useSchedulesStore.getState().upsert(updated);
			}
			if (directEdit) {
				onClose();
				return;
			}
			setView({ kind: "list" });
		} catch (err) {
			setError(errorMessage(err));
		} finally {
			setBusy(false);
		}
	};

	const submitRef = useRef<(() => void) | null>(null);
	submitRef.current = canSave ? () => void save() : null;
	const escapeRef = useRef<() => void>(() => {});
	escapeRef.current = view.kind === "list" ? onClose : backToList;

	useEffect(() => {
		const handler = (e: KeyboardEvent) => {
			if (overlayOpenRef.current) return;
			if (e.key === "Escape") {
				e.preventDefault();
				e.stopPropagation();
				escapeRef.current();
				return;
			}
			if (e.key === "Enter" && e.metaKey && !e.ctrlKey && !e.altKey) {
				if (!submitRef.current) return;
				e.preventDefault();
				e.stopPropagation();
				submitRef.current();
			}
		};
		window.addEventListener("keydown", handler, true);
		return () => window.removeEventListener("keydown", handler, true);
	}, []);

	const backdropProps = useBackdropDismiss(
		busy || overlayOpen ? undefined : onClose,
	);

	const title =
		view.kind === "list"
			? "Scheduled Jobs"
			: view.kind === "create"
				? "New scheduled job"
				: "Edit scheduled job";

	return (
		<>
			<div className="modal-backdrop" {...backdropProps}>
				<div
					className="modal-card"
					role="dialog"
					aria-modal="true"
					aria-labelledby="scheduler-title"
					style={{
						width: "min(560px, calc(100vw - 32px))",
						height: "min(640px, calc(91vh - 24px))",
						alignSelf: "flex-start",
						marginTop: "9vh",
						display: "flex",
						flexDirection: "column",
						overflow: "hidden",
						boxSizing: "border-box",
					}}
				>
					<h2 id="scheduler-title" className="modal-title" style={{ margin: 0 }}>
						{title}
					</h2>

					<div
						style={{
							margin: "14px -22px 0",
							borderBottom: `0.5px solid ${T.border}`,
						}}
					/>

					<div
						style={{
							flex: 1,
							minHeight: 0,
							overflowY: "auto",
							margin: "0 -22px",
							padding: "18px 22px 4px",
						}}
					>
						{view.kind !== "list" ? (
							<ScheduleFormFields
								value={draft}
								onChange={setDraft}
								onPickModel={() => setModelPickerOpen(true)}
								disabled={busy}
							/>
						) : (
							<SchedulesPanel
								now={now}
								onEdit={openEdit}
								onOpenSession={openSession}
								onAddToGroup={(schedule) => setGroupingId(schedule.id)}
								onEditGroup={setEditingGroupId}
								onError={setError}
							/>
						)}
					</div>

					{error ? (
						<div className="modal-error" style={{ marginTop: 10 }}>
							{error}
						</div>
					) : null}

					<div
						className="modal-actions"
						style={{
							margin: "0 -22px",
							padding: "14px 22px 0",
							borderTop: `0.5px solid ${T.borderSoft}`,
						}}
					>
						{view.kind === "list" ? (
							<>
								<button
									className="btn btn-primary"
									onClick={openCreate}
									style={{ marginRight: "auto" }}
								>
									New scheduled job
								</button>
								<button className="btn" onClick={onClose}>
									Done
								</button>
							</>
						) : (
							<>
								<button className="btn" onClick={backToList} disabled={busy}>
									Cancel
								</button>
								<button
									className="btn btn-primary"
									onClick={() => void save()}
									disabled={!canSave}
								>
									{busy ? (
										<span className="asyncy-btn-spinner" aria-hidden />
									) : view.kind === "create" ? (
										"Create"
									) : (
										"Save"
									)}
								</button>
							</>
						)}
					</div>
				</div>
			</div>
			<GroupPickerModal
				key={groupingId ?? "closed"}
				open={groupingId !== null}
				groups={sortScheduleGroups(Object.values(groups))}
				countLabel={(groupId) => {
					const count = Object.values(byId).filter(
						(s) => s.groupId === groupId,
					).length;
					return `${count} job${count === 1 ? "" : "s"}`;
				}}
				onJoin={joinGroup}
				onCreate={createGroup}
				onClose={() => setGroupingId(null)}
			/>
			<GroupEditModal
				group={editingGroupId ? groups[editingGroupId] : undefined}
				onSave={saveGroup}
				onClose={() => setEditingGroupId(null)}
			/>
			<ModelPickerModal
				open={modelPickerOpen}
				effectiveModel={draft.model}
				subtitle="Used for every run of this scheduled job."
				focusComposerAfterSelect={false}
				onSelect={(model) => setDraft((d) => ({ ...d, model }))}
				onClose={() => setModelPickerOpen(false)}
			/>
		</>
	);
}
