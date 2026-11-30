# Keyboard shortcuts

Source of truth for app shortcuts. Update when one is added, changed, or removed.

- `Cmd+N` — new session in the open session's folder (an existing draft is moved there); with no session open, the last-used workspace
- `Cmd+S` — open a side quest
- `Cmd+K` — open the shortcut menu
- `Cmd+R` — quote selection into the composer
- `Ctrl+C` — interrupt the running turn (side quest if focused there, else active session; denies a pending permission prompt)
- `Cmd+P` — toggle plan ⇄ auto-edit (composer focused)
- `Enter` — send when idle; mid-turn, queue. Enter again on an empty composer pops the last queued message (if queued <30s ago) and sends it immediately, leaving earlier queued messages in place
- `Cmd+D` — start/stop dictation
- `Cmd+Shift+B` — Babysitter modal for the active session
- `Cmd+Enter` — save in the Babysitter modal
- `Cmd+Enter` — send review comments to the composer in the source control modal (no comment box or text field focused)
- `Enter` — commit from the source control commit dialog; `Cmd+Enter` adds a new line to the message
- `Cmd+Shift+S` — Scheduled Jobs modal
- `Cmd+M` — model picker (if the composer has text, the pick applies to the next message; while Claude is asking a question or waiting on plan approval, it applies once you respond)
- Letter keys in the model picker — pick the model with that badge letter
- `Cmd+Shift+T` — restore the last deleted / handed-off session
- `Cmd+Shift+H` — hand off the active session using its last assistant message
- `Cmd+Delete` — delete the active session (not while a text field is focused)
- `Cmd+Q` — does nothing; quit from the app menu or the Dock instead
