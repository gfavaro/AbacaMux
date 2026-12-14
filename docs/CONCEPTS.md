# Concepts

AbacaMux groups work into **workspaces** in one flat list. A
workspace holds a tree of tiled windows and containers; containers arrange their
windows as tiles or tabs. Floating windows keep their own position above the tiles.

The **Mapa** is the everyday navigation surface: a fullscreen schematic map of every workspace and window, grouped by monitor — geometry, icons and titles only, never screen capture. There is no sidebar and no separate search palette. Configuration lives in the full Settings window and the Tray menu. See [Mapa](MAPA.md).

| Term | Meaning |
| --- | --- |
| Workspace | A tree of windows shown on one display |
| Container | A group of windows arranged as tiles or tabs |
| Label | The name the Mapa (and menus) show; it can differ from the internal name used by commands and configuration |

Persistent workspace names stay available when empty; see
[persistent workspaces](CONFIGURATION.md#persistent-workspaces).

## Displays

Every workspace belongs to a display. Ordinary navigation never changes that owner.

- Selecting a workspace that is visible elsewhere focuses it there. Selecting `Code`
  in the Mapa goes to the display where `Code` lives.
- Selecting a hidden workspace owned by another display shows it there and leaves
  focus where you are, so the Mapa can change another display without pulling
  you away from your work.
- Moving a workspace is explicit: in the Mapa, use a card's display menu, drag
  the card onto another display's name, or Cmd+Option+arrows. Its windows and
  layout move together. Configured display assignments still apply.
- With several displays, the Mapa groups cards by their owning display.

## What AbacaMux is not

AbacaMux workspaces are managed by AbacaMux and are separate from macOS Spaces. Native
macOS fullscreen is separate from AbacaMux's workspace fullscreen command.

AbacaMux saves assignments and layout for restart recovery. See
[configuration and session data](CONFIGURATION.md#configuration-versus-session-data).
