# Changelog

## Unreleased

- The Mapa now draws two lines with several displays connected:
  every external display's group on the first line, the main
  display below, each header directly above its own cards and the
  blocks aligned to the left edge. Card headers show the global slot
  number large with the label beside it (no truncated automatic
  "Workspace N"), each group keeps its display's aspect card width
  at a shorter card height so cards read horizontal, and
  native-fullscreen tiles carry a `fullscreen` badge and do
  not drag. Slot order, drag semantics and the main-only "+"
  ghost are unchanged. No config change.

- Workspace numbers are now slot addresses in the one ordered list
  (ADR-021): every workspace consumes a slot — labeled, lettered,
  explicit, and persistent ones included — so `workspace 2` / `alt-2`
  always reaches the second workspace, and dragging a card renumbers
  it and everyone it passes. Labels and explicit names travel with
  their workspace; a numeric persistent name displays its slot
  (`["1", "3", "5", "7"]` shows 1, 2, 3, 4; `--name 5` still reaches
  the workspace named "5" by identity). Restart and closed-window
  snapshots now save and restore the list order verbatim, so a
  restored workspace returns to its saved slot instead of landing at
  the end. Agent/public-state/doctor JSON gain additive `slot`
  fields and `--format` gains `%{workspace-slot}` /
  `%{workspace-display-name}`. No config change.

