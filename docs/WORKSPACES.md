# Workspaces and displays

Persistent workspaces, navigation, multiple monitors and swipes.

## Workspaces to keep

Workspace names use a custom label from `[workspace-sidebar.workspace-labels]`
when configured — labels display as written and travel with the workspace,
except a label that is only a number, which is ignored because numbers are
slot addresses (ADR-021). There is one ordered array of workspaces and
every workspace consumes a slot: its number is its position, computed live,
so reordering renumbers everywhere at once and a numeric command such as
`workspace 2` (or an `alt-2` binding to it) always reaches the second
workspace in the list, whatever its label or internal name. Moving the
seventh workspace to slot 2 makes it answer to `alt-2`. Explicit
non-numeric names and letters display verbatim; a numeric name (automatic
or persistent) displays its current slot. A non-numeric target resolves by
label, then internal name; use `workspace --name <name>` to address a
workspace by identity. Renaming in the
Mapa (Cmd+R, F2, the pencil, or double-clicking the name) saves the custom
label to TOML. Internal workspace IDs remain unchanged. Per-workspace Go
shortcuts live in Settings → Shortcuts.

Settings → Workspaces → Persistent workspaces saves the names to keep, in array
order. Other empty workspaces are collected when no longer needed. Each active display retains a usable workspace, and a temporary blank can stay
visible while you open a window there.

```toml
persistent-workspaces = ["1", "3", "5", "7"]
```

The Mapa lists those persistent workspaces in that order. A numeric
persistent name displays and answers by its slot in the array — with
`["1", "3", "5", "7"]` the four display 1, 2, 3, 4 and `workspace 3`
reaches the workspace named `"5"`. Named entries such as `"Code"` keep
their name; use `workspace --name Code` to select the internal name
explicitly. Custom labels override display names without changing
internal names or slot addresses.

## Where apps open

Use Settings → Automation → Rules to route an app's new windows to a
workspace. A placement rule is only stable when its target is a named
workspace listed in `persistent-workspaces`. A numeric target is a display
position that shifts on reorder even when that number is persistent, and an
unlisted named target can be collected when empty; both fight restart
restoration, as do other relocation commands in a rule (`workspace`, …).
`winmuxx doctor` warns about such rules; use a named persistent target or
remove the rule. Creating a placement rule in Rules asks before saving an
unpinned named or numeric target, and can pin a named target in the same
save; editing an existing rule only shows a hint. The old Automation → Map
tiles are gone: they silently created numeric placement rules that doctor
then warned about. Existing rules and pins are untouched and keep working
under the same warnings.

`minimum-workspace-count` is removed. Startup converts an older count to explicit
persistent names and saves a backup. Existing names and their order are preserved;
missing slots receive the first unused positive numeric names. There is no ongoing
count-based creation or retention. See [migration details](CONFIGURATION.md).

Saved restart assignments protect workspaces while startup is rebuilding their
windows. After startup, stale assignments alone cannot retain an empty workspace.
Live minimized and hidden windows still protect their owning workspaces.
After you explicitly select a workspace, apps launched afterward open there
instead of returning to an old saved destination. Windows of apps already running
remain eligible for restart restoration.

## Projects (removed)

Projects were removed in favour of one flat workspace list (ADR-018).
Workspaces that belonged to a project keep their names, windows and
relative order in the flat list. The `project` and
`move-node-to-project` commands remain as legacy stubs that fail with a
clear message, and `workspace-sidebar.project-labels` /
`project-colors` keys are stripped from the config file at launch.

## Workspace navigation

Empty workspaces are collected when no longer needed. Explicit persistent names,
a visible temporary blank and active display requirements keep the
workspaces that still need to exist. Numeric workspace arguments are display positions; use `workspace --name <name>` to
select an internal workspace name directly.

### Reordering workspaces

Drag a workspace card's header in the Mapa above or below another workspace
(or Shift+arrows on the selected card); a line shows where it will land. `move-workspace-order up|down`
does the same from the keyboard (Settings → Shortcuts → Workspace Order has no
default keys). Numbers follow the new position: moving the second workspace to
the top makes it workspace 1. Windows and display ownership stay as
they were, and the order is kept across restarts. Workspaces listed in
`persistent-workspaces` keep their configured names and fixed positions;
every number follows the array position.

Workspace activation can target a monitor explicitly:

```shell
winmuxx workspace 2 --monitor secondary
winmuxx workspace --name 9
```

