# AbacaMux (formerly WinMuxX): fork lineage and identity

AbacaMux is gfavaro's personal fork of ZimengXiong/WinMux, itself a fork of
nikitabobko/AeroSpace. It was developed as WinMuxX and replayed onto current
upstream/main in logical batches (identity/build, vendor, config/commands, core,
layouts, UI, Settings, doctor, tests, docs) on branch `replay/abacamux`,
pushed to `abacamux/main` (github.com/gfavaro/AbacaMux). AbacaMux is
mapa-first: WinMux's sidebar and the separate palette were replaced by the
Mapa, a fullscreen schematic overview (geometry, icons and titles only,
never Screen Recording).
Identity decision: the app displays and installs as AbacaMux (`AbacaMux.app`), but
the bundle ID stays `com.gfavaro.winmuxx` and the config stays at
`~/.config/winmuxx/winmux.toml`, so the macOS window-control grant, login item,
recovery state and Gabriel's existing config carry over without re-granting.
Changing the bundle ID would re-ask window-control permission. The CLI keeps the
`winmuxx` name and gains an `abacamux` helper symlink; `winmuxx://` URLs keep
working alongside `abacamux://`.

This fork integrates the six upstream contributions and retains personal defaults
(automatic dwindle and enabled built-in borders). Workspace persistence, display topology handling, learned minimum-size constraints
and the Mapa remain fork changes. Minimum-size observations persist
through the frozen-world state and constrain tile/dwindle fitting; interactive
validation is tracked in the roadmap.

## Repository workflow

- `abacamux`: https://github.com/gfavaro/AbacaMux.git (the fork's home;
  local branch `replay/abacamux` tracks `abacamux/main`)
- `origin`: https://github.com/gfavaro/WinMuxX.git (the pre-replay archive;
  do not push AbacaMux work there)
- `upstream`: https://github.com/ZimengXiong/WinMux.git
- Fork work commits on `replay/abacamux` and pushes to `abacamux/main` once
  checks pass; there are no fork feature branches or pull requests. Never
  rebase or force-push it.
- `contrib/*`: clean upstream contributions, based on `upstream/main`.

The existing six PR branches are preserved. Do not rebase or delete them while
their PRs are open. Weekly synchronization opens a PR, never auto-merges. A merge
conflict stops synchronization for manual resolution. If upstream squash-merges
a contribution, check for duplicate or altered implementations during integration.

```sh
git switch replay/abacamux && git pull --ff-only
# ...commit, run make check, then:
git push abacamux HEAD:main
# For an upstream contribution instead:
git fetch upstream && git switch -c contrib/my-fix upstream/main
```

## App isolation

Release app: `AbacaMux.app`, bundle ID `com.gfavaro.winmuxx` (legacy, kept
so the window-control grant carries over).
Debug app: `AbacaMux-Debug`, bundle ID `com.gfavaro.winmuxx.debug`.
The CLI packaged in the release is `Contents/MacOS/winmuxx-cli` (with an
`abacamux` helper symlink); it connects to the fork socket, not the original
app. Debug CLI builds connect to the debug fork.
The app's displayed name is AbacaMux. Configuration lives in the dedicated `winmuxx` folder. The previous
`winmux-gf/winmux.toml` is copied on first launch when the new file is absent.
Application Support retains `WinMux-GF` to preserve layout and recovery state. Login registration,
diagnostics, and sockets remain separate. No original launch agents are deleted.

The owned config is `${XDG_CONFIG_HOME:-~/.config}/winmuxx/winmux.toml`.
On first launch, an existing original WinMux config is copied, not modified.
If none exists, AeroSpace import is offered; otherwise a
starter config is generated. `--config-path` overrides this selection. Explicitly
sharing a config makes settings edits shared as well. Never run two window managers
at once: distinct bundle IDs do not prevent competing window manipulation.

## Local build and installation

### Workspace selection across monitors

Selecting a workspace already visible on another monitor now focuses it there,
without exchanging workspaces or changing either monitor's history. This applies
to shortcuts, explicit `workspace --monitor`, back-and-forth, and ordinary activation commands. Mapa selection likewise focuses the workspace on its owning display; showing it on a chosen display is an explicit Mapa action.
Hidden workspaces also retain their assigned display during ordinary selection.
Only unassigned/new workspaces use the requested/focused display. Explicit move
and summon commands relocate workspaces. With WinMuxX workspaces, forced assignments
hold: an assigned workspace shows only on its display while it is
connected, and moving it elsewhere is refused.

### Border compatibility

Borders use the private WindowServer renderer when available. If border creation
is unavailable, the app uses a nonactivating, click-through AppKit panel and
keeps updating its geometry without repeatedly retrying the private renderer.

### Chrome appearance (Mapa, tabs, HUDs)

There is no sidebar: AbacaMux is mapa-first, and the Mapa, tab chrome and
HUDs share one chrome theme. The active Settings screen is
`ShortcutSettingsView`, whose Appearance destination is
`ShortcutAppearanceSettingsView`; there is no Sidebar settings page. The
old SwiftUI tray renderer and General screen have been removed; the tray
is owned by `NativeActionMenu`.