- Dragging a workspace card in the Mapa now previews the exact
  landing slot, like dragging a window already did: a translucent
  whole-card ghost at the size and position of the slot the card
  will occupy (the destination display's card width included), an
  insertion bar on the seam it will land in, a short action label
  (reorder before/after, show on a display, swap displays, or
  stays here for a no-op), and the vacated origin faded under a
  dashed outline. The shown intent has hysteresis at slot
  boundaries so the ghost does not flicker, and releasing applies
  exactly what the ghost showed. Drop semantics are unchanged:
  same-display cards reorder, a card on another display swaps
  displays, a display header shows the workspace there.

- Hidden windows no longer stay stacked on screen after a display
  flaps (for example through an overnight update restart). Drift
  caused by the displays themselves was counted as the app fighting
  parking, so the second unpark exempted the window and it was
  abandoned until relaunch. A settled display topology change, wake
  and unlock now reset the parking exemption and repark budget and
  force a re-parking pass, and that pass can no longer be skipped
  just because the logical layout did not change. In a stable
  topology nothing resets, so an app that genuinely keeps pulling
  its window back (iPhone Mirroring) still becomes exempt instead
  of being fought forever. Exemption grants and resets are logged
  title-free (window ID and bundle ID) under the
  `parking-exemption` log category. No config key changed.

- Ready for the macOS 27.3 permission split. Accessibility is now for
  assistive technology; window control lives in System & App Protection
  Override, and AbacaMux speaks that language on 27.3 (Accessibility
  wording stays on earlier macOS, and existing grants carry over). The
  setup tour explains why a tiling manager asks for Bypass System
  Protections, what Choose Apps (Ask First / At Any Time) means, and
  what AbacaMux never does (no screen capture, no typing or clicking in
  your apps, no network, local diagnostics). A scoped grant is no
  longer mistaken for full access — plain trust on 27.3 only means at
  least one app is allowed — and it is never re-asked on launch:
  authorized apps tile, the rest are left alone, and Setup Check and
  `winmuxx doctor` name the unauthorized running apps (app names and
  bundle IDs, never window titles). Doctor JSON gains `permission` and
  `scopedDeniedAppBundleIds`; scoped is a warning with exit zero, only
  no grant at all is an error. No config key changed.


- The Mapa swipe now opens where the cursor is. A three-finger
  bottom-to-top swipe lands the Mapa on the display under the
  pointer (captured when the gesture begins) and selects that
  display's visible workspace, instead of opening on the focused
  display; keyboard and menu opens still land on the focused
  display, and the reverse swipe still closes the open Mapa from
  any display. This matches workspace swipes and the Scrolling
  strip pan, which already act on the display under the pointer.
  Swipe detection and calibration are unchanged.

- Agents get a safer, discoverable CLI surface. `agent query
  --no-titles` omits window/tab titles (`titlesIncluded: false`),
  `agent check`/`apply --json` print a receipt (failures print
  `{ok: false, errors}` to stderr), and `agent apply --dry-run`
  validates without applying; agent errors carry stable codes
  (`error[stale-world]:`, `error[unsupported-schema]:`, …), a file
  with no `edit` or a schemaVersion other than 1 is now rejected
  instead of silently passing, and the embedded `agent skill` now
  covers discovery/version checks, read-only commands, safety and
  undo limits. `doctor --json` prints the structured, title-free
  verdict with the same exit-code rule, and `subscribe --once`
  prints one event line and exits instead of streaming until
  killed. New guide: docs/AGENT.md, plus a consumer skill at
  .agents/skills/abacamux-agent. Human output is unchanged:
  `check` still prints `OK`, a successful `apply` still prints
  nothing without `--json`, and text `doctor` is byte-identical.

- Mapa cards now carry their display's proportions. Card width is
  proportional to the display's aspect ratio at a fixed row height:
  ultrawide workspaces get wider cards, built-in ones squarer, and the
  schematic tiles inside keep the display's real geometry. The "+"
  ghost matches its display group's card width and height. Cards
  never overflow the panel sideways — they cap at the content width
  and wrap into more rows for the vertical scroll — and keyboard
  navigation strides by the selected card's own group. A single 16:9
  display keeps roughly the old card size.

- Creating a workspace in the Mapa works again. The "+" ghost, the
  header button and Cmd+N all showed "Created workspace" and then no
  new card: creation used the transient blank slot, which the
  post-mutation reconciliation pruned before the Mapa reloaded, so
  selection and rename had nothing to land on. A workspace created on
  purpose is now a real empty place in the list — selected, rename
  open, scrolled into view, kept while empty (also across restarts),
  never reusing the retained navigation slot. The ghost and the
  header button create on the main display; Cmd+N creates on the
  selected card's display and the card stays in that group while
  empty. Cmd+Z still removes it while empty, and once a window joins
  it behaves like any other workspace. No config key changed; the
  header button's tooltip now says it creates on the main display
  instead of claiming to be Cmd+N.

- Compact chrome, sized for mouse and keyboard rather than touch. The tab
  bar's default height drops from 36 to 30 and its floor from 28 to 24
  (an explicit `height` in the config still wins), pills cap at 22pt tall
  instead of 26, resting tabs cap at 184pt wide instead of 240 while the
  active tab alone gets up to 248pt so its title breathes, and the group
  handle, Tabbed group buttons, spacing and shell insets tighten to match.
  The HoverBar's buttons go from 26 to 22pt tall, the Mapa's outer margins
  and grid spacing shrink, and the Notice and mode-hint HUDs pad less.
  Drag reorder, drop targeting, overflow scrolling, truncation, keyboard
  and VoiceOver behavior follow the new geometry; no config key changed.

- Tab bars are transparent now: no background rectangle, no corner radius
  of their own, nothing painted behind the window. Tabs float as pills in
  the reserved header, each carrying its own material (native glass,
  opaque under Reduce Transparency, custom solid chrome when chosen), the
  active pill washed strongest and raised with a soft shadow, resting
  pills receding; the group handle and the Tabbed group buttons are
  floating capsules too. The accent border is the single outline around
  bar and window, its top corners following the system window radius, so
  no fill can mismatch the window chrome or leak outside the border curve.
  There is no hover close button on a tab — the window has its own — and
  no hairline separators, since the pills separate themselves; Close
  Window still leads the tab's right-click menu and joins its VoiceOver
  actions, running the ordinary `close` command so apps still prompt about
  unsaved work. Drag reorder, keyboard reorder, overflow scrolling and
  truncation are unchanged. No config key changed.
- A tabbed workspace's Mapa tile shows its tabs instead of just a count:
  a mini tab strip across the tile's top carries each tab's icon and
  title with the shown tab highlighted, over stacked-card layers, so a
  two-tab workspace no longer hides the other window's identity. Small
  tiles degrade to icon segments, then a "+N" overflow, then the count
  badge; search, Tab cycling, Enter and VoiceOver reach and name every
  member. Schematic only — icons, titles, geometry, no screen capture.

- Workspace switches reveal first and park after: incoming windows are
  revealed and laid out before outgoing windows park, so a switch no
  longer flashes the empty desktop between the two. Selection-to-layout
  timing in doctor no longer includes the outgoing park. A reveal that
  fails still parks the outgoing workspaces, keeping the desktop
  consistent with the model for the next refresh to repair.
- The Mapa "+" ghost now sits in the main display's group only. It used
  to render below every display group — reading as part of the last
  (often ultrawide) group — while creating on the focused display.
  Clicking it, or dropping a window on it, creates the workspace on
  the main display; Cmd+N creates on the selected card's display.
- Settings gains an About & Doctor pane (version, Diagnostics, activity
  recording, promoted out of General), and the Mouse and trackpad
  gesture reference moves from Windows & Layout to Gestures. Search
  finds both by their old and new terms; no config key changed.
- Count labels pluralize correctly ("1 window", not "1 windows") in the
  Mapa, drag previews, recovery prompts and doctor.

- Settings → Configuration gains a Changed from defaults list: every
  scalar setting that differs from its default, with its current and
  default values and a per-item Reset that removes the key from the
  config (comments around it are kept, the edit is atomic through the
  save queue). Returning a setting to its default in Settings now
  removes the key instead of writing the default explicitly, so the
  config file only carries real choices. Exceptions where an absent key
  would not mean the default: Labs Scrolling reset writes an explicit
  `false` (absent infers from Scrolling use), Labs focus-follows-mouse
  and shake-to-toggle-tiling reset removes the legacy root key too, and
  fullscreen-width reset writes `1.0` (absent could resurrect the legacy
  aspect ratio). Bindings, window rules and per-workspace/per-display
  tables have no single default and are not listed.

- A window whose app pulls it back from the parking corner twice within
  five minutes is now parking-exempt for the session: each hide still
  attempts its initial park once, but AbacaMux stops re-parking a window
  its app insists on unparking (the old budget's tries renewed, so the
  fight resumed on later refreshes forever).

- Shake to toggle tiling is now a Labs feature (`[labs]
  shake-to-toggle-tiling`, off by default, Settings → Windows & Layout →
  Labs). An explicit legacy root `enable-shake-to-toggle-tiling = true`
  keeps it on until the Labs key is set, so existing opt-ins do not
  silently break; configs that relied on the old default without writing
  the key now get the gesture off.

- Focus follows mouse is now a Labs feature (`[labs]
  focus-follows-mouse`, off by default, Settings → Windows & Layout →
  Labs; a legacy root `focus-follows-mouse = true` keeps it on until
  the Labs key is set). Resting the pointer on a tile for about
  150 ms focuses it — passing across tiles never fires. Floating,
  ScratchPad and unmanaged windows, open menus, held mouse buttons,
  Mission Control/App Exposé/Show Desktop, Space slides, the Mapa,
  Settings, HUDs, the menu bar and the Dock are exceptions, and a
  pointer left resting after a keyboard switch or mouse warp must
  really move before focus can follow it again.

- Dim inactive displays (Labs, `[labs] dim-inactive-displays`, off by
  default, Settings → Windows & Layout → Labs): with more than one
  display connected, a subtle dark wash covers every display except the
  focused workspace's, so the display in use reads at a glance.
  Click-through, below the menu bar, Dock and HUDs, hidden in Mission
  Control and never over native fullscreen.

- Center floats (Labs, `[labs] center-floats`, off by default,
  Settings → Windows & Layout → Labs): `layout floating` centres the
  window on its display's visible rect — clear of Dock and notch —
  preserving its last floating size. Windows already floating never
  move, and with the toggle off floating behaves exactly as before.

- Swap workspaces between displays: `move-workspace-to-monitor --swap
  <target>` exchanges the visible workspaces of the source and target
  displays instead of hiding the displaced workspace behind a source
  fallback. A `workspace-to-monitor-force-assignment` on either
  workspace refuses the swap unchanged; swapping a hidden workspace is
  refused with a clear message. The switch pill still shows for the
  move, and each display's back-and-forth history remembers the
  workspace that left it.

- Switch pill size (`switch-pill-size = 'small'|'medium'|'large'`,
  default `'medium'`, Settings → General → Workspace switch pill):
  icons, workspace name and padding scale together; medium is the
  original geometry exactly, and every size anchors inside the changed
  display's visible frame, clear of Dock and notch.

- Workspace swipe sensitivity (`[workspace-swipe] sensitivity`, 0.5–2.0,
  default 1.0, Settings → Workspaces → Workspace gesture): higher commits
  a three-finger swipe with less travel or a slower flick, lower needs a
  longer swipe. At 1.0 the calibrated thresholds are unchanged; the Mapa
  and Scrolling-strip swipes share the same thresholds.

- Labs swipe scrub (`[labs] swipe-scrub`, off by default, Settings →
  Windows & Layout → Labs): during a horizontal three-finger workspace
  swipe the switch pill follows the fingers and previews the target
  workspace; swiping back retreats and cancels the preview. Purely
  visual — only release can switch, exactly as before.

- Tray and switch polish: tray Go to Workspace / Send Window list
  occupied workspaces plus the first empty one
  (`[menu-bar] workspace-list = 'occupied-first-empty'|'all'`), and
  keybinding hints are compact by default (`[menu-bar] hints =
  'compact'|'full'|'off'`), both in Settings → Appearance → Menu bar.
  `workspace <name> --repeat-current-cycle` cycles focus through the
  current workspace's windows on repeat press (back-and-forth stays
  `--auto-back-and-forth`). Mouse warp is explicit-only: the starter
  config no longer seeds automatic warp on monitor change (existing
  configs untouched); opt in via `on-focused-monitor-changed` or bind
  `ctl warp`. Config commits write backups before the primary file, so
  a crash or failed backup leaves the primary untouched with
  `backup.1` holding the pre-commit text; comments keep surviving
  Settings edits. Workspace switches roll back: a failed activation
  (or failed explicit display move) restores the previous active
  workspace and its sticky windows instead of leaving a partial switch.

