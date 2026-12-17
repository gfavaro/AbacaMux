# Mapa

The Mapa is AbacaMux's navigation surface: a fullscreen schematic overview
of every workspace, grouped by monitor. AbacaMux is mapa-first — there is
no sidebar and no separate window-search palette; both fused into the
Mapa. Each card is one workspace; each window is a rectangle at its real
relative layout geometry, with its app icon, title and state (focused,
floating, minimized, tab group).

The Mapa never captures pixels. It draws geometry, icons and titles only,
so it needs **no Screen Recording permission** — AbacaMux never asks for
one. Accessibility is the only permission it needs.

## Opening and closing

- **Keyboard.** Any binding that used to open the palette or the sidebar
  opens the Mapa: the `palette` and `open-sidebar` commands both land
  here, so existing bindings keep working. The starter config binds
  `ctrl-f = 'open-sidebar'` and `alt-o = 'palette'`; a tap-only modifier
  works too, for example:

  ```toml
  [mode.main.binding-tap]
      right-alt = 'palette'
  ```

  Pressing the same shortcut again closes the Mapa.
- **Gesture.** By default a three-finger bottom-to-top swipe opens the
  Mapa and top-to-bottom closes it (`[mapa] gesture = 'vertical'`),
  while horizontal three-finger swipes switch workspaces, the macOS
  arrangement. In a Scrolling workspace left/right still pans the strip.
  Gestures act where the cursor is: the opening swipe lands the Mapa
  on the display under the pointer (selecting that display's visible
  workspace), and workspace swipes switch the display under the
  pointer — focus only decides where keyboard/menu opens land. The
  closing swipe closes the open Mapa from any display.
- **Menu.** The menu-bar menu's **Search Windows…** opens it.
- **Esc** closes and restores focus to the window you came from.
  **Cmd-Tab** (and other app switches) also close it, without fighting
  the system switcher for focus.

## Keyboard

| Key | Action |
| --- | --- |
| Type | Filter cards by workspace, app or window title |
| Arrow keys | Move the selection between cards |
| Tab / Shift+Tab | Cycle windows inside the selected card |
| Enter | Enter the selected workspace, or focus the searched/Tab-selected window |
| Esc | Close, restoring focus (cancels rename/close confirmation first) |
| Cmd+R, F2, pencil, double-click name | Rename the workspace inline (persisted as its label) |
| Cmd+, | Close the Mapa and open Settings (plain comma still types into the filter) |
| Cmd+W | Close the Mapa like a window, restoring focus |
| Cmd-Tab, Cmd+H, Mission Control keys | Close the Mapa and let macOS switch/hide (no focus fight) |
| Cmd+N | Create an empty workspace on the selected card's display |
| Cmd+Backspace (or the ×) | Close the selected workspace; with windows it asks first, and the windows move to the neighbouring workspace |
| Cmd+Z | Undo the last reorganize action of this Mapa session |
| Shift+arrows | Reorder the selected workspace |
| Option+arrows | Move the Tab-selected window to the adjacent card |
| Cmd+Option+arrows | Show the selected workspace on the display in that direction |

Option+Right past the last card, or Option+Down from the last row,
creates a new workspace holding the Tab-selected window, like dropping it
on the "+" ghost card (not while filtering, when the ghost card is
hidden).

With several displays connected the Mapa draws two lines: every
external display's group on the first line, the main display's group
below it. Each group keeps its (short) display header directly above
its own cards, and the blocks align to the left edge of the panel.
Grouping is presentation only — card headers show the global slot
number large, with the label beside it when the workspace has one,
and alt-N follows the slot array even when the lines interleave
slots. A filter leaving only externals or only main draws one line.

Card width follows each display's aspect ratio at a fixed, short
row height (the ghost matches its group), so cards read horizontal
and tile geometry sits at the display's real proportions — external
groups included: an ultrawide's cards stay wide beside an iPad's
narrower ones on the first line. Cards cap at the panel width
and wrap into rows; the Mapa scrolls vertically. A native-fullscreen window gets its own exceptional card in its
monitor's group, immediately after its origin workspace (no invented
slot; alt-N still addresses the origin). It does not drag between
workspaces. Clicking the card (or Enter/double-click, or searching
"fullscreen", the app, or the title) goes to its Space. The card's
**Exit fullscreen** button (or Ctrl+Cmd+F with it selected) undoes
fullscreen explicitly: the window returns as a tile in its origin
workspace and the exceptional card disappears. AbacaMux never
intercepts or prevents native fullscreen.

