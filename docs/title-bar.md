# Title bar

On macOS the main window uses `titleBarStyle: "hidden"` with the native traffic lights
hidden (`setWindowButtonVisibility(false)`); elsewhere it is frameless (`frame: false`). Ground Control draws its own title bar
across the top (`src/renderer/src/components/TitleBar.tsx`), so the app's dark background
reaches every corner.

- Close, minimize and full-screen buttons sit where the macOS traffic lights normally are.
  They gray out while the window is unfocused; hovering the group shows their colors and
  glyphs, focused or not.
- Close goes through the normal window close, so the "sessions still active" quit prompt
  still applies. Minimize does nothing in full screen. The green button toggles full
  screen; Option-click zooms instead.
- Double-clicking the bar is handled natively by macOS through the hidden title bar, so it
  follows the "double-click a window's title bar" setting. There is no JS double-click
  handler: drag regions never deliver mouse events to the page.
- The title shows `Ground Control v<version> · <env>` in white, and also sets
  `document.title`.
- The bar is a drag region. Any control added to it must be a `<button>` or otherwise
  opt out with `-webkit-app-region: no-drag`, or it will not receive clicks.
- While any `.modal-backdrop` is on screen the bar turns `no-drag`, so clicks on the
  backdrop over the bar reach the modal instead of dragging the window. Full-screen
  overlays must use `.modal-backdrop` to get this.