- Declarative window rules: `[[on-window-detected]]` accepts
  `float = true/false`, `sticky = true` (a float that follows workspace
  switches on its display, carried by every switch path), `ignore =
  true` (unmanaged, parked and exempt from popup revalidation; cannot
  combine with the others) and `workspace = 'name'` routing, combinable
  with legacy `run`. Routing targets must be named persistent
  workspaces — `doctor` warns on dynamic or numeric targets, exactly as
  for `run = 'move-node-to-workspace …'`. Dialogs/modals are never
  ignored or routed. Manual toggles: `winmuxx ctl sticky` /
  `winmuxx ctl ignore` (bindable; Settings → Rules can add sticky/ignore
  app rules).

- Setup tour: the first-run welcome is now a schematic preview of your
  spaces (geometry and app icons only — no screenshots, no Screen
  Recording) with Arrange (explicit apply only: balances the focused
  workspace, nothing moves on preview), Skip, and Undo after arranging.
  Shown only to genuinely new users, or explicitly via `winmuxx ctl
  tour` / tray menu Setup Tour…; existing installs are never nagged.

- `winmuxx ctl wrong [--note <text>]`: mark the moment something looks
  wrong. Appends a title-free diagnostic snapshot (workspaces, window
  ids, app bundle ids, geometry, focus, monitors — never window titles,
  never screen capture) to the local `diagnostics.log` and prints it;
  bindable in config. `doctor` counts the markers, names the newest,
  and hints at attaching the journal lines to a report.

