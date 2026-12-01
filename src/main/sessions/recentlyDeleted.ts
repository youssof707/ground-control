import {
	DELETED_SESSIONS_CHANGED,
	type DeletedSessionEntry,
	type DeletedSessionSnapshot,
} from "../../shared/claude-sessions/undo";
import * as worktreesStore from "../core/store/worktrees";
import { broadcast } from "../windows";

const MAX_ENTRIES = 20;

interface StoredEntry {
	id: string;
	deletedAt: number;
	snapshot: DeletedSessionSnapshot;
}

let entries: StoredEntry[] = [];
let seq = 0;

function summarize(entry: StoredEntry): DeletedSessionEntry {
	const { session, worktreeDeleted } = entry.snapshot;
	const worktreeGone =
		!!session.worktreeId && !worktreesStore.get(session.worktreeId);
	return {
		id: entry.id,
		sessionId: session.id,
		title: session.title,
		cwd: session.cwd,
		deletedAt: entry.deletedAt,
		worktreeDeleted: !!worktreeDeleted || worktreeGone,
	};
}

function changed(): void {
	broadcast(DELETED_SESSIONS_CHANGED, list());
}

export function list(): DeletedSessionEntry[] {
	return entries.map(summarize);
}

export function push(snapshot: DeletedSessionSnapshot): void {
	entries = [
		{ id: `deleted-${++seq}`, deletedAt: Date.now(), snapshot },
		...entries.filter((e) => e.snapshot.session.id !== snapshot.session.id),
	].slice(0, MAX_ENTRIES);
	changed();
}

export function get(id: string): DeletedSessionSnapshot | undefined {
	return entries.find((e) => e.id === id)?.snapshot;
}

export function remove(id: string): void {
	const next = entries.filter((e) => e.id !== id);
	if (next.length === entries.length) return;
	entries = next;
	changed();
}
