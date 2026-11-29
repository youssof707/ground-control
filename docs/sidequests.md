# Sidequests

A sidequest is a side conversation forked from a main session (Cmd+S), shown in the
right-hand panel. At most one per main session.

## Storage

A sidequest is a normal row in `claude_sessions.json` with `sidequestParentId` set to the
main session's id (and `sidequestForkMessageId` set to the parent reply it branched at).
That field is the only thing that makes it a sidequest:

- `sessions:list` returns sidequest rows too. The renderer routes rows with
  `sidequestParentId` into `useSidequestsStore` instead of the sidebar.
- While `sidequestParentId` is set, main broadcasts the run on `sidequest:*` channels
  instead of `session:*`, so it never shows in the sidebar, inbox, or badges.
- Messages, mode, model, usage and the SDK session id are persisted like any session,
  so a sidequest survives app restarts. On boot `SessionManager.restoreSidequests`
  re-links each row to its parent. Rows whose parent is gone, and older duplicates for
  the same parent, are wiped.
- After a restart the sidequest's SDK loop is not running. The first send resumes it
  (`session:resume`) when it has a Claude reply on disk; otherwise it re-forks from the
  parent's latest reply.

## Clear, delete, detach

- **Clear** wipes the sidequest completely: its row is deleted and its SDK transcript in
  `~/.claude/projects` is removed, unless another session's messages still reference it
  (a sidequest reply forked into a session with Fork).
- **Deleting the main session** wipes its sidequest the same way.
- **Detach** turns the sidequest into an independent session without interrupting it.
  Main clears `sidequestParentId`, moves it into the parent's sidebar group, attaches it
  to the parent's worktree, and from then on broadcasts on `session:*`. The renderer moves
  its transcript into the sessions store on `sidequest:detached`, and the panel closes.
  The SDK loop, background tasks, pending permission prompts, queued messages and the
  composer draft all carry over because the session id does not change.
  Detach is only allowed once the sidequest has a user or assistant message (the panel
  disables the button and main's handler refuses otherwise).
- Sidequest titles are `Sidequest: <parent title>`, never with the prefix doubled
  (`sidequestTitle` in `src/shared/claude-sessions/sidequest.ts`), including when the
  parent is itself a detached sidequest.
- Wiping a sidequest that never wrote an SDK transcript is a quiet no-op for the
  transcript.
