import { useCallback } from "react";
import type { WorktreeColor } from "@shared/schemas/worktrees";
import { useSessionGroupsStore } from "../stores/useSessionGroupsStore";
import { GroupEditModal } from "./GroupEditModal";

export function RenameGroupModal({
	groupId,
	onClose,
}: {
	groupId: string | null;
	onClose: () => void;
}) {
	const group = useSessionGroupsStore((s) =>
		groupId ? s.groups[groupId] : undefined,
	);
	const upsert = useSessionGroupsStore((s) => s.upsert);

	const save = useCallback(
		async (name: string, color: WorktreeColor) => {
			if (!group) return;
			await window.claude.updateGroup({ groupId: group.id, name, color });
			upsert({ ...group, name, color });
		},
		[group, upsert],
	);

	return <GroupEditModal group={group} onSave={save} onClose={onClose} />;
}
