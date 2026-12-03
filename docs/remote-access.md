# Remote access over Tailscale

Remote access lets the Ground Control iPhone app (`ios/`) drive this Mac. From the phone
you can watch sessions live, read transcripts, send messages (with images), queue
messages for when a turn finishes (and remove, edit or send them early), rename,
delete and interrupt sessions, answer
permission, plan and question prompts, start sessions in known folders, and fully manage
scheduled jobs: create, edit (timing, model, folder, babysitter, status and chime options),
delete, run, stop, pause, clear status and always show.

The transport is the official Tailscale apps on both devices. Ground Control bundles no
VPN code. The feature is **off by default**. While it is off, nothing runs: no socket, no
broadcast listener, no timer.

## Setup

1. Install Tailscale on the Mac and on the iPhone, and sign both in to the same tailnet.
2. In Ground Control, open Settings → Remote and turn it on. The status reads
   "Waiting for Tailscale" until the Mac has a Tailscale address, then "Listening".
3. Scan the QR code with the iPhone app. It carries a `gcremote://pair?...` link with
   the Mac's Tailscale IP, the port, the access token and the Mac's name.
4. Allow the one-time macOS firewall prompt for incoming connections.

Ports: 41751 for packaged builds, 41752 for `npm run dev`.

## Behavior

- While enabled, a 10 s watcher checks `os.networkInterfaces()`. When the Tailscale IP
  appears, changes or disappears, the server rebinds or unbinds.
- A bind failure (port in use, address gone) shows as status "error" with a message. It
  never crashes the app. The watcher retries on its next tick.
- Turning it off closes the server, destroys every SSE connection, removes the broadcast
  tap and clears the watcher.
- On quit, `stopRemoteAccess()` runs inside `will-quit`, bounded at 2 s.
- Messages sent from the phone are broadcast like desktop sends, so the desktop shows
  them too. A session that isn't live but has an SDK session id is resumed first, the
  same as the desktop composer (`lib/sendTurn.ts`).
- New sessions from the phone must use a folder from `GET /v1/workspaces`. The folder
  picker never opens. The prompt is sent as the first user message, the same as
  scheduled runs.

## Security model

- **Tailnet-only bind.** The server listens only on the Mac's Tailscale IPv4 (the first
  non-internal address in 100.64.0.0/10), never on `0.0.0.0` or the LAN.
- **Peer check.** Every request whose `remoteAddress` is outside 100.64.0.0/10 (IPv4 or
  `::ffff:`-mapped) gets 403, before auth runs.
- **Bearer token.** Every request needs `Authorization: Bearer <token>`. The token is
  32 random bytes as base64url, compared in constant time (SHA-256 digests through
  `timingSafeEqual`).
- **Token storage.** The token lives in `<dataDir>/remote_access.json`
  (`{enabled, token}`, mode 0600, atomic writes). It is not in `app_settings`. It is
  generated the first time it's needed.
- **Reset pairing** (Settings → Remote) generates a new token, then restarts the server.
  That drops every open connection and invalidates every paired phone.
- **No logging of bodies.** The remote Fastify instance runs with `logger: false` and no
  request logging, so prompts never reach the log. The body limit is 1 MB, except
  `POST /v1/sessions/:id/messages`, which allows 40 MB for image attachments. JSON bodies
  drop `__proto__` and `constructor` keys.
- SSE forwards only whitelisted channels, translated into the contract below. Nothing
  else that goes through `windows.broadcast` (terminal output, activity log, and so on)
  can reach the phone.

## HTTP contract (v1)

All JSON. Types and zod schemas live in `src/shared/remote.ts`. Errors are
`{error: string}` with 400, 401, 403, 404, 409 or 500.

