# Known issues and limits

AbacaMux is a personal fork opened to power users. This page lists what is
known to be rough, untested, or deliberately not handled yet — check here
before filing an issue, and include `winmuxx doctor` output when you do.

## Platform

- **macOS 26 or later is required.** The app uses macOS 27 SDK APIs and has no
  fallback for older systems.
- **Not notarized.** Gatekeeper blocks first launch; use the right-click →
  Open path or `xattr -dr com.apple.quarantine` (see
  [Quick start](QUICK_START.md)).
- **Updates are manual.** There is no automatic updater and the app makes
  no network requests; download new builds from the releases page and
  verify the `.sha256` sidecar. See [Security](../SECURITY.md).

## Validation gaps (honest status)

- **Multi-display behavior is test-covered but not visually validated** on a
  multi-display machine by the maintainer (single-display development setup).
- **VoiceOver actions** (Mapa cards and tiles; tab-strip Move Left/Right)
  are implemented and unit-tested but have not had
  a full manual VoiceOver pass.
- **Clean-machine first launch** is covered by the Setup Check flow, but a
  fresh-account run-through is part of the productization roadmap, not done.

## Behavior limits

- **One window manager at a time.** Running AbacaMux alongside AeroSpace,
  yabai, Rectangle or similar makes them fight over the same windows. Quit the
  others first; the Setup Check and `winmuxx doctor` name detected conflicts.
- **Floating/ignored windows are by design.** Dialogs, sheets, settings
  panes, utility popovers, and apps that refuse resizing are classified and
  left alone — see [accessory windows](ACCESSORY_WINDOWS.md).
- **Modal dialogs and sheets** are parked/managed like other windows; AbacaMux
  surfaces the owner workspace and lets macOS place sheets natively rather
  than fighting it.
- **Quit-time writes are synchronous.** Config/state saves on quit and save
  paths are deliberate: async writes would risk data loss at exit. Modal
  confirmation alerts are likewise deliberate.
- **Double-click rename reliability** in the Mapa is unit-tested and was
  observed flaky under synthetic-event testing; if a real double-click on a
  card name only selects, please report it with what focus change preceded it.
  Cmd+R and F2 always rename.

## Reporting

File issues at
<https://github.com/gfavaro/AbacaMux/issues> with:

- `winmuxx doctor` output,
- macOS version and number of displays,
- the smallest steps to reproduce,
- your relevant config section (redact paths and window titles).

See [security](../SECURITY.md) for what never to paste.
