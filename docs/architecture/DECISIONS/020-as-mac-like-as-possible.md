# ADR-020: As Mac-like as possible

Status: Accepted (maintainer principle, 2026-12-13: "ser o mais
mac-ish possível" — be as Mac-like as possible, always remember).

## Context

AbacaMux is a window manager, a category that historically imports
Linux/X11 conventions (leader keys, modal modes, config-first UX) and
fights the host system. Gabriel's direction is the opposite: AbacaMux
should feel like a native macOS app that happens to tile windows.
Deviations accumulate quietly — a fullscreen overview that survives
Cmd-Tab, a Settings window that Cmd+, cannot reach, menu items
without the key equivalents every Mac user expects — and each one
makes the app feel foreign.

## Decision

When in doubt, do what macOS does. Concretely:

- **System shortcuts keep their system meaning.** Cmd-Tab switches
  apps (the Mapa closes and gets out of the switcher's way), Cmd+,
  opens Settings, Cmd+W closes the Mapa like a window, Cmd+H hides,
  Cmd+Q quits, Esc cancels/closes restoring focus, Mission Control
  and Space shortcuts belong to macOS. AbacaMux surfaces never trap
  or reinterpret them.
- **Native surfaces, native behaviour.** Standard menus with standard
  key equivalents (Settings… Cmd+,, Quit Cmd+Q), native alerts and
  About panel, Settings window, SF Symbols, system accent colour by
  default, Liquid Glass / solid chrome following the system theme.
- **Accessibility is part of the design.** VoiceOver labels and
  actions on Mapa cards/tiles, Reduce Motion (no glide), Reduce
  Transparency (opaque chrome), Increase Contrast, keyboard focus
  that lands where a Mac user expects (search field in the Mapa).
- **Permissions the Mac way.** Window control only — System & App
  Protection Override on macOS 27.3 and later (Accessibility is for
  assistive technology there, and AbacaMux claims no assistive
  entitlement), Accessibility before it; never Screen Recording — the
  Mapa is schematic precisely so it needs none. A scoped Choose Apps
  grant is respected, not re-asked. No telemetry, no network, no
  updater phoning home.
- **Config is TOML, but Settings is real.** Every user-facing option
  is reachable in the Settings GUI editing the same file; the file
  is not an excuse for a non-native experience.

Where a tiling-window-manager convention and a macOS convention
conflict, macOS wins unless the maintainer explicitly decides
otherwise (recorded in an ADR). New surfaces are audited against
this list before shipping.

## Consequences

- Mapa: Cmd-Tab/app-switch/Space-change closes without focus
  restore; Cmd+, closes and opens Settings; Cmd+W closes restoring
  focus; plain typing (including comma and w) still filters.
- Tray menu: Settings… and Quit carry Cmd+, / Cmd+Q equivalents.
- Settings: standard menu commands (File > Close Cmd+W, Edit, Hide,
  Quit) are kept — only the generated single-window list entry is
  rerouted through `requestWindowOpen`. Esc closes Settings too, after
  deferring to a search/text field with text (first Esc clears, second
  closes), a sheet, IME composition, or shortcut recording (Esc
  cancels recording; Cmd+W cancels recording and closes, as
  MASShortcut intends). Closing by any path returns focus to the
  window that had it before Settings opened, unless workspaces moved
  on or the user already switched apps.
- Deferred, known deviations: Cmd+M in the Mapa (the panel is not
  minimizable; closing on Cmd+M would be a different surprise),
  Tab cycling windows inside a Mapa card instead of standard focus
  traversal (deliberate Mapa navigation, documented), and any
  remaining nonstandard chrome found by future audits.