- Secure Input toast names the holding app when macOS reports it
  (`kCGSSessionSecureInputPID`), with the action that releases it
  (dismiss the password prompt, click out of the field, or turn off
  Secure Keyboard Entry) and a note that shortcuts resume automatically.
  `loginwindow` is treated as unknown rather than naming the wrong app.
  One toast per episode (plus one if the holder changes), never per
  refresh; the persistent lock icon's expanded text carries the same
  message.

- Stable logical identity across macOS native-tab switches: when exactly
  one focused tiling/floating window vanishes and exactly one regular
  window of the same app appears at the same frame in the same refresh,
  the appearing tab inherits the vanished tab's exact tile (parent, index,
  weight) and focus instead of splitting a new tile and re-running
  on-window-detected. Ambiguous transitions (multiple changes, different
  app, unknown or different frame, dialog/popup) are never guessed and
  keep the normal close/open behaviour.

- Workspace switch pill: a brief app-icon strip (never window titles) on
  the display that changed, only after a confirmed switch from keyboard,
  horizontal gesture, CLI, external app activation or
  move-workspace-to-monitor. Mapa, Tray and HoverBar switches, focus
  within a workspace, window open/close and repeat-current never show it.
  Cells follow Mapa order (occupied, current, empty persistent), the
  current cell expands with an Everforest marker that slides on rapid
  switches, overflow windows to nine centred on current, and the pill
  anchors to the visible frame (bottom by default, top optional) clear
  of Dock and notch. `switch-pill = 'icons'|'off'` and
  `switch-pill-position = 'bottom'|'top'`, also in Settings > General.
  Reduce Motion/Transparency respected; VoiceOver announces the
  workspace without stealing focus.

- As Mac-like as possible (ADR-020): Cmd+, with the Mapa open closes it
  and opens Settings (plain comma still types into the filter), Cmd+W
  closes the Mapa like a window restoring focus, and the tray menu's
  Settings…/Quit items carry the standard Cmd+, / Cmd+Q key equivalents.
  Cmd+Q and Cmd+H keep their system meanings; Cmd+M in the Mapa is a
  documented deferred deviation (the panel is not minimizable).
  Settings itself now closes with Cmd+W and Esc (first Esc clears a
  search/text field, second closes; Esc still cancels shortcut
  recording and sheets), the red traffic light is guaranteed closable,
  and closing returns focus to the window that had it before Settings
  opened. The Settings scene no longer replaces the standard menu
  commands, so File > Close, Edit, Hide and Quit are back.

- macOS 26 icon appearances: `resources/AppIcon.icon` (Icon Composer
  bundle, Everforest foreground + mono Tinted layer) is wired into the
  XcodeGen project as an explicit file reference, so Default/Dark/
  Clear/Tinted renditions compile into `Assets.car`. The legacy
  `AppIcon.appiconset` PNGs are dropped; icon source artwork no longer
  ships inside the app bundle.

- Local diagnostic log and doctor cause hints: a private, size-rotated
  `diagnostics.log` in Application Support records launch/clean-exit
  markers and startup/config failures (local only, no telemetry, no
  network). A previous session that ended without a clean exit is
  detected at next launch, and `winmuxx doctor` prints the log path,
  the previous-session verdict, and a "Likely causes / next steps"
  section for Accessibility (including stale grants), config
  parse/reload/missing, shortcut-tap/Secure Input, conflicting window
  managers, and unclean previous sessions.

- First-run onboarding, minimal: only when bootstrap writes a starter
  config (genuinely new user — never for existing or imported configs)
  Settings opens once with a dismissible welcome card above Setup
  Check: Accessibility is the only permission, ctrl-f / three-finger
  swipe opens the Mapa, config location, right-alt tap tip. Existing
  installs see no change.

