import { useCallback, useMemo } from "react";
import { useSessionGroupsStore } from "../stores/useSessionGroupsStore";
import { useSessionsStore } from "../stores/useSessionsStore";
import { GroupPickerModal, type NewGroupInput } from "./GroupPickerModal";

export function AddToGroupModal({
	sessionId,
	onClose,
}: {
	sessionId: string | null;
	onClose: () => void;
}) {
	const groups = useSessionGroupsStore((s) => s.groups);
	const sessions = useSessionsStore((s) => s.sessions);

	const sortedGroups = useMemo(
		() =>
			Object.values(groups).sort(
				(a, b) => b.createdAt - a.createdAt || b.id.localeCompare(a.id),
			),
		[groups],
	);

	const memberCounts = useMemo(() => {
		const counts: Record<string, number> = {};
		for (const s of Object.values(sessions)) {
			if (s.groupId) counts[s.groupId] = (counts[s.groupId] ?? 0) + 1;
		}
		return counts;
	}, [sessions]);

	const countLabel = useCallback(
		(groupId: string) => {
			const count = memberCounts[groupId] ?? 0;
			return `${count} session${count === 1 ? "" : "s"}`;
		},
		[memberCounts],
	);

	const join = useCallback(
		async (groupId: string) => {
			if (!sessionId) return;
			await window.claude.setSessionGroup(sessionId, groupId);
		},
		[sessionId],
	);

	const create = useCallback(
		async (input: NewGroupInput) => {
			if (!sessionId) return;
			const g = await window.claude.createGroup(input);
			useSessionGroupsStore.getState().upsert(g);
			await window.claude.setSessionGroup(sessionId, g.id);
		},
		[sessionId],
	);

	return (
		<GroupPickerModal
			key={sessionId ?? "closed"}
			open={sessionId != null}
			groups={sortedGroups}
			countLabel={countLabel}
			onJoin={join}
			onCreate={create}
			onClose={onClose}
		/>
	);
}
