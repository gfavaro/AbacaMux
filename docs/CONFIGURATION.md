# Configuration

For TOML editor completion, use the checked-in
[WinMuxX JSON Schema](schemas/winmuxx.schema.json) with a TOML editor that
supports JSON Schema. Keep the schema beside your local documentation or use its
raw GitHub URL after publication. It describes common field types and choices;
WinMuxX's parser and runtime remain authoritative for command strings, monitor
selectors and cross-field rules. The parser rejects unknown keys; the schema
adds editor completion and earlier feedback.

The schema is Draft 2020-12. To run the same fixture check used by `make check`,
install the pinned Python dependencies into a local virtual environment:

```sh
python3 -m venv .deps/config-schema
./.deps/config-schema/bin/pip install --requirement requirements-schema.txt
./.deps/config-schema/bin/python script/test_config_schema.py
```

For Visual Studio Code with the [Even Better TOML extension](https://marketplace.visualstudio.com/items?itemName=tamasfe.even-better-toml),
associate the local schema from workspace settings (adjust the path if your config lives elsewhere):

```json
{
  "evenBetterToml.schema.associations": {
    "(^|[/\\\\])winmux\\.toml$": "./docs/schemas/winmuxx.schema.json"
  }
}
```

For example, `default-root-container-layout = "tiles"` receives completion,
while `default-root-container-layout = "grid"` is flagged because `grid` is
not a supported layout. This is editor assistance; `winmuxx doctor` and the
application parser remain authoritative.

The loaded TOML file is the source of behavior and appearance preferences.
Settings edits that file, validates it and reloads the app. Raw edits and Settings
changes use the same configuration fields. `winmuxx doctor` reports the loaded
path; `winmuxx reload-config --dry-run --no-gui` validates without writing or
publishing changes. The default file is `~/.config/winmuxx/winmux.toml`.

## Defaults

Defaults have a single source of truth in the code; the starter/reference
config (`resources/default-config.toml`) mirrors them, and a parity test
keeps the two in sync. Removing a TOML key restores its default — the same
value the starter file shows. In particular, a config that omits these keys
gets: `auto-reload-config = true`, `auto-add-new-windows-to-tab-group = true`,
gaps of 8 (inner) and 12 (outer) on every side, and
`workspace-swipe.enabled = true`. The legacy `[workspace-sidebar]` table
still parses (labels and chrome keys apply; no panel is created). Partial tables fall back per key, so a lone
`[gaps] inner.horizontal` keeps the other canonical gaps; set values to `0`
explicitly for borderless tiling.

The starter file also seeds content that is not a default: the
`[mode.main.binding]` shortcuts. Removing those keys leaves them unset
rather than restoring the seed. `config-version = 2` is likewise starter
content; a file without it is read as version 1.

## Persistent workspaces

Use names in the order you want to see them:

```toml
config-version = 2
persistent-workspaces = ['1', '3', '5', '7', 'Code']
```

These workspaces remain available when empty and display their configured
names verbatim. Workspace labels in `[workspace-sidebar.workspace-labels]`
override the displayed label, except a numeric-only label, which is ignored.
Automatic workspaces are numbered by position among themselves (ADR-017),
independently of persistent numeric names. Active displays retain a usable
workspace, and a visible temporary blank remains usable until you leave it.
Other unneeded empty workspaces are collected. Hidden/minimized live windows and
startup window restoration have their own lifecycle protection.

There is no configurable minimum count. For compatibility, the old
`minimum-workspace-count` is converted to explicit persistent names. Existing
names and order win; missing entries use the first unused positive numeric names.
For example, a count of 4 with `['3', 'Code']` becomes `['3', 'Code', '1', '2']`.
A zero count adds no names. A smaller count never removes explicit names.
Version-1 shortcut-derived persistent names are preserved if migration needs to
upgrade the file to version 2. Automatic conversion accepts counts from 0 to 4096;
replace larger old counts with an explicit list.

## Mapa

AbacaMux is mapa-first: the sidebar and the separate palette surface are
retired, fused into the **Mapa**, a fullscreen schematic overview of all
workspaces grouped by monitor. Cards draw each window as a rectangle at
its real relative layout geometry, with app icon, title and state
(focused, floating, minimized, tab group). It never captures pixels, so
it needs no Screen Recording permission.

The palette shortcut opens it (`palette` and `open-sidebar` commands and
bindings both land on the Mapa). Typing filters by workspace, app or
window title; arrow keys select a card; Tab cycles windows inside the
card; Enter enters the space, or focuses the searched/Tab-selected
window; Cmd+R, F2, the pencil or double-clicking the name renames the
workspace inline, persisted as its label; Esc closes and restores focus.

The Mapa is also the reorganizer: drag a window rectangle onto another
card — the miniature shows the same intent zones as a real drag (split
left/right/above/below, swap in the middle, join as tab on top; dropping
on the card itself appends) — or onto the dashed "+" ghost card, which
creates a brand-new workspace holding that window on the main display
(a tab group moves whole). Drag a card header to reorder spaces, use
the ghost card or the header button to create an empty space on the
main display, or Cmd+N to create one on the selected card's display, and the × or Cmd+Backspace
to close one (empty spaces close at once; with windows it asks first and
the windows move to the neighboring workspace). Keyboard equivalents:
Tab selects a window, Option+arrows move it to the adjacent card —
Option+Right past the last card, or Option+Down from the last row,
creates a new workspace holding it, like dropping it on "+" (not while
filtering, when the ghost card is hidden) —
Shift+arrows reorder the selected space. Cmd+Z undoes the last
reorganize action of the Mapa session (move, reorder, create, close,
rename; undoing a drop on "+" returns the window and removes the
created workspace once it is empty again).

Which workspace shows on which display is an explicit choice, never a
side effect of selecting: the display button on a card, dragging a card
onto another display's name, or Cmd+Option+arrows shows that workspace
on the chosen display (the display it leaves keeps a workspace, the
displaced one becomes an ordinary hidden space, Cmd+Z returns both).
With one display connected these are graceful no-ops, and a workspace
pinned by `[workspace-to-monitor-force-assignment]` refuses other
displays. Window titles inside the rectangles are budgeted to the
rectangle (two lines, one line, or icon-only when small, middle
truncation so same-prefix titles stay distinguishable); the full title
is in the tooltip, the selection line under the search field, and
VoiceOver, and filtering always matches the full title. The Mapa
background is fullscreen, but its content insets below the display's
visible frame, so the header clears the notch on a notched MacBook and
only the menu bar on an external display — including the auto-hide
reveal strip when the menu bar hides. Opening glides in on the WindowMotion spring, following
`[animations]` and Reduce Motion; closing is instant. Color follows the shared
chrome theme: root `accent-color` (or the system accent) plus
`chrome-style` surface settings.

```toml
[mapa]
hover-trigger = false     # edge-hover opening; not wired yet, off by default
gesture = 'vertical'      # off, vertical (bottom-to-top opens) or horizontal
rename-shortcut = 'cmd-r' # modifiers cmd/ctrl/alt/shift plus one key, or an F-key
```

Gestures follow macOS: three-finger horizontal swipes switch workspaces
(`[workspace-swipe] axis = 'horizontal'`, the default) and a vertical
bottom-to-top swipe opens the Mapa (`[mapa] gesture = 'vertical'`, the
default); swiping back down closes it. Both axes are configurable, and
`gesture = 'off'` disables the Mapa swipe. If both claim the same axis,
workspace swipes keep it, the Mapa gesture stays inactive and `doctor`
warns. In a Scrolling workspace left/right always pans the strip, so the
Labs scrolling gesture never collides. The swipes read macOS's own
three-finger gestures, so Mission Control (vertical) and Swipe between
full-screen applications (horizontal) must be assigned to three fingers
in Trackpad settings. Hover opening is not wired yet. The legacy
`[workspace-sidebar]` table still parses: `workspace-labels` keep naming
workspaces and chrome keys feed the shared theme, but no sidebar panel
is created and no layout inset is reserved. Doctor warns while
`enabled = true` remains in the table.

## Menu bar and tab groups

```toml
[menu-bar]
indicator = 'icon'          # icon, workspace or all-displays
icon-appearance = 'color'  # color or monochrome

[window-tabs]
enabled = true
height = 30                 # the tab bar's height above a group, and the drop zone for adding a window (24 is the floor)
```

Menu-bar settings apply on reload. These preferences have no runtime
fallback to UserDefaults. The removed `window-tabs.double-sided-windows`
key is stripped from the config file at launch, like the other retired
keys (`shortcuts-preset`, `workspace-sidebar.project-labels` /
`project-colors`, `workspace-sidebar.appearance` / `background`).

The icon represents the focused workspace arrangement: Dwindle uses four
progressive panes, Master uses a large left pane with two stacked panes on the
right. The
symbols stay fixed as windows, nested layouts, or master orientation change.
Color uses the macOS system accent; monochrome is a template icon that follows
the menu bar. An active keyboard mode tints either icon. The workspace text
indicator remains the workspace label or number. `all-displays` lists the workspace each display
shows, the main display first and the others left to right as they are arranged, with the focused
display's in bold (for example `3 · 5`), after the layout icon of the focused workspace; with one
display it shows the icon and that workspace's number.

## Migration and backups

At startup, an editable config is migrated before loading. Legacy
`menuBarIndicator` and `iconAppearance` preferences are
imported only when the corresponding TOML key is absent. Explicit TOML values
win. The old preference keys are removed only after a validated write succeeds.
The removed feature's `doubleSidedWindows` preference is deleted without
being imported.
Removing a TOML key later restores its default; an old preference cannot return
on the next launch.

Changed files use the normal atomic config writer. The original is saved as
`winmux.toml.backup.1`; up to five backups are kept. Invalid configuration is not
rewritten and its legacy preferences remain available for retry. Migration is
idempotent. Parsing, diagnostics and dry-run reloads do not modify files.

## Configuration versus session data

TOML holds user-selectable behavior, appearance, shortcuts, automation, workspace
labels and forced monitor assignments. Copying the file reproduces those choices.

Saved window identities/positions, active workspaces, temporary layout overrides,
session layout, crash recovery and learned app minimum sizes are runtime
state. The last-opened Settings page is UI state. These remain outside TOML and
do not override its preferences. macOS permissions and login-service registration
are OS state; the TOML `start-at-login` preference controls the desired registration.

## App theme

Set the root-level key before any TOML table:

```toml
appearance = 'system' # system, light, or dark
```

The same value appears in Settings → Appearance → Theme. It applies to WinMuxX
windows, the Mapa and tab chrome.
System follows macOS Light/Dark appearance and updates when macOS changes it.
Light and Dark override the system for WinMuxX. Wallpaper and decorative tint do
not select the theme.
Custom solid surface colors retain a contrasting foreground. Reduce Transparency
and Increase Contrast continue to apply in every theme.

Focus and selection use the macOS accent color, or blue with the Graphite accent.
To use another color, set the root-level `accent-color`:

```toml
accent-color = '#7AA2F7' # #RRGGBB; omit it to follow macOS
```

It colors borders set to `'accent'`, the active tab, the hover bar, mode
indicators without their own `indicator-color`, and the Mapa's selection
and drop previews. A theme tool can write it to match AbacaMux to the
rest of the desktop; with `auto-reload-config` on (the default) the new
color applies live.

### Scene

[Scene](https://github.com/InsaneArts/scene) by InsaneArts is a macOS app
that applies one theme across the desktop, terminals and editors. It is
not part of AbacaMux; AbacaMux is simply a consumer of the colors Scene
publishes. Scene runs user scripts (Settings → Scripts) after each theme
change with the on-screen look in variables such as `SCENE_ACCENT`
(`#rrggbb`), plus both looks as JSON at `~/.config/scene/theme.json`.
Today the integration point is `accent-color`: a Scene script that writes
it into the AbacaMux config recolors borders, tabs, the hover bar and the
Mapa on the next config reload:

```sh
#!/bin/sh
# Scene script: keep AbacaMux's accent on the Scene theme.
config="$HOME/.config/winmuxx/winmux.toml"
[ -n "$SCENE_ACCENT" ] || exit 0
if grep -q "^accent-color" "$config"; then
  /usr/bin/sed -i '' "s/^accent-color.*/accent-color = '$SCENE_ACCENT'/" "$config"
else
  printf "accent-color = '%s'\n" "$SCENE_ACCENT" | cat - "$config" > "$config.tmp" && mv "$config.tmp" "$config"
fi
```

Deeper integration (surface/background/foreground from Scene's
`theme.json`, watched live) is a future step; the accent is the whole
contract for now, and the built-in default remains the system accent
unless `accent-color` is set.

## Hover bar

Rest the pointer within 4 points of a tiled window's top edge, away from its corners, and a bar in your
accent color (`accent-color`, or blue with the Graphite accent) appears where the pointer is, offering
**Swap with Master** (Master layout: swap it into the main pane), **Fullscreen** (`fullscreen`) and
**Float** (`layout floating tiling`) for that window, and **Send Window To**, a menu of the workspaces
and the other displays to move it to (`move-node-to-workspace`, `move-node-to-monitor`). A floating
window is tiled where it lands. It appears only after a short rest, and only for the window actually
on top there. Its behavior is fixed.

## Mode leaders and external state

Binding modes support optional `timeout-ms = 1500`, `show-indicator = true`, and
`indicator-color = '#5E9EFF'` in `[mode.<name>]`. Defaults are no timeout and no
indicator. `main` never times out or displays a badge. The timeout starts at entry
and restarts after accepted bindings finish. Unbound keys pass through and do not
reset it. Set `exit-on-unbound-key = true` to return to `main` when an unassigned
key is pressed, passing that key through to the focused app. This is opt-in and
ignored in `main`. Modifier-only taps do not exit the mode. Configure `esc = 'mode main'` explicitly; append `'mode main'` to a
binding's command array for one-shot use. Re-entering a mode starts a fresh session.

The existing icon gains the mode color; the workspace indicator gains ` | L` for
Leader. The tooltip/accessibility label gives its full name. Custom colors are
adjusted for native menu-bar contrast. No extra overlay window or countdown runs.
Shortcut recording suspends the deadline and badge; resuming starts a fresh interval.

Read public state with `winmuxx state --json` or follow changes with
`winmuxx subscribe state-changed`. See [the versioned state contract](STATE_API.md)
for fields and hook variables, plus the optional SketchyBar adapter at
`script/examples/sketchybar_state.py`. Create `winmux.workspace` and `winmux.mode`
items in SketchyBar, then run one adapter instance; stop/restart it with your bar.
No SketchyBar dependency or adapter is started by WinMuxX itself.

### Settings saves and mode controls

Settings → Shortcuts → Modes browses each non-main mode and edits its chord
and tap bindings in place (sequences are read-only there). Mode options —
`timeout-ms`, `show-indicator`, `indicator-color`, `exit-on-unbound-key` —
are TOML-only; Settings summarizes them but does not edit them.

Ordinary Settings controls save automatically. Text fields save after a short pause
(650 ms) or when leaving the field/page. Numeric fields commit on Return or when
editing ends; toggles, pickers and recorded shortcuts apply directly. Invalid edits stay visible for correction. Failed writes retain
the draft and provide Retry. Opening or reloading a page does not save its values.
Existing rule and display-assignment edits also autosave; creating or deleting
entries remains an explicit action. The complete TOML editor in Config & Reference
keeps Validate and Save and apply, including stale-file conflict protection.

## Workspace-wide arrangement

Set `layout` in a workspace section to an arrangement — `dwindle`, `master`,
`tabbed` or `scrolling` — or, for configs written before arrangements
existed, a legacy root-container layout, `tiles` or `tab-group` (`accordion`
and `stacked` also read as `tab-group`). This chooses how the workspace's existing top-level groups are arranged; it does not flatten nested splits or tab groups. Master arranges one selected group beside a stack of the others; when the whole workspace is a single row or column split (made in Dwindle), Master arranges that split's tiles as the groups, without changing the tree.

After using Master, switching back to Dwindle retains those group boundaries, including across restarts. Master selection follows the group when other groups are inserted or removed. Keyboard resizing adjusts nested splits first; when there is no matching split inside the focused group, resizing along the Master axis adjusts the workspace divider. Its proportion is saved with the workspace.

```toml
[workspace.'Code']
layout = 'master'

# Master on the ultrawide, Dwindle on the laptop.
[workspace.'Code'.display.'Built-in']
layout = 'dwindle'
```

A display override in a workspace section chooses another arrangement while the
workspace is on that display.

## Everyday settings

General leads with Setup Check, then pause/resume and everyday startup behavior. Windows & Layout offers a gap preview, shared gap presets, and common sizes for lone windows and fullscreen. Customize gaps edits each axis and edge. Shared gap presets preserve per-display overrides. In Automation → Rules, use Add Rule to start with app routing or floating, then review the draft before creating the rule.

## Root key reference

Every root key the parser accepts, in one place. A parity test keeps this
table in sync with the parser, so a new key cannot ship undocumented. Table
keys link to their sections above and in the linked guides; defaults are the
canonical struct defaults mirrored by the starter config.

| Key | Purpose |
|---|---|
| `config-version` | Config format version; absent reads as version 1, starter seeds 2. |
| `appearance` | `system`, `light` or `dark` for all WinMuxX chrome, HUDs included. |
| `accent-color` | `#RRGGBB` replacing the macOS accent for accent borders, active tab, hover bar and mode indicators. |
| `after-startup-command` | Command(s) run after startup. |
| `on-display-changed` | Command(s) after a settled display topology change. |
| `on-focus-changed` | Command(s) after the focused window changes. |
| `on-mode-changed` | Command(s) after the active mode changes. |
| `on-focused-monitor-changed` | Command(s) after the focused monitor changes; empty by default (mouse warp is explicit-only: opt in here or bind `ctl warp`). |
| `enable-normalization-flatten-containers` | Flatten nested containers with a single child during normalization. |
| `enable-normalization-opposite-orientation-for-nested-containers` | Force nested containers to alternate orientation. |
| `default-root-container-layout` | Layout for new workspaces: dwindle, master, tiles, tabbed or scrolling (Labs). |
| `default-root-container-orientation` | How new tiled containers split: automatic, horizontal or vertical. |
| `start-workspaces-on-main-monitor` | Start workspaces on the main display. |
| `start-at-login` | Launch WinMuxX at login. |
| `noop-beep` | Beep when a command does nothing. |
| `auto-reload-config` | Watch the config file and reload on change. |
| `automatically-unhide-macos-hidden-apps` | Restore macOS-hidden apps when they receive focus. |
| `automatically-tile-new-windows` | Tile new windows instead of floating them. |
| `enable-shake-to-toggle-tiling` | Legacy root key for Labs shake-to-toggle-tiling (see `labs`); still read when `[labs] shake-to-toggle-tiling` is absent, an explicit Labs value wins. |
| `window-actions-hold` | Modifier hold that shows the hover bar: off, option-shift, control-shift or command-shift. |
| `window-actions-delay-ms` | Pointer rest before the hover bar appears, 0–5000 ms. |
| `switch-pill` | Workspace switch pill: `icons` (default) briefly shows workspace app icons on the changed display after a keyboard, gesture, CLI, external-activation or `move-workspace-to-monitor` switch; `off` disables it. Mapa, Tray and HoverBar switches never show it; window titles are never shown. |
| `switch-pill-position` | Pill anchor on the changed display's visible frame: `bottom` (default) or `top`, clear of Dock and notch. |
| `switch-pill-size` | Pill geometry: `small`, `medium` (default, the original size) or `large`; icons, workspace name and padding scale together, anchored inside the visible frame at every size. |
| `scratchpad-enabled` | Enable the scratchpad. When on with no scratchpad binding anywhere, `alt-shift-s` is bound to `scratchpad toggle` in memory (never overriding an existing `alt-shift-s`, never rewriting the file); bind any scratchpad command to opt out. |
| `focus-follows-mouse` | Legacy root key for Labs focus-follows-mouse (see `labs`); still read when `[labs] focus-follows-mouse` is absent, an explicit Labs value wins. |
| `master` | Master layout options, such as main-pane size. |
| `follow-app-activation` | Follow app activation to its workspace; `exclude-apps` opts apps out. |
| `persistent-workspaces` | Fixed workspaces that stay available when empty, in presentation order. |
| `exec-on-workspace-change` | Executable plus arguments run on workspace change. |
| `exec` | Environment for commands; `[exec.env-vars]` sets variables with `${NAME}` interpolation. |
| `auto-add-new-windows-to-tab-group` | Add new windows to the focused tab group. |
| `single-window-aspect-ratio` | Legacy lone-window sizing, read when no fullscreen width is set. |
| `fullscreen-height` | Share of usable height for lone windows and WinMuxX fullscreen, 0.1–1.0. |
| `fullscreen-width` | Share of usable width for lone windows and WinMuxX fullscreen, 0.1–1.0, with display/workspace overrides. |
| `display` | Per-display overrides. |
| `gaps` | Inner/outer spacing in points, per-display values allowed. |
| `labs` | Experimental opt-ins: `scrolling-minimap` enables the Scrolling strip, strip map and workspace swipes (off by default; absent, existing Scrolling bindings/layouts keep it on); `swipe-scrub` (off by default) makes the switch pill follow the fingers and preview the target during a horizontal workspace swipe — swiping back cancels the preview, and only release can switch; `center-floats` (off by default) centres a window on its display's visible rect when `layout floating` floats it, preserving its floating size; `dim-inactive-displays` (off by default) puts a subtle dark wash over every display except the focused workspace's when more than one display is connected — click-through, and the menu bar, Dock, HUDs and native fullscreen are never dimmed; `focus-follows-mouse` (off by default) focuses a tiled window after the pointer rests on it for about 150 ms — floating, ScratchPad and unmanaged windows, open menus, held mouse buttons, Mission Control/App Exposé/Show Desktop, Space slides, the Mapa, Settings, HUDs, the menu bar and the Dock never steal focus, passing across tiles never fires, and a pointer left resting after a keyboard switch or mouse warp must really move first (legacy root `focus-follows-mouse` is read when this key is absent); `shake-to-toggle-tiling` (off by default) shakes a dragged window by its title bar to toggle floating/tiling (an explicit legacy root `enable-shake-to-toggle-tiling = true` keeps it on when this key is absent). |
| `workspace-swipe` | Three-finger workspace switching (Labs; needs `labs.scrolling-minimap`); `axis` defaults to `horizontal`; `sensitivity` (0.5–2.0, default 1.0) scales how easily a swipe commits — higher commits with less travel or a slower flick, lower needs a longer swipe. The Mapa and Scrolling-strip swipes share the same thresholds. |
| `scrolling` | Scrolling layout options (Labs): column width, presets, edge preview, minimap. |
| `workspace-sidebar` | Legacy sidebar table: surface retired (mapa-first); keys tolerated, workspace labels and chrome theme still apply. |
| `mapa` | Mapa overview: `hover-trigger` (default off), `gesture` swipe axis `off`/`vertical`/`horizontal` (default `vertical`, bottom-to-top opens), `rename-shortcut` (default `cmd-r`). |
| `menu-bar` | Menu bar indicator and icon appearance. |
| `window-tabs` | Tab strips: enabled, height. |
| `borders` | Window borders: enabled, width, colors, order, excluded apps. |
| `modifiers` | Which side of each modifier chords use: both, left or right. |
| `animations` | Window animations: enabled and duration-ms, 0–2000. |
| `workspace` | Per-workspace arrangement and orientation, with display overrides. |
| `workspace-to-monitor-force-assignment` | Pin internal workspace names to displays. |
| `on-window-detected` | Rules matched when a window is detected: `run` commands and/or declarative `float`, `sticky` (float following workspace switches), `ignore` (unmanaged) and `workspace = 'name'` routing; routing targets belong on named persistent workspaces (doctor warns otherwise). Dialogs are never ignored or routed. |
| `mode` | Shortcut modes: bindings, sequences, taps, timeout and indicator. |
| `key-mapping` | Keyboard layout preset and custom key notation mapping. |
