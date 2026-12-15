# Command guide

Run `winmuxx --help` for the command list and `winmuxx <command> --help` for
arguments. Help works without the app running. Commands are grouped here by what
they affect. There are 59 commands; the table lists all of them. Two
compatibility aliases (`move-through`, `move-workspace-to-display`) are not
counted, and `exec-and-forget` is a configuration command, not a CLI
subcommand.

| Group | Commands | Notes |
| --- | --- | --- |
| Focused window | `focus`, `focus-back-and-forth`, `move`, `resize`, `swap`, `split`, `join-with`, `stack-with`, `layout`, `fullscreen`, `close`, `close-all-windows-but-current`, `macos-native-fullscreen`, `macos-native-minimize` | Use the focused window unless the command's help documents a target. `move-through` is an alias for `move`; `move-workspace-to-display` for `move-workspace-to-monitor` |
| Workspace tree | `workspace-layout`, `flatten-workspace-tree`, `balance-sizes`, `swap-with-master` | `workspace-layout` changes the whole workspace; `layout` changes the selected container. See [layouts](LAYOUTS.md) |
| Scrolling | `scrolling-focus`, `scrolling-move`, `scrolling-width`, `scrolling-center`, `scrolling-pan`, `scrolling-pin`, `scrolling-minimap` | Act on the columns of a Scrolling workspace. See [layouts](LAYOUTS.md#scrolling) |
| Workspace | `workspace`, `workspace-back-and-forth`, `project`, `move-node-to-workspace`, `move-node-to-project`, `move-workspace-to-monitor`, `move-workspace-order`, `summon-workspace` | The `move-*` commands and `summon-workspace` explicitly change ownership or placement. `move-workspace-to-monitor --swap <target>` exchanges the visible workspaces of the source and target displays instead of hiding the displaced one behind a source fallback; a force assignment on either workspace refuses it unchanged |
| Display | `focus-monitor`, `move-node-to-monitor`, `list-monitors`, `move-mouse` | A workspace switch never moves the workspace |
| Interface | `open-sidebar`, `palette` (both open the Mapa), `retile`, `undo-layout`, `scratchpad` | Detailed below and in [Mapa](MAPA.md) |
| Inspect and maintain | `state`, `list-workspaces`, `list-windows`, `list-apps`, `list-modes`, `list-exec-env-vars`, `config`, `doctor`, `ctl`, `reload-config`, `enable`, `agent` | `state` reads a versioned snapshot; see the [State API](STATE_API.md). `agent` (experimental, kept for agent-driven workflows) validates and applies agent-oriented layout JSON; see [Using AbacaMux from an agent](AGENT.md) and `winmuxx agent skill` |
| Automation | `trigger-binding`, `mode`, `subscribe`, `debug-windows` | `debug-windows` records Accessibility details; review before sharing |


## Removed project commands

Projects were removed (ADR-018); there is one flat workspace list.
`project <target>` and `move-node-to-project <target>` remain as legacy
stubs: they still parse, so old bindings load, but fail with a clear
message. `winmuxx doctor` warns about bindings that use them.

## Index bases

Every numeric index is 1-based: `focus --dfs-index 1` is the first window in
depth-first order, `focus --tab-index 1` the first tab, monitor numbers match what the UI shows, and `scrolling-focus 1` is the first column
(9 means last). Zero is rejected.

## Doctor

`winmuxx doctor` always prints its report to stdout. The exit code is
non-zero when the report contains an error — an invalid or unreadable
config file, a recorded config reload failure, or no window-control
permission at all — so scripts can gate on `winmuxx doctor` without parsing the
text. Warnings (a scoped Choose Apps grant on macOS 27.3, a missing config
file, config warnings, a conflicting window manager, unavailable
shortcuts) still exit zero. The JSON form adds `permission`
(`legacyGranted`, `legacyMissing`, `allApps`, `scoped`, `none`) and
`scopedDeniedAppBundleIds`; `accessibilityTrusted` stays as the legacy
plain-trust answer, which on 27.3 only means at least one app is allowed. To capture the
report regardless of the verdict, do not chain it with `&&` or
`set -e`; read the output and check the exit code separately.
`winmuxx doctor --json` prints the same verdict as a structured,
title-free summary (`ok`, findings, config warnings, hints, counts)
with the same exit-code rule, for agents and scripts.

## Repeat-current

`workspace <name> --repeat-current-cycle`: pressing the current
workspace's key again cycles focus through its windows (tiled order,
then floating, wrapping) instead of doing nothing. For
back-and-forth instead, use `--auto-back-and-forth`; the two flags
cannot combine.

## Marking a moment wrong

`winmuxx ctl wrong [--note <text>]` captures the moment something looks
off: it appends a title-free snapshot (workspaces, window ids, app bundle
ids, geometry, focus, monitors — never window titles, never screen
capture) to the local `diagnostics.log` and prints it. Bind it to a key
in the config so the state is recorded while it is happening.
`winmuxx ctl tour` explicitly reopens the setup tour (schematic preview
with Arrange/Skip/Undo) in Settings; existing installs otherwise never
see it again. `winmuxx doctor` reports how many moments were marked and when the
newest was, and points at the journal lines to attach to a report.

## Undo

`undo-layout` restores the focused workspace's layout to how it was before its last
layout command (`layout`, `move`, `join-with`, `resize`, `balance-sizes`,
`workspace-layout` and similar), one step at a time, up to 20 steps. It rearranges
only windows still on that workspace, and a window opened since is tiled into the
restored layout. In the menu: Arrange Windows → Window Group → Undo Layout Change.

## Retile

`retile` puts every tiled window on the showing workspaces back on its tile and
reports how many had moved ("Put 2 windows back" or "Nothing had moved"), briefly on
screen as well. It is in the menu under Arrange Windows → Retile.

It also renews the put-back budget for apps that keep moving their windows: a window
is put back at most three times in 10 seconds per tile, then left alone until that
time passes or the tile changes.

## Aliases

Compatibility aliases remain available. Use `winmuxx --help` as the live command
inventory because aliases and options can change between releases.

## Scratchpad

Enable it in Settings → Windows & Layout → Scratchpad, or open the
**Scratchpad** submenu in the menu bar and choose **Enable Scratchpad**.
Then focus a floating or tiled window and choose **Stash Window** or use **Stash**
on its hover bar. Settings → Shortcuts → Scratchpad lists the four commands
to bind; `winmuxx doctor` warns when it is enabled with no binding, or bound
while disabled.

**Toggle Scratchpad** shows the next stashed window on the focused workspace.
Press it again to hide that window and move it to the back of the queue. A
workspace can show one scratchpad window at a time. Switching away hides it.
**Tile Here** releases the shown window as a tile on the current workspace.
**Return to Home Workspace** releases it as a float at home.

Stashing a tiled window frees its tile after parking is confirmed. Windows in
tab groups, tiled windows in a Tabbed workspace, and native fullscreen
windows are ineligible (a floating window there can still be stashed). Scratchpad membership
lasts until WinMuxX restarts or you disable it. The existing recovery journal
retains recoverable frames. Bind or run `scratchpad stash`, `scratchpad toggle`,
`scratchpad tile-here`, or `scratchpad return`.
