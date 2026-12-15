<p align="center">
  <img src="resources/app-icon/abacamux-icon.svg" width="96" alt="AbacaMux logo">
</p>

<h1 align="center">AbacaMux</h1>

<p align="center">A mapa-first tiling window manager for macOS: every workspace on one schematic map — geometry, icons and titles only, never screen capture — with Dwindle tiling and room to work on ultrawide displays.</p>

<p align="center">
  <a href="https://github.com/gfavaro/AbacaMux/releases">Download</a> ·
  <a href="docs/QUICK_START.md">Quick start</a> ·
  <a href="docs/README.md">Documentation</a> ·
  <a href="docs/FORK.md">Fork guide</a> ·
  <a href="HACKING.md">Development</a>
</p>

AbacaMux is a native macOS tiling window manager built around the **Mapa**: a
fullscreen schematic overview of every workspace, grouped by monitor, where each
window is a rectangle at its real layout geometry with its app icon and title.
There is no sidebar and no separate search palette — navigation, search and
reorganizing all happen on the map, and because it draws geometry, icons and
titles only, it never needs Screen Recording permission. AbacaMux groups windows
into workspaces, tiles them with Dwindle by default, and restores layouts after
restart or crash. It is a personal fork by gfavaro (formerly WinMuxX), based on
[ZimengXiong/WinMux](https://github.com/ZimengXiong/WinMux), itself a fork of
[nikitabobko/AeroSpace](https://github.com/nikitabobko/AeroSpace). WinMux is
sidebar-first, and its tab groups and intent zones live on here; the Mapa,
Dwindle, HoverBar, Tray actions, ScratchPad, explicit external-monitor workspace
choice and the macOS-close UI are AbacaMux's own layer. The icon is Everforest
"Dwindle Mapa": the active space as a tall sage tile beside quiet neighbours,
shipping in Default, Dark, Clear and Tinted renditions. Guiding principle: as
Mac-like as possible — when in doubt, AbacaMux does what macOS does (Cmd-Tab
switches apps, Cmd+, opens Settings, Cmd+W closes the Mapa; see ADR-020).
For continuity, the bundle ID (`com.gfavaro.winmuxx`), config
path (`~/.config/winmuxx/winmux.toml`) and CLI name (`winmuxx`, also `abacamux`)
keep their legacy names, so the window-control grant and existing config carry over.

Status: daily-use personal fork, opened to power users. Expect rough edges.

> It is not a compositor. macOS draws every window; AbacaMux moves ordinary windows through the Accessibility API. Private APIs are used only for optional borders and workspace swipes, with fallbacks where available.

## Highlights

- **Dwindle tiling** by default, with built-in window borders and optional master,
  tabbed and Scrolling layouts. See [layouts](docs/LAYOUTS.md).
- **Ultrawide friendly.** A lone window keeps a centered width you choose.
  See [windows](docs/WINDOWS.md#lone-windows-and-fullscreen-width).
- **Mapa** — one fullscreen schematic map of all workspaces and windows:
  type to filter, arrows/Tab/Enter to navigate, drag rectangles between
  cards to reorganize, Cmd+R to rename. Geometry, icons and titles only;
  no Screen Recording, ever. See [Mapa](docs/MAPA.md).
- **Persistent workspaces** with the names and order you pick, and
  display. See [workspaces](docs/WORKSPACES.md).
- **Tab groups** that share one tile, with a tab bar above them.
- **Tap-only shortcuts** (a right-Option tap can open the Mapa) and
  per-side modifiers. See [shortcuts](docs/SHORTCUTS.md).
- **Recovery.** Windows return to their saved layout after a restart, and the menu
  can restore original frames after a crash. See [menu bar](docs/MENU_BAR.md).

## Install

**Requires macOS 26 or later.** AbacaMux is a personal fork opened to power
users: expect rough edges, and please file issues with `winmuxx doctor` output
attached (see [known issues](docs/KNOWN_ISSUES.md) first).

1. Download the ZIP from [releases](https://github.com/gfavaro/AbacaMux/releases)
   and move `AbacaMux.app` to `/Applications`.
2. Builds are not notarized yet, so Gatekeeper blocks the first launch. Either
   right-click (or Control-click) the app and choose **Open**, then confirm, or
   clear the quarantine flag once:

   ```sh
   xattr -dr com.apple.quarantine /Applications/AbacaMux.app
   ```

3. Grant window control when macOS asks (or in Settings → General →
   Setup Check). On macOS 27.3 and later that is **System & App Protection
   Override**: Bypass System Protections tiles every app, Choose Apps tiles
   only the ones you allow. Before 27.3 it is **Accessibility** under
   Privacy & Security. AbacaMux never asks for Screen Recording. See
   [Quick start](docs/QUICK_START.md#2-grant-access) for what each choice
   means and what AbacaMux never does.
4. Quit any other window manager (AeroSpace, yabai, Rectangle, Magnet, …)
   before using AbacaMux — two managers moving the same windows fight. The
   Setup Check warns about ones it detects.
5. Optionally link the CLI. The link follows future updates; pick another
   directory in your `PATH` if you don't use Homebrew.

   ```sh
   ln -s /Applications/AbacaMux.app/Contents/MacOS/winmuxx-cli /opt/homebrew/bin/winmuxx
   ```

Updates are manual: AbacaMux has no automatic updater and makes no network
requests. Download the ZIP and its `.sha256` sidecar from the releases page
into the same folder, verify with
`shasum -a 256 -c AbacaMux-<version>-<build>.zip.sha256`, quit AbacaMux,
replace the app, and relaunch. Your config and state carry over. To uninstall, follow [Uninstall](docs/QUICK_START.md#6-uninstall).

To build from source, run `make fork-build BUILD_NUMBER=<new-number>` and install
`.release/AbacaMux.app` as described in [HACKING.md](HACKING.md). Fork builds use
the configured local signing identity, are not notarized, and make no
network requests. The upstream Homebrew cask installs WinMux, not AbacaMux.

## First run

AbacaMux writes `~/.config/winmuxx/winmux.toml` on first launch. Without window-control permission it stays running, does not tile, and explains the fix in Setup Check and the menu. With a scoped Choose Apps grant it tiles only the authorized apps and names the rest there.

1. Open two ordinary windows. AbacaMux tiles them in the current workspace.
2. Press `ctrl-f` (or swipe three fingers bottom-to-top) to open the Mapa; type to filter, Enter to enter a space, drag a card header to reorder, Cmd+R to rename, Esc to close.
3. Open **Settings** from the AbacaMux menu for detailed configuration. Everyday pages are always visible; Automation and Config & Reference sit under Advanced. **Find settings** searches by name, TOML key, or description.
4. If something misbehaves, open Settings → General → **Setup Check**, or run `winmuxx doctor`.

Run `winmuxx --help` for every CLI command, or `winmuxx <command> --help` for one.
Help works without the app running. The [command guide](docs/COMMANDS.md) groups them.

| Settings page | What it controls |
| --- | --- |
| General | Setup Check, pause/resume, start at login, config reload, display assignments |
| Workspaces | Persistent names and order, workspace shortcuts |
| Windows & Layout | New-window behavior, layout, ultrawide width, pointer focus, tab strips |
| Appearance | Glass or solid style, menu-bar indicator, motion, spacing, borders |
| Shortcuts | Editable window-management shortcuts |
| Automation | Startup and event commands |
| Config & Reference | Full TOML editor with validation and reference |

Settings writes the same TOML file the app reads and applies changes through
configuration reload. Drafts survive page switches, and a failed save can be
retried. See [configuration](docs/CONFIGURATION.md).

## What is different in this fork

AbacaMux has its own identity, CLI, configuration and recovery state. Releases use
`gf-v` tags in this repository.

- Selecting a workspace already visible on another display focuses it there;
  it is never relocated as a side effect. In the Mapa, showing a workspace
  on a chosen display is an explicit action (display menu, drag, or
  Cmd+Option+arrows) with Cmd+Z undo.
- Learned application minimum sizes constrain layouts. Borders fall back to AppKit
  when the private renderer is unavailable.
- The menu starts with Go to Workspace, Send Window To and Arrange Windows
  (layout, Float / Tile Window, Fullscreen, Retile), and offers recovery after
  an interrupted session.

### Migrating

The fork owns `${XDG_CONFIG_HOME:-~/.config}/winmuxx/winmux.toml`. On first launch
it copies the previous `winmux-gf/winmux.toml`, or an original WinMux config if no
fork config exists, without modifying the source. With neither, AeroSpace import
is offered; otherwise a starter config is generated. `--config-path` selects an
explicit file. See [configuration ownership](docs/FORK.md#app-isolation).

## Known limits

- **Window-control access is required.** macOS asks on first launch
  (System & App Protection Override on macOS 27.3 and later, Accessibility
  before). Without it, AbacaMux cannot read or move windows; with a scoped
  Choose Apps grant it tiles only the authorized apps.
- **Not notarized.** Fork builds are signed locally. macOS may show a warning on
  first launch; right-click → Open to bypass it.
- **Not a compositor.** AbacaMux moves ordinary windows through the Accessibility
  API. It cannot draw inside them or composite their contents.
- **Private APIs for borders and swipes.** Window borders use a private
  WindowServer renderer when available, with an AppKit fallback. Three-finger
  workspace swipes use a private dock-swipe gesture receiver. Both can break on
  future macOS versions.
- **No multi-space support.** AbacaMux manages windows on the current macOS
  desktop (Space). It does not create or switch Spaces.

## Guides

| Learn | Configure | Contribute |
| --- | --- | --- |
| [Quick start](docs/QUICK_START.md) | [Configuration](docs/CONFIGURATION.md) | [Principles](docs/PRINCIPLES.md) |
| [Concepts](docs/CONCEPTS.md) | [Windows](docs/WINDOWS.md) | [Contributing](CONTRIBUTING.md) |
| [Layouts](docs/LAYOUTS.md) | [Workspaces](docs/WORKSPACES.md) | [HACKING](HACKING.md) |
| [Recipes](docs/RECIPES.md) | [Mapa](docs/MAPA.md) | [Testing](docs/TESTING.md) |
| [Commands](docs/COMMANDS.md) | [Shortcuts](docs/SHORTCUTS.md) | [Roadmap](docs/ROADMAP.md) |

The [documentation index](docs/README.md) lists everything else.

## Credits

AbacaMux is based on [ZimengXiong/WinMux](https://github.com/ZimengXiong/WinMux).
Configuration and command support also build on
[AeroSpace](https://github.com/nikitabobko/AeroSpace).