## Dragging and reorganizing

The Mapa is also the reorganizer:

- Drag a window rectangle onto another card. The miniature shows the
  same intent zones as a real window drag: edges split
  left/right/above/below, the centre swaps, the top joins as a tab, and
  dropping on the card itself appends. A tab group moves whole.
- The dashed "+" ghost card sits in the main display's group only —
  never under a non-main display, where it read as creating there.
  Clicking it creates an empty workspace on the main display;
  dropping a window on it creates a brand-new workspace holding it on
  the main display (Option+arrows past the last card keeps the
  window's own display instead).
- Drag a card header to reorder spaces; the ghost card and the header
  "New workspace" button create an empty space on the main display,
  Cmd+N on the selected card's display. The new card is selected with
  its rename field open and stays while empty (also across restarts);
  Cmd+Z removes it while empty. Dragging a card onto a card that lives on
  another display swaps the two workspaces between displays (the
  preview says so before you drop; Cmd+Z swaps back, and a
  force-assigned workspace refuses).
- Cmd+Z undoes the last reorganize action of the session (move, reorder,
  create, close, rename). Undoing a drop on "+" returns the window and
  removes the created workspace once it is empty again.

## Which display shows which workspace

Which workspace shows on which display is an explicit choice, never a
side effect of selecting one. A card's display menu, dragging a card
onto another display's name, or Cmd+Option+arrows shows that workspace
on the chosen display: the display it leaves keeps a workspace, the
displaced one becomes an ordinary hidden space, and Cmd+Z returns both.
Dragging a card onto an occupied card on another display instead
swaps the two workspaces, so both keep showing, exchanged — the same
exchange as `move-workspace-to-monitor --swap`. Reorganizing never
switches the visible workspace behind the Mapa, and the cards reload
from the new layout as soon as a drop lands (a tab group is one tile:
a mini tab strip across its top shows each tab's icon and title with
the shown tab highlighted, over stacked-card layers; small tiles
degrade to icon segments, a "+N" overflow, then the tab-count badge.
Tab still cycles every member, and search and VoiceOver name them all).
With one display connected these are graceful no-ops, and a workspace
pinned by `[workspace-to-monitor-force-assignment]` refuses other
displays. Ordinary selection (Enter, shortcuts, menus) still focuses a
workspace where it lives and never relocates it.

## Rename

Cmd+R (configurable, see below), F2, the pencil, or double-clicking the
workspace name renames it inline. The name persists as the workspace
label in `[workspace-sidebar.workspace-labels]` — the legacy table name
is kept so existing labels carry over. Esc cancels the edit.

## Notch and menu bar

The Mapa background is fullscreen, but its content insets below the
display's visible frame, so the header clears the notch on a notched
MacBook and only the menu bar on an external display — including the
auto-hide reveal strip when the menu bar hides, which is reserved so it
cannot land on the search field. Opening glides in following
`[animations]` and Reduce Motion; closing is instant.

Window titles inside the rectangles are budgeted to the rectangle (two
lines, one line, or icon-only when small, with middle truncation so
same-prefix titles stay distinguishable). The full title is in the
tooltip, the selection line under the search field, and VoiceOver, and
filtering always matches the full title.

## Configuration

```toml
[mapa]
hover-trigger = false     # edge-hover opening; not wired yet, off by default
gesture = 'vertical'      # off, vertical (bottom-to-top opens) or horizontal
rename-shortcut = 'cmd-r' # modifiers cmd/ctrl/alt/shift plus one key, or an F-key
```

Both swipe axes are configurable; `gesture = 'off'` disables the Mapa
swipe. If the Mapa gesture and workspace swipes claim the same axis,
workspace swipes keep it, the Mapa gesture stays inactive and
`winmuxx doctor` warns. The swipes read macOS's own three-finger
gestures, so Mission Control (vertical) and Swipe between full-screen
applications (horizontal) must be assigned to three fingers in Trackpad
settings; Setup Check verifies this.

Color follows the shared chrome theme: the root `accent-color` (or the
system accent) plus the `chrome-style` surface settings. There is no
separate Mapa palette to keep in sync.

## Legacy sidebar keys

The `[workspace-sidebar]` table still parses: `workspace-labels` keep
naming workspaces and chrome keys feed the shared theme, but no sidebar
panel is created and no layout inset is reserved for a rail. Doctor
warns while `enabled = true` remains in the table; remove the table or
set `enabled = false` to silence it. See
[configuration](CONFIGURATION.md#mapa) for the full reference.
