# Roadmap

What is still open. Everything else is shipped.

| Priority | Work | Done when |
| --- | --- | --- |
| 1 | Display topology | Real dock, undock, reconnect and three-display runs keep explicit ownership and one secondary workspace per display; ordinary navigation never relocates workspaces |
| 2 | Recovery and sizing | Crash recovery with real windows, delayed restoration, learned minima, nested dwindle, tab groups and overflow |
| 3 | Native Settings and Mapa | Manual keyboard and accessibility, save and conflict, compact layout, appearance and explicit show-on-display checks |
| 4 | App and system compatibility | Windows App and Electron accessibility, Cmd-Tab and Dock with several windows, Mission Control, focus-follows-mouse, permission transitions |
| 5 | Test isolation | Isolate native window registries, UI singletons and refresh and persistence adapters so the suite can run in parallel |
| 6 | Notch-aware chrome | Every overlay respects the notch on a notched MacBook and only the menu bar on an external display; verified on both. Audit 2026-12-13: tiling already lays out in `Monitor.visibleRect` (from `NSScreen.visibleFrame`, which excludes the notch-height menu bar), and HoverBar, Notice/ModeHint HUDs and the scrolling minimap already place from visible frames. The Mapa was the gap — fullscreen panel with uniform padding — and now insets its content below the visible frame. Tab strips and borders derive from window/content frames inside `visibleRect`, so they inherit the same clearance; the Mapa additionally reserves the menu-bar height under auto-hide. Remaining: live verification on both displays (notched MacBook + external, auto-hide on/off, scaled resolutions) — nothing reads `safeAreaInsets`/`auxiliaryTopLeftArea` yet, and no code path needs them while chrome anchors to visible frames |

Record remote CI and physical runtime checks separately from local test results.

Not planned: fixed grids.
