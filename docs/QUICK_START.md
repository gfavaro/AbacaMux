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

Open AbacaMux and allow **Accessibility** when macOS asks. AbacaMux uses it to read
and position app windows. It never asks for Screen Recording — the Mapa is
schematic (geometry, icons, titles), never a screenshot. If the prompt
never appears, enable AbacaMux manually under Privacy & Security ›
Accessibility. AbacaMux keeps running without the grant and explains the fix in
Settings → General → **Setup Check** and in its menu.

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

- Settings → General → **Setup Check** looks for missing Accessibility access,
  other window managers and trackpad gestures that clash with AbacaMux (in native
  mode, Spaces settings instead). It opens once on first launch if something needs
  attention.
- `winmuxx doctor` prints the config path, permissions, displays and conflicting
  window managers.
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

4. In Privacy & Security › Accessibility, remove AbacaMux from the list.
   Login-item registration is removed with the app; if you enabled
   “start at login”, double-check Login Items afterwards.

## Next

[Concepts](CONCEPTS.md), then [layouts](LAYOUTS.md) and [recipes](RECIPES.md).
Keep the [command guide](COMMANDS.md) and [configuration](CONFIGURATION.md) nearby.