Workspace commands resolve navigation and new slots on the focused monitor unless
`--monitor` specifies another display. Existing workspaces retain their owning display.
Selecting a workspace focuses it on its owning display, whether visible or hidden,
without relocating it. Use `move-workspace-to-monitor` or `summon-workspace` explicitly
to move it; subsequent switches remember that display. New, unassigned workspaces
use the focused display or an explicit `--monitor` target.
`workspace next` and `workspace prev` skip workspaces owned by other displays; numbering is global. `workspace-back-and-forth` and `--auto-back-and-forth` use each display's own history.
Selecting a workspace in the Mapa focuses it on its owning display, whether
it was visible or hidden; ordinary selection never relocates it.
Showing a workspace on a chosen display is explicit: a card's display menu,
dragging the card onto another display's name, or Cmd+Option+arrows in the
Mapa (Cmd+Z undoes). On a secondary display, the previous
workspace returns to main, hidden and reachable by shortcuts or swipes. Main can own
multiple workspaces; each secondary is replaced by the explicitly brought workspace.
Reconciliation also returns hidden secondary assignments to main after restoration
or display changes, keeping only the visible workspace on each secondary.
The source gets a local fallback or empty workspace; other displays keep their current
workspace. `move-workspace-to-monitor --swap <target>` instead exchanges the two
displays' visible workspaces: the workspace showing on the target lands on the
source display, with no fallback. A `workspace-to-monitor-force-assignment` on
either workspace refuses the swap and changes nothing, as does swapping a
workspace that is not visible. Forced assignments (`workspace-to-monitor-force-assignment`) work like this: while its display is connected, an assigned workspace shows only there,
selecting it from any display shows it there, and moving it elsewhere is refused.

At launch, display ownership is restored by default, and assignments do not override it. Enable **Settings → General →
Startup → Start workspaces on main display** (`start-workspaces-on-main-monitor = true`)
to start existing workspaces on main instead. Secondary displays receive empty
workspaces. Each secondary display then shows its assigned workspace, if any;
**Automation → After startup**
can run existing `move-workspace-to-monitor` commands for optional startup placement.
The toggle only affects launch, not configuration reloads or normal switching.

## Multiple monitors

All monitors share the flat workspace list. The Mapa groups cards by owning
display; each display shows its own workspace, and each must show a
different one.

## Workspace swipes

**Settings → Gestures → Workspace gesture** offers Off, Vertical, and Horizontal.
Horizontal (the default, like macOS Spaces) switches in presentation order
with left/right, except in Scrolling where that gesture pans columns.
Vertical switches in the same order with up/down. Off leaves the gesture
with macOS. The other axis can open the Mapa: by default a vertical
bottom-to-top swipe opens it (`[mapa] gesture = 'vertical'`) and swiping
back down closes it. If both claim the same axis, workspace swipes keep
it, the Mapa gesture stays inactive and `doctor` warns. Omit the tables
to keep the defaults, or opt out explicitly:

```toml
[workspace-swipe]
enabled = true   # the default; set false to opt out
axis = "horizontal"
sensitivity = 1.0  # 0.5-2.0; higher commits with less travel

[mapa]
gesture = "vertical"  # bottom-to-top opens the Mapa; 'off' disables
```

When **System Settings → Trackpad → More Gestures → Mission Control** uses three
fingers, macOS recognizes the swipe and AbacaMux acts on it,
so starting, resting thumbs and palms, flicks and taking a swipe back behave exactly
as in macOS. AbacaMux keeps the swipe from the Dock;
past the first or last workspace the swipe does nothing. Over a native full-screen
app, while Mission Control is open or while AbacaMux is not taking swipes, macOS gets
the swipe as usual. Mission Control stays on its keyboard shortcut. In a Scrolling
workspace, three-finger left/right scrolls its strip: the columns follow your fingers,
and on release focus goes to the column nearest the middle (with Swipe between
full-screen apps on three fingers). Elsewhere left/right still switches macOS Spaces. While a
window drag is in progress, the swipe does nothing, so
macOS does not open Mission Control underneath. macOS's own release speed decides a flick: a
quick flick switches after a little travel, and flicking back cancels even past
halfway. Quick swipes chain: a swipe begun while the previous switch is still landing
waits for it, then continues from the workspace it reached. Natural
scrolling sets the direction as it does for scrolling: the content follows your
fingers. An event tap reads macOS's
private Dock swipe events (the approach of InstantSpaceSwitcher and iss); it needs
the window-control permission AbacaMux already has (System & App Protection Override on macOS 27.3 and later, Accessibility before it).

A short quick flick or a longer drag followed by release switches to the adjacent
workspace; pulling back before release cancels it. Nothing moves during the gesture:
the switch happens on release. Window dragging/resizing blocks it. With Mission
Control on four fingers or off, AbacaMux does not take the swipe.

Settings → Gestures → Workspace gesture reports which directions AbacaMux can
currently read. Vertical switching uses the macOS Mission Control gesture.
Horizontal panning in Scrolling uses the gesture for switching between
full-screen applications. Each direction requires its own three-finger assignment.