- Mapa vs Cmd-Tab: app switches now close the Mapa instead of leaving it
  fullscreen on top of the app switched to. Activation/Space observers
  dismiss it without restoring focus (the switcher already chose), the
  panel joins Cmd-` cycling exclusion, and system-exit keys that reach
  the app (Cmd-Tab, Cmd-H, Mission Control keys) close it and fall
  through to macOS. Esc still restores focus.

- Mapa-first identity in docs and site: README/site/llms.txt now lead with
  the Mapa (schematic, no Screen Recording), `docs/SIDEBAR.md` is replaced
  by `docs/MAPA.md` (triggers, keyboard, gestures, drag/reorganize,
  monitor assignment, rename, config keys, notch), the sidebar
  screenshots are gone, and user-facing docs no longer describe the
  sidebar or palette as current surfaces. Historical audits/ADRs keep
  their record, labelled as such.

- ScratchPad default binding: with `scratchpad-enabled = true` and no
  scratchpad binding anywhere, `alt-shift-s` now runs `scratchpad toggle`
  (injected in memory at config parse; the file is never rewritten, an
  existing `alt-shift-s` is never overridden, and binding any scratchpad
  command opts out). Doctor only warns when that chord is taken or there
  is no main mode. The menu bar Scratchpad submenu and hover bar Stash
  remain.

- Sidebar/palette internals deleted: the retired surfaces' code (panel,
  view models, drag destinations, palette list) is gone now that the Mapa
  owns navigation. Shared chrome moved to `ui/core/ChromeConfiguration`
  and `ChromeWallpaperContrast`; rename labels still persist to
  `[workspace-sidebar.workspace-labels]`, legacy `[workspace-sidebar]`
  keys still parse (doctor warns on `enabled = true`), and no layout
  inset is reserved for a rail. The sidebar-only workspace Go-shortcut
  recorder and the palette-only recent/grouped modes went with their
  surfaces; `palette`/`open-sidebar` still open the Mapa, and the menu's
  Send Window To keeps its direct destination list.

- Mapa phase 3: window titles inside the schematic rectangles are now
  budgeted to the rectangle (two lines, one line, or icon-only under
  56x48pt, middle truncation, clipped; full title in the tooltip, the
  new selection line, VoiceOver and filtering). Explicit display
  choice inside the Mapa: a card's display menu, dragging a card onto
  another display's name, or Cmd+Option+arrows shows that workspace on
  the chosen display with Cmd+Z undo; single-display and
  force-assigned workspaces are graceful no-ops, and ordinary
  selection still never relocates a workspace. Mapa content also
  reserves the menu-bar height when the menu bar auto-hides, so the
  reveal strip cannot land on the search field.

- Settings: the Sidebar page is deleted (phase 3 cleanup). It only
  edited retired rail keys; `[workspace-sidebar]` still parses as
  legacy (labels and shared chrome theme keep working, doctor warns
  on `enabled = true`), and the reference entry now lives under
  Config & Reference. A stored Sidebar page selection falls back to
  General.

- Everforest app icon (A1 "Dwindle Mapa"): the active space as a tall sage
  tile with quiet cream neighbours and one gold dot on an Everforest dark
  squircle, replacing the colourful display artwork. Sources live in
  `resources/app-icon/` (`gen.py` regenerates the large, small, mono and
  Icon Composer layer SVGs); the AppIcon PNGs and site assets were
  re-rendered from them. The mono layer is ready for macOS 26 Tinted, but
  no Icon Composer `.icon` bundle is wired into the build yet.

- Mapa (mapa-first): the sidebar and the separate palette surface are
  retired, fused into the Mapa — a fullscreen schematic overview of all
  workspaces grouped by monitor. Window rectangles use real layout
  geometry with app icons and titles; no Screen Recording permission is
  ever requested. The palette shortcut (and `palette` / `open-sidebar`
  bindings) opens it: typing filters by workspace/app/title, arrows
  select a card, Tab selects a window, Enter enters the space or focuses
  the matched window, F2 renames inline (persisted as the workspace
  label), Esc closes restoring focus. `[mapa] hover-trigger` and
  `gesture` (`off`/`vertical`/`horizontal`) are configured but not wired
  yet, defaulting off so they cannot collide with workspace swipe or
  Labs scrolling; doctor warns on legacy `[workspace-sidebar]` tables
  and gesture-axis collisions. Sidebar labels and chrome theme keys
  still apply; sidebar panels are never created and reserve no layout
  inset. Dragging a window rectangle onto the dashed "+" card creates a
  new workspace holding it (its own monitor/project; Option+Right past
  the last card or Option+Down from the last row is the keyboard
  equivalent), Cmd+Z undoes it, and Mapa content insets below the
  visible frame so the header clears the notch/menu bar.

- Concurrent Accessibility reads, ordered mutation (ADR-021): native-state
  and popup-heuristic reads now start for every workspace at once, so a slow
  or unresponsive app delays only its own windows, never the reads behind
  it. Tree changes still happen in workspace/window order, and stale
  observations are re-read before they can move anything. Activity capture
  now breaks a refresh session into barrier, normalization, popup
  validation and layout stage timings.

- Tabbed polish: tabs announce their position ("Tab 2 of 5, selected")
  and reorder actions to VoiceOver, Tabbed group buttons expose their
  shortcut/unavailable reason as an accessibility hint, and Settings
  no longer disables tab strip height when tab strips are off — a
  Tabbed workspace's bar always shows and uses that height. The
  toggle help now says so.

- Focus-follows-pointer consolidated to its one Settings toggle
  (Windows & Layout → Pointer focus): the duplicate menu-bar and
  sidebar Quick Settings toggles are gone. The `focus-follows-mouse`
  key and behavior are unchanged, as is the upstream `move-mouse`
  warp on focused-monitor change. Fixed stale Settings text claiming
  a configurable delay; the dwell is a fixed quarter second.

- Removed the Automation → Map ("Where apps open") tiles. They
  silently created numeric placement rules, which are display
  positions that shift on reorder and which `winmuxx doctor` warns
  about — the opposite of the placement principle (rules belong on
  named persistent workspaces). Rules remains the one place to create
  placement rules, with its pin offer and hints; existing rules and
  `persistent-workspaces` entries are untouched.

- Theme audit: solid chrome stays (it is upstream WinMux, alongside
  liquid-glass). `workspace-sidebar.appearance` and `background` are
  legacy inert keys — they still parse, but `winmuxx doctor` now
  warns on non-default values, and the dead background plumbing
  through the sidebar snapshot and marketing renderer is removed.
  `frosted-tint` still applies to glass and stays.

- Automation audit: exec callbacks and `subscribe` are upstream
  WinMux/AeroSpace-compatible and stay (empty in a config is not dead
  code); `state-changed`/`on-display-changed` are the WinMuxX
  additions and the SketchyBar adapter remains an optional example.
  Fixed the Settings help for `exec-on-workspace-change` (an argv
  array, not one command per line) and `winmuxx doctor` now warns
  when its executable is relative or missing instead of failing
  silently.

- Scratchpad is wired up properly: a Settings → Windows & Layout
  toggle (search lands on the control, not the reference), a
  Scratchpad section in the shortcut catalog (stash / toggle /
  tile-here / return), Hide Scratchpad beside Tile Here on a shown
  scratchpad window's hover bar, and `winmuxx doctor` warnings when
  it is enabled with no binding or bound while disabled.

- Scrolling + minimap is now a Labs feature: experimental, off by
  default, behind `[labs] scrolling-minimap` and Settings → Windows &
  Layout → Labs. Off removes the Scrolling layout choice (default,
  per-workspace, menu bar, Quick Settings), the strip map, the
  three-finger workspace-swipe receiver and the shortcut catalog
  entries, and Scrolling commands fail naming the toggle; a workspace
  already in Scrolling keeps rendering. A config that already binds
  Scrolling commands, defaults to Scrolling, sets a per-workspace
  Scrolling layout or has a `[scrolling]` table keeps it on until the
  key is set explicitly, so existing bindings and vertical swipe
  switching are preserved; `winmuxx doctor` warns when Labs is
  explicitly off but the config still uses Scrolling.

- Removed Sparkle and automatic updates. There is no updater, no
  Check for Updates menu item, no `winmuxx://check-for-updates` route
  and no appcast feed; the app makes no network requests. Update
  manually: download the ZIP and `.sha256` sidecar from the releases
  page, verify with `shasum -a 256 -c`, replace the app. Legacy
  `SPARKLE_PUBLIC_ED_KEY` / `SU_FEED_URL` build variables are ignored
  with a warning; a leftover `SUEnableAutomaticChecks` default is
  harmless. Release builds remain local-signed and not notarized.

