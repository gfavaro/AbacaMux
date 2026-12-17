# Menu bar, diagnostics and recovery

The menu starts with **Go to Workspace**, **Send Window To**, and **Arrange Windows**.
The first two group workspace destinations by display and show configured shortcuts.
Sending leaves you on the current workspace unless you choose **Move and Follow**.
Arrange Windows collects layout choices, float or tile, fullscreen, and resize.
Directional movement and other commands live under **Commands**.


The status item, the native menu, `winmuxx doctor`, and how WinMuxX restores your windows after a restart or crash.

## Menu-bar indicator

Settings → Appearance → Menu bar offers Icon, Workspace or All displays.
Workspace follows the focused monitor and shows the label initial, or the
workspace number when there is no label. All displays lists the workspace each
display shows, main display first, with the focused one in bold, beside the
focused workspace's layout icon. Icon supports color or monochrome appearance.
Clicking the status item opens the native action menu.
Settings saves these choices to TOML:

```toml
[menu-bar]
indicator = 'icon'          # icon, workspace or all-displays
icon-appearance = 'color'  # color or monochrome
```

## The menu

Below Go to Workspace, Send Window To and Arrange Windows, the menu offers
Commands (Focus, Move Window, Join With, Resize, Window Grouping with Undo
Layout Change, floating rules and toggles; Display and Mode submenus appear
only when there is more than one choice) and Scratchpad. Settings, Keyboard
Shortcuts, Open Config, Diagnostics, Pause/Resume Window Management and Quit
stay directly accessible; Reload Config lives under Commands. Maintenance tools live in Settings or the CLI.

Shortcuts come from the effective configuration for the active mode, and the menu
updates whenever it opens. Actions without shortcuts remain clickable.

## Workspace layouts

`workspace-layout dwindle master` selects workspace modes and `workspace-layout tabbed`
shows every window as a tab. `layout` acts on a container, and `%{workspace-layout}`
reports the workspace mode. Master mode arranges each top-level group as a whole,
keeping nested splits and tabs; `workspace-layout dwindle` restores the default
arrangement. See [layouts](LAYOUTS.md#tabbed).

## Diagnostics

Run `winmuxx doctor` to inspect the loaded config path, file validation, effective
default layout, window-control permission, monitors, conflicting window managers and per-app
AX latency. It uses the same generator as the app and changes nothing.
The report always prints to stdout; the exit code is non-zero when the report
contains an error (invalid or unreadable config file, a recorded reload
failure, or no window-control permission at all), while warnings — including
a scoped Choose Apps grant, with the unauthorized running apps named — still
exit zero.
Review local paths and app names before sharing a report. Upcoming work is in
[the roadmap](ROADMAP.md).

## Recovery

After an interrupted session, the menu can offer **Recover N Windows from Previous Session…**.
Recovery pauses tiling and restores the original positions and sizes recorded before WinMux moved
the windows. It validates the owning app's process and launch identity, skips disconnected displays
and native fullscreen/minimized windows, and retains failed entries for another attempt. Turn
**Enabled** back on to resume tiling. The recovery journal is separate from the saved managed layout.

When disabling tiling or quitting, WinMuxX retries failed frame restorations
once after a short delay. If windows still cannot be restored during a normal
quit, it reports the count and keeps recovery entries for the next launch.

## Restarts

WinMuxX saves workspace assignments and layout during use (one second after a
change) and on normal quit. Saves run on a bounded background writer and skip
unchanged snapshots. Restarting or updating WinMuxX keeps workspace names, labels, list order, and therefore slot numbers.

State lives in `window-state.json` in the fork's Application Support directory,
with the previous valid snapshot kept as a backup.

### Matching windows

- Existing windows are verified against their app and process launch.
- After an app or computer restart, matching prefers the document URL and the AX
  window identifier. A unique nonempty title is the fallback.
- Conflicting identifiers and ambiguous matches are skipped. Changed titles can
  still match by document or identifier.
- Apps with delayed metadata are retried for up to 30 seconds, stopping if window
  placement changes.
- Apps that reopen later keep their pending assignments across WinMuxX restarts.
  WinMuxX never reopens apps or documents itself.
- Old ID-only snapshots cannot safely match reopened windows; new snapshots record
  verified identities. Diagnostics reports how many windows still await a unique
  match.

### Restoring layout

- Available windows recover their saved layout at startup. Tiled sizes follow the
  saved proportions on the current monitor.
- Floating sizes and the manual width of a lone tiled window are saved too.
  Oversized floating windows fit the screen; fullscreen and minimized windows are
  not resized.
- For 30 seconds after startup, delayed windows from the same app process also
  recover their tree slots and split ratios, unless a layout command, mouse edit
  or unrelated new window intervened. Later arrivals recover only their workspace,
  so old layouts never overwrite your current changes.
- Monitors match by display UUID, with coordinates as the fallback for older
  snapshots. Deleted workspaces discard pending assignments, and late arrivals
  respect current workspace assignments.