| Method | Path | Body | Response |
| --- | --- | --- | --- |
| GET | `/v1/info` | | `{name, version, tailnetIp}` |
| GET | `/v1/sessions` | | `{sessions: SessionSummary[]}`, newest first, no sidequests |
| GET | `/v1/sessions/:id/transcript` | | `{items: TranscriptItem[]}` |
| POST | `/v1/sessions` | `{cwd, prompt, mode: "plan"\|"acceptEdits"}` | `{session: SessionSummary}` |
| POST | `/v1/sessions/:id/messages` | `{text?, images?: {mediaType, data}[]}` | 204 (409 if not live and not resumable) |
| GET | `/v1/sessions/:id/queue` | | `{held, items: QueuedMessage[]}` |
| POST | `/v1/sessions/:id/queue` | `{text?, images?}` | `{item: QueuedMessage}` (409 if the session isn't running) |
| DELETE | `/v1/sessions/:id/queue/:messageId` | | 204 (404 if it already left the queue) |
| POST | `/v1/sessions/:id/queue/:messageId/take` | | `{text, images}`, removed from the queue |
| POST | `/v1/sessions/:id/queue/:messageId/send` | | 204, removed from the queue and sent now |
| PATCH | `/v1/sessions/:id` | `{title}` | 204 |
| DELETE | `/v1/sessions/:id` | | 204 |
| PUT | `/v1/sessions/:id/babysit` | `{config: BabysitConfig \| null}` | `{session: SessionSummary}` |
| POST | `/v1/sessions/:id/interrupt` | | 204 |
| GET | `/v1/sessions/:id/git` | | `{git: {branch, head, changed} \| null}`, null when the checkout isn't a git repo |
| GET | `/v1/permissions` | | `{requests: PermissionRequest[]}` |
| POST | `/v1/permissions/:requestId` | `{behavior: "allow", answers?}` or `{behavior: "deny", message?}` | 204 |
| GET | `/v1/workspaces` | | `{workspaces: {cwd, folderName}[]}` |
| GET | `/v1/schedules` | | `{schedules: ScheduleSummary[]}` |
| GET | `/v1/schedules/defaults` | | `{defaultModel, defaultBabysit, defaultCwd}` |
| GET | `/v1/models` | | `{models: {value, displayName, description}[]}` |
| POST | `/v1/schedules` | `ScheduleInput` | `{schedule: ScheduleSummary}` (409 on validation failure) |
| PUT | `/v1/schedules/:id` | `ScheduleInput` | `{schedule: ScheduleSummary}` |
| DELETE | `/v1/schedules/:id` | | 204 |
| POST | `/v1/schedules/:id/run` | | 204 |
| POST | `/v1/schedules/:id/stop` | | 204 (409 if it has no session) |
| POST | `/v1/schedules/:id/clear-status` | | 204 |
| POST | `/v1/schedules/:id/always-show` | `{alwaysShowStatus}` | 204 |
| POST | `/v1/schedules/:id/enabled` | `{enabled}` | 204 (409 if the time has passed) |
| GET | `/v1/events` | | SSE stream |

- `SessionSummary = {id, title, status, mode, cwd, folderName, model, updatedAt,
  pendingPermissions, isScheduled, group, worktree, babysit}`.
  - `babysit` is the session's live babysitter config, or null when it isn't babysat.
    Setting it from the phone goes through the same path as the desktop Babysitter modal
    (`null` or an all-off config stops it), and `babysit:changed` pushes a `session` event.
  - `group` is `{id, name, color, createdAt}` or null, and `worktree` is
    `{id, name, baseDir, color}` or null. The phone uses them to bucket sessions like the
    desktop sidebar: groups win over worktrees, worktrees over folders. Folder and
    worktree buckets sort by label, then groups newest first.
- Messages need text or at least one image (up to 8). Images are base64 `image/jpeg`,
  `image/png`, `image/gif` or `image/webp`, and become SDK image blocks ahead of the
  text, like the desktop composer. The phone downscales them to 1568 px first.
- Rename uses the same path as the desktop (`renameSessionById`). Titles over 200 chars
  are cut to 200 instead of rejected. It locks the title and broadcasts `session:patch`. Delete uses `deleteSessionById` with the
  on-delete hook, like a desktop delete, but there's no undo from the phone. Sidequests
  404 for both.
- `TranscriptItem = {id, ts, kind: "user"|"assistant"|"thinking"|"tool"|"marker", text,
  toolName?, toolSummary?, isError?, images?}`.
  - `user` items keep an `[Image]` line per image in `text` and carry base64 `images`
    (`{mediaType, data}`, jpeg/png/gif/webp only). The phone renders them in the bubble
    and falls back to an "N images" label when `images` is missing.
  - Subagent traffic, injected user prose, system and result rows are dropped.
  - `tool` items carry `toolName` and `toolSummary`. The summary is the main argument
    (`file_path`, `command`, `pattern`, `url`, `query`, `path` or `description`),
    whitespace-collapsed and capped at 200 chars.
  - In the transcript, a failed `tool_result` sets `isError` and the error text on its
    tool item. Over SSE, it arrives as its own `tool` item with `isError: true`.
  - Interrupts and the model-switch resume turn become `marker` items.
- The message queue is the desktop composer's queue (`useQueuedMessagesStore`). The
  renderer stays the owner and keeps flushing it (`useQueuedMessageFlusher`), so a
  message queued on the phone shows as a chip on the Mac and the reverse.
  - `useRemoteQueueBridge` mirrors every non-sidequest queue to main over `queue:sync`
    (and `queue:reset` on load). Main keeps the mirror in `remote/queueMirror.ts`.
  - Phone enqueues and removals are sent to the window as `queue:remoteEnqueue` and
    `queue:remoteCancel`. Queuing needs the session to be running, like the desktop.
  - `QueuedMessage = {id, text, imageCount, queuedAt, error}`. `held` is true after a
    Stop, until the next turn starts. `take` returns the full text and images so the
    phone can put them back in its message box.
- `PermissionRequest = {requestId, sessionId, toolName, input, kind}`. `kind` is `plan`
  for `ExitPlanMode` (`input.plan` is the markdown), `question` for `AskUserQuestion`
  (`input.questions`), else `tool`.
- Permission decisions go through `PermissionBroker.respond()`:
  - Allowing a question needs `answers` (`{[question]: label}`). They're merged into
    `updatedInput` as `{...input, answers}`, like the desktop card.
  - Allowing a plan or a tool sends a plain allow. "Always allow" is never set remotely.
  - Deny without a message defaults to "Keep planning — don't exit plan mode yet." for
    plans, "Stopped by user." for questions and "Denied by user" for tools.
- `ScheduleSummary = {id, name, enabled, timingLabel, nextRunAt, lastStatus, lastRunAt,
  running, title, prompt, cwd, folderName, model, kind, babysit, alwaysShowStatus,
  chimeOnYellow, chimeOnRed, sessionId, lastSkipReason, lastError, group}`. `timingLabel` uses
  `formatScheduleKind` from `src/shared/scheduleFormat.ts` (shared with the renderer).
  `sessionId` is the schedule's one session (its latest run). `group` is
  `{id, name, color, createdAt}` or null. `/v1/schedules` returns jobs in the desktop
  modal's order (`scheduleSections` in `src/shared/scheduleGroups.ts`): ungrouped first,
  then each group newest first, each in its dragged order. The iPhone app keeps that
  order and shows each job as its own card, under a collapsible label per group (collapse state is local to the phone).
  Grouping and reordering are desktop-only.
- `ScheduleInput = {title?, prompt, cwd, model?, kind, babysit?, alwaysShowStatus?,
  chimeOnYellow?, chimeOnRed?}`. `kind` and `babysit` use the same shapes as the stored
  schedule. Create and update go through `scheduleMutations.ts`, like the desktop form. A
  create without `babysit` copies the app's default babysit config. Stop calls
  `SessionManager.stopScheduledRun` on the schedule's session.
- The iPhone app hides scheduled sessions from its Sessions tab. They open from the
  schedule's own page on the Schedules tab.

### Events (`GET /v1/events`)

`text/event-stream`. Each event is a `data: {type, ...}` line. A `: ping` comment is sent
every 15 s.

| Broadcast channel | Event |
| --- | --- |
| `session:started`, `status`, `patch`, `done`, `errored`, `cancelled`, `usage_limit` | `{type: "session", session}` (plus `schedules` for scheduled sessions) |
| `session:message` | `{type: "transcript", sessionId, item}` per projected item |
| `permission:request`, `permission:resolved` | `{type: "permissions", requests}` (full list) |
| `schedules:changed` | `{type: "schedules", schedules}` |
| `state:changed` | `{type: "resync"}` |
| queue mirror change | `{type: "queue", sessionId, held, items}` |

There is no dedicated deletion channel, so deletes arrive as `resync`. The
`sessionRemoved` event type exists in the contract but is not emitted yet.

## Settings IPC

- `remote:getState` returns `RemoteState = {enabled, status: "off"|"waiting"|"listening"|"error",
  tailnetIp, port, error, pairing: {url, qrDataUrl} | null}`.
- `remote:setEnabled(boolean)` and `remote:resetPairing()` both return the new state.
- `remote:changed` pushes `RemoteState` on every change.
- `pairing` is only set while listening. The QR is a data URL made in main with `qrcode`.

## Code

- `src/main/remote/`
  - `index.ts`: `initRemoteAccess` and `stopRemoteAccess`.
  - `controller.ts`: the state machine, watcher and teardown.
  - `queueMirror.ts`: main's copy of the renderer's message queues.
  - `server.ts`: the Fastify instance and the auth hook.
  - `routes/`, `events.ts`, `projection.ts`, `views.ts`, `store.ts`, `tailnet.ts`,
    `auth.ts`, `pairing.ts`, `ipc.ts`, `runtimeDeps.ts`, `types.ts`, `httpError.ts`.
- `src/shared/remote.ts`: the contract.
- `src/renderer/src/features/remote-access/`: the Settings panel.

## How to remove

1. Delete `src/main/remote/`, `src/renderer/src/features/remote-access/`, `ios/`,
   `src/shared/remote.ts` and this file.
2. Revert the hooks:
   - `src/main/index.ts`: the `initRemoteAccess(getSessionsRuntime())` call, the
     `stopRemoteAccess()` race in `will-quit`, `REMOTE_STOP_TIMEOUT_MS`, and the imports.
   - `src/main/windows.ts`: `addBroadcastTap` and the tap loop in `broadcast`.
   - `src/main/ipc/sessionsHandlers.ts`: `SessionsRuntime`, `getSessionsRuntime()` and
     the `sessionsRuntime = ...` assignment.
   - `src/main/sessions/PermissionBroker.ts`: `respond()`.
   - `src/preload/index.ts` and `src/preload/index.d.ts`: the `remote` namespace.
   - `SettingsModal.tsx` and `useSettingsModalStore.ts`: the "Remote" tab.
   - `package.json`: `qrcode` and `@types/qrcode`.
3. These can stay, because they're plain refactors that don't depend on the feature:
   - `setScheduleEnabled` in `src/main/sessions/scheduleMutations.ts`, which
     `schedulesHandlers.ts` now calls.
   - `src/shared/scheduleFormat.ts`, which the renderer's `lib/scheduleFormat.ts`
     re-exports.
4. Optionally delete `<dataDir>/remote_access.json`.