`chrome-style = 'liquid-glass'` chooses native glass. The deployment target
is macOS 26, so there is no supported older-system fallback; `solid` is the
non-glass style. `solid` uses opaque preset/custom colors. The key still
lives in the legacy `[workspace-sidebar]` table, which parses for labels
and chrome keys; no sidebar panel is created and no layout inset is
reserved. Reduce Transparency has priority and makes it opaque.
Legacy appearance/background/frosted-tint fields remain parseable, but the current
style selector determines the runtime appearance. Solid text adapts to color
luminance. Wallpaper contrast samples local files off the UI actor, using the
selected edge of each monitor; no screen capture or network access is involved.
Display, Space, wake and appearance events refresh the cached analysis without a
permanent polling timer. A valid static wallpaper sample takes priority over the
shared menu-bar appearance; unsupported dynamic variants use the native fallback.

Settings → Appearance → Menu bar chooses Icon, Workspace or All displays. Workspace shows the
initial of a configured label, otherwise the workspace number, on the focused
monitor. Icon supports color/monochrome. `[menu-bar]` stores these preferences in
TOML. Legacy preferences are imported once. See [configuration](CONFIGURATION.md).

For architecture and validation commands, see [HACKING.md](../HACKING.md).
Investigation and visual-review notes are indexed in [docs/README.md](README.md);
those record historical experiments as well as the final behavior.

### Building

Xcode and the toolchain in `.swift-version` are required; `make xcodeproj` installs
the pinned XcodeGen helper if absent. The build has no Apple team dependency:

```sh
make check
make fork-build BUILD_NUMBER=1
```

Outputs: `.release/AbacaMux.app` and a version/build-number ZIP. The build is not
notarized. By default it uses an ad hoc signature. To keep macOS privacy permissions
across local builds, the script reads a signing identity name from
`${XDG_CONFIG_HOME:-~/.config}/winmuxx/signing-identity` (or `CODESIGN_IDENTITY`);
the same certificate and bundle ID must be retained. CI builds use ad hoc signing;
release builds import the persistent identity from Actions secrets.
Quit the original window manager, then copy the app to `/Applications/AbacaMux.app`
and open it. The build command does not install, launch, or replace any app.
The old upstream `make install` target is intentionally disabled.

## CI and releases

CI runs `make check` on code pushes to `main`, PRs and on demand. PRs and
on-demand runs also build an ad hoc app. CI and releases use the `xcode-27`
runner so the SDK includes the macOS 27 APIs used by the app; the Swift compiler
remains pinned by `.swift-version`. Pushing a `gf-v*` tag runs the release
workflow, which builds, signs and publishes the app ZIP.
Signing import has a two-minute timeout. Hosted runners install certificate trust
in the admin domain with passwordless, noninteractive `sudo -n`; user-domain trust
can display a prompt and stall headless jobs. The release workflow calls
`script/cleanup_signing_identity.py` even after failed/canceled imports. It is
restricted to disposable GitHub-hosted runners. It deletes only our temporary
keychain, certificate/archive and database sidecars. Keychain API deletion has a
30-second timeout and direct file removal as fallback; inability to remove files
still fails cleanup. The workflow also bounds the cleanup step to two minutes.

`remove-trusted-cert` is deliberately avoided: it can hang even with sudo, as
reported in [runner-images#12116](https://github.com/actions/runner-images/issues/12116).
The remaining public trust metadata is discarded with the runner VM, whose disposal
is documented in [GitHub's runner lifecycle](https://docs.github.com/en/actions/how-tos/manage-runners/github-hosted-runners/use-github-hosted-runners).
Tests use fake commands and synthetic files, never local keychains.
Bot-created synchronization PRs do not rely on the normal PR event: synchronization
explicitly dispatches CI on its branch. Check that run in Actions before merging.
If dispatch fails, run CI manually on that branch. GitHub Actions must be allowed
to create pull requests in the fork's Actions settings.
Enable GitHub Actions for this fork if disabled. Releases run only on `gf-v*` tags,
test the code again, and require the tagged commit to be part of `main`.
The tag suffix must match `VERSION`. Build numbers use the GitHub run number.
Increment `VERSION` before a new release, then:

```sh
git tag gf-v0.5.7 main  # example; must match VERSION
git push origin gf-v0.5.7
```

There is no automatic updater: Sparkle, its feed/appcast and the release
signing steps were removed. Updates are manual downloads from the GitHub
release (ZIP plus a `shasum -a 256 -c`-verifiable `.sha256` sidecar).
Legacy `SPARKLE_PUBLIC_ED_KEY` / `SU_FEED_URL` build variables are
tolerated but ignored, with a warning from `script/fork-build.sh`; the
old Sparkle Actions secrets are no longer read and can be deleted.

Release checklist (the workflow does this in order):

1. `make check`, import the signing identity, build the local-signed app.
2. Publish the GitHub release (ZIP plus `.sha256` sidecar).

The build is local-signed and not notarized; that is deliberate (no Apple Developer enrollment).

## Bootstrap verification

Local tests/build results should be recorded separately from hosted CI. Publishing
the branch does not prove the hosted pinned-toolchain build passed. Existing
upstream PRs retain their independent defaults and do not receive fork branding.

Bootstrap local verification (historical, recorded at fork bootstrap; the
counts from then are not current coverage): the Swift and Python suites
passed at that time. The release app and its release CLI were built with
local Apple Swift 6.4.2 / Xcode 27,
not the pinned CI Swift toolchain. Ad hoc signatures and bundled fork metadata
were verified. No app was installed or launched as part of bootstrap verification.