- Removed projects. There is one flat workspace list: the sidebar no
  longer pages between projects (no dots, swipe, project menu,
  rename/color/delete or cross-project search), and workspaces saved
  under another project fold into the flat list keeping their names,
  windows and relative order. Default workspaces restore exactly.
  `project` and `move-node-to-project` remain as legacy stubs that
  parse but fail with a clear message; starter project bindings are
  gone. Legacy `workspace-sidebar.project-labels` / `project-colors`
  keys still parse and are ignored; `winmuxx doctor` warns about
  non-Default entries and legacy project bindings. The state snapshot
  no longer exposes `projects` or workspace `projectId`. See ADR-018.

- Removed double-sided tab groups (the Option-click / Option-Tab flip for
  two-window groups) and its Settings toggle. Two-window groups now show a
  tab strip like larger groups. A legacy `window-tabs.double-sided-windows`
  key still parses so old configs load; it is ignored, and `winmuxx doctor`
  warns when it is `true`. This is a deliberate divergence from upstream
  WinMux, where double-sided windows remain an experimental option. The
  accordion layout and any service mode were already absent (upstream
  likewise has only tiles/tab-group layouts and no service mode; generic
  modes stay for AeroSpace config compatibility and the leader mode):
  `accordion`/`stacked` in configs and commands keep giving a tab group,
  as before.

- HUD surfaces (notice, mode hint, minimap, hover bar, secure-input
  indicator) now follow the theme like the palette and sidebar, in light,
  dark and custom themes. Reduce Transparency switches them to opaque
  backgrounds; Increase Contrast strengthens borders and secondary text.
