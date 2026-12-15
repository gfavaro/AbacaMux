# Quick start

Five minutes from download to a tiled desktop. **Requires macOS 26 or later.**
AbacaMux is a personal fork opened to power users — see
[known issues](KNOWN_ISSUES.md) before reporting a bug.

## 1. Install

Download AbacaMux from the [releases page](https://github.com/gfavaro/AbacaMux/releases)
and move it to `/Applications`, or build it as described in
[HACKING.md](../HACKING.md#build-and-check).

Builds are not notarized yet, so Gatekeeper blocks the first launch. Either
right-click (or Control-click) the app and choose **Open**, then confirm, or
clear the quarantine flag once:

```sh
xattr -dr com.apple.quarantine /Applications/AbacaMux.app
```

Quit any other window manager (AeroSpace, yabai, Rectangle, Magnet, …) first —
two managers moving the same windows fight. The Setup Check (step 2) warns
about ones it detects.

## 2. Grant access

Open AbacaMux and allow window control when macOS asks. A tiling window
manager has to move, resize, focus and park windows in every app you use —
including apps you install later — so what it needs depends on your macOS:

- **macOS 27.3 and later:** Accessibility is for assistive technology, and
  AbacaMux is not assistive technology. Apps that control other apps are
  governed by **System & App Protection Override** (Privacy & Security).
  **Bypass System Protections** lets AbacaMux tile every app, present and
  future; macOS guards it with strong warnings and your password, which is
  exactly why the choice is yours. **Choose Apps** also works: AbacaMux
  then tiles only the apps you allow (**Ask First** asks you per app,
  **At Any Time** allows the ones you picked) and leaves the rest
  completely alone — it does not move, park or focus them, and it will not
  keep asking. Setup Check and `winmuxx doctor` name the running apps that
  are not authorized, so the degradation is never a mystery. Grants made
  before 27.3 carry over; you should not be asked again just for updating.
- **Before macOS 27.3:** allow **Accessibility** when macOS asks, or enable
  AbacaMux manually under Privacy & Security › Accessibility.

Either way it is the only permission AbacaMux needs. It never asks for
Screen Recording — the Mapa is schematic (geometry, icons, titles), never
a screenshot. It does not type or click inside your apps, makes no network
requests, and keeps its diagnostics on your Mac. AbacaMux keeps running
without the grant and explains the fix in Settings → General → **Setup
Check** and in its menu; with a scoped grant it tiles the authorized apps
and says so there instead of nagging.

## 3. Try it

1. Open two ordinary windows. AbacaMux tiles them in the current workspace.
2. Press `ctrl-f` (or swipe three fingers bottom-to-top) to open the Mapa;
   type to filter, arrows/Tab to select, Enter to enter a space, Esc to close.
3. In the Mapa, drag a card header to reorder it and Cmd+R to rename it.
4. Open **Settings** from the AbacaMux menu for detailed configuration.

## 4. If a window won't tile

Some windows stay floating on purpose: dialogs, sheets, settings panes,
utility popovers, and windows whose apps refuse resizing are classified as
floating or ignored so AbacaMux never fights them with the app. See
[accessory windows](ACCESSORY_WINDOWS.md) for how classification works and
[known issues](KNOWN_ISSUES.md) for other limits.

## 5. If something looks wrong

- Settings → General → **Setup Check** looks for missing or scoped
  window-control access (naming the running apps that are not authorized),
  other window managers and trackpad gestures that clash with AbacaMux (in native
  mode, Spaces settings instead). It opens once on first launch if something needs
  attention.
- `winmuxx doctor` prints the config path, the window-control state
  (Bypass, scoped with the unauthorized running apps, or missing),
  displays and conflicting window managers. Scoped is a warning and still
  exits zero; no grant at all is an error.
- After an interrupted session, see [recovery](MENU_BAR.md#recovery) and
  [reliability](RELIABILITY.md).
- Check [known issues](KNOWN_ISSUES.md) before filing; include `winmuxx doctor`
  output and your config section. Never paste window titles or private paths
  from a real session if you can avoid it.

## 6. Uninstall

1. Quit AbacaMux (menu → Quit). Windows return to their original frames.
2. Remove the app and the optional CLI link:

   ```sh
   rm -rf /Applications/AbacaMux.app
   rm -f /opt/homebrew/bin/winmuxx   # only the symlink you created, if any
   ```

3. Remove your data (optional; keep it if you may reinstall):

   ```sh
   rm -rf ~/.config/winmuxx \
     "$HOME/Library/Application Support/WinMux-GF"
   ```

4. In Privacy & Security, remove AbacaMux from System & App Protection
   Override (macOS 27.3 and later) or Accessibility (earlier macOS).
   Login-item registration is removed with the app; if you enabled
   “start at login”, double-check Login Items afterwards.

## Next

[Concepts](CONCEPTS.md), then [layouts](LAYOUTS.md) and [recipes](RECIPES.md).
Keep the [command guide](COMMANDS.md) and [configuration](CONFIGURATION.md) nearby.