- One canonical name per action across the menu, Quick Settings and
  Settings (e.g. **Window Borders**, **Pause/Resume Window Management**,
  **Automatically Tile New Windows**, **Focus Follows Pointer**,
  **Setup Check**). The hover bar's fullscreen action is now called
  **Fullscreen** (was Focus/Unfocus, which collided with window focus),
  and its other actions are **Swap with Master**, **Stash Window** and
  **Send Window To**.
- `list-windows --workspace <name>` with a workspace that does not exist
  is now an error instead of an empty list.
- Breaking: `focus --dfs-index` is now 1-based like `--tab-index`
  (0 is rejected); scripts using 0-based DFS indices shift by one.
  All focus indices are documented as 1-based in COMMANDS.md.
- Settings numeric controls no longer silently clamp values the config
  parser accepts: animation duration (0–2000 ms), window-actions delay
  (0–5000 ms), border width, tab height and gaps ranges now match the
  parser, and typed values above a slider's range are kept.
- CONFIGURATION.md now lists every root config key in a reference table,
  kept in sync with the parser by a parity test.
- Settings shortcut editors for custom and mode bindings share one
  chord/tap row implementation; behavior and labels are unchanged.

- Settings → Automation → Rules now asks before creating a rule that moves
  windows to a workspace that is not fixed. A named target missing from
  `persistent-workspaces` offers **Pin and create** (the pin is written in
  the same save) or **Create without pinning**; a numeric target warns that
  it is a display position that shifts on reorder even when pinned — pinning
  workspaces 1 to N, as in Where apps open, is offered but does not make the
  rule fixed, and `winmuxx doctor` still warns. An invalid workspace name
  cannot be created or pinned. Editing an existing rule still autosaves
  without asking; a hint under the workspace field explains the same
  warnings instead.
- Config defaults now have a single source of truth: the values in the
  starter/reference config are the values an omitted key parses to, so
  removing a key restores the starter value (a parity test keeps them in
  sync). Behavior change for configs that omit these keys — they previously
  fell back to different struct defaults, and now get the starter values:
  `auto-reload-config` on, `auto-add-new-windows-to-tab-group` on, gaps
  8 inner / 12 outer (partial `[gaps]` tables now fall back per side instead
  of to zero), the workspace sidebar enabled with collapsed width 50 and
  expanded width 280, sidebar clock and date off, `workspace-swipe` on, and
  `height-mode = 'standard'`. Every sidebar height mode now also keeps the
  28 pt menu-bar reveal reserve when the menu bar auto-hides; explicitly
  configuring a mode previously dropped that reserve. Settings sidebar size
  presets shift so the default is Medium (expanded 240/280/320 pt, collapsed
  44/50/56 pt); widths outside the presets still work and show as Custom.
  To keep any previous behavior, set the key explicitly in your config.
- Breaking: `project N` and `move-node-to-project N` now mean the
  auto-named "Project N" shown in the sidebar. Default and renamed
  projects reserve no number, so existing numeric project scripts and
  bindings shift by one: `project 1` (and the starter `alt-cmd-1`) now
  reaches "Project 1" instead of Default. Use the new `project default`
  / `move-node-to-project default` target for the Default project.
  `next`/`prev` still step through every project.
- `winmuxx doctor` now exits non-zero when its report contains an error:
  an invalid or unreadable config file, a recorded config reload
  failure, or missing Accessibility permission. The report still prints
  to stdout either way, and warnings (including a missing config file)
  still exit zero. Scripts that chained `doctor && …` or ran it under
  `set -e` should capture the output and check the exit code separately.
- Workspace numbering is positional (ADR-017): automatic workspaces are
  numbered by their place among automatic workspaces, reordering renumbers
  everywhere at once, and the Change Number override is removed. Persistent
  and explicit names display verbatim and reserve no automatic number;
  numeric-only sidebar labels are ignored.
- `winmuxx doctor` warns about configuration that fights restoration or
  surprises: placement rules targeting a numeric display position (even when
  persistent), an unlisted named workspace, or relocating windows on
  detection; bindings and hooks referencing a mode that does not exist;
  modes with no exit; and numeric-only workspace labels.
- Restart restoration retries survive the startup rebuild: a window that
  first fell back to the wrong workspace is matched again instead of the
  retry being abandoned, so Teams/Muse-style windows return to their saved
  workspace after relaunch.
- Performance: sidebar, HUD and mode-hint rendering avoid redundant layout,
  sorting and hierarchy rebuilds on the keystroke/drag paths, and identical
  config reloads reuse the previous parse.
- Accessibility: the mode HUD announces its binding count and prefixes to
  VoiceOver, Increase Contrast thickens the sidebar separator and is honored
  by overlay chrome, and the resize-preview fallback letter follows the
  resolved light/dark scheme instead of rendering white on near-white.
- Settings pages are eight: Displays merged into General (display
  assignments live there), alongside Workspaces, Windows & Layout, Sidebar,
  Appearance, Shortcuts, Automation and Config & Reference.

- Sidebar state fills are readable at a glance: resting, hover and active cards
  now sit on a clear opacity ladder (0.04 / 0.09 / 0.16) with a stronger active
  stroke, instead of near-invisible tints. Chrome typography uses a five-step
  token scale (10/11/12/13/15pt) and spacing a 4pt grid token scale across the
  sidebar, leader HUD, notices and Settings.

- Settings shortcut edits no longer lose each other when made back to back, reject chords already used by curated actions, workspace bindings or sequences (including equivalent spellings such as `hyper-a`), and leave untouched bindings' TOML lines exactly as written. Quick Settings no longer rewrites the config when it merely refreshes, and reverts a control whose save fails. The `winmuxx://` scheme rejects flag-like targets (`workspace/--back-and-forth`), dot segments and extra path segments, and validates the scheme for check-for-updates too.

- Signed automatic updates: release builds check this fork's Sparkle feed (gfavaro.github.io/WinMuxX/appcast.xml) periodically and from the menu's Check for Updates item, and verify each download's Ed25519 signature before installing. Local builds without an injected feed/key stay inert and make no network requests. The release workflow signs and validates the appcast before publishing, verifies the pinned Sparkle tools download by SHA-256 before executing it, and publishes a checksum sidecar that `shasum -a 256 -c` can actually verify. SECURITY.md, README and llms.txt now describe this traffic accurately instead of promising no network requests.
- Leader/sequence shortcuts: layered key sequences (such as `g-w-1`) with a which-key HUD that narrows as you type, Backspace to step back one layer mid-sequence, and a `winmuxx://` URL scheme for external launchers (workspace, focus, layout, mode, palette, check-for-updates).
- Productization step 1 (public power-user release): README and Quick Start now state the macOS 26+ requirement, the un-notarized Gatekeeper steps, the quit-other-window-managers warning, and an Uninstall section. New docs/KNOWN_ISSUES.md (honest limits and reporting checklist), root SECURITY.md (permissions/network/persisted-data model), .github issue templates with a doctor-output prompt, and a root llms.txt for agent readers. The gf-v* release workflow publishes a SHA-256 checksum sidecar next to the ZIP and says how to verify it; script/release-notes.sh prints the update checklist.

- Skip a tile whose window closed while the workspace was being laid out, instead of crashing with "Can't change weight if TreeNode doesn't have parent".
- Add an `all-displays` menu-bar indicator that lists the workspace each display shows, the main display first, with the focused one in bold, beside the focused workspace's layout icon.
- Add Send to… to the hover bar: a menu of workspaces and displays to move the window to; a floating window is tiled where it lands.
- Add a map in Settings → Automation: drop an app on a workspace to open its windows there; the workspaces up to it are kept so Option-number reaches them.
- Keep the workspace a display showed while that display is away (asleep, still waking, unplugged) across a restart, so it comes back to the display instead of moving to the main one.
- Bring Finder windows back on quit; Finder reports no launch date, so its windows were never recorded.
- Bring parked windows back into view on quit even when they were first seen parked in the corner.
- Focus the window you asked for in an app with several windows, instead of whichever one macOS had as its main window.
- Reorder workspaces by dragging a workspace's header in the sidebar, or with `move-workspace-order up|down`; numbers follow the new order.
- Keep workspace numbers when an empty workspace is removed after a restart, instead of swapping workspaces.
- Look for windows again when the screen unlocks, so a start while the screen was locked no longer leaves windows unmanaged.
- Start the sidebar right below the menu bar on every display, using its measured height, so no gap shows on displays without a notch.
- Set a lone-window width per display in Settings → General → Displays.
- Set the accent color in Settings → Appearance.
- Find far more controls with Settings search; a test now fails when a setting is added without a searchable control.
- Show collapsed sidebar tile hover from the pointer position, on the display under the pointer only, so it no longer lags or sticks.
- Log why a saved window was not restored after a restart, and list the windows still waiting, by workspace and app, in the diagnostics report.
- Tell apart identical windows of one app when restoring after a restart, using where each window was, then the order they were opened.
- Keep a workspace until its saved windows have come back, so apps that are slow to appear after a restart no longer lose their place, and keep the saved layout until the restore finishes.

## 0.7.0

- Return windows to their workspaces after an app quits and relaunches, and match the only window of a relaunched app even when its title changed.
- Keep the saved window layout across logout, restart and shutdown; apps closing their windows as they quit no longer overwrite it.
- Add root `accent-color` to replace the macOS accent in borders, the active tab, the hover bar, the overview and mode indicators.
- Remember a workspace's Scrolling position across restarts, even when it was using another layout at shutdown.
- Show tab groups with an always-visible tab bar again, replacing the pill rail and the hover bar's tab row; remove `layout strip`, which now gives a tab group.
- Draw the sidebar as one surface with the windows beside it, following the window corners.
- Add illustrated layout, command and configuration recipe guides.
- Preserve dangling configuration symlinks during bootstrap and round-trip quoted Unicode CLI arguments.
- Report side-filtered shortcut failures and retry event tap installation for a bounded period.

Released versions are listed on the [GitHub releases page](https://github.com/gfavaro/WinMuxX/releases).
