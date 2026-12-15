# Security and privacy

WinMuxX is a personal fork, maintained by one person. This page is the exact
data model — what the app touches, persists, and sends — so you can decide
whether to trust it.

## Permissions

- **Window control only.** AbacaMux uses the standard macOS Accessibility
  APIs to observe, focus, move, and resize windows. On macOS 27.3 and
  later that access is governed by System & App Protection Override —
  Accessibility itself is reserved for assistive technology, and AbacaMux
  claims no assistive entitlement. Bypass System Protections allows every
  app; Choose Apps allows only the apps you pick, and AbacaMux then leaves
  the rest alone and does not keep asking. Before 27.3 the same access is
  the Accessibility grant. System Integrity Protection stays on; no
  private entitlement is required for core tiling.
- **Never Screen Recording.** The app does not capture the screen and does not
  request that permission. It also does not type or click inside your apps.

## Network

- **No network requests.** There is no telemetry, analytics, crash
  reporting or automatic updater. Updates are manual downloads from the
  releases page; verify the ZIP against its `.sha256` sidecar before
  replacing the app.
- The local CLI talks to the running app over a **private per-user Unix
  socket** in `$TMPDIR` (`com.gfavaro.winmuxx-<user>.sock`, mode `0700`, with
  an ownership check; if that path would exceed the Unix socket length limit
  it falls back to `/tmp/com.gfavaro.winmuxx-<user>.sock`). Socket-originated commands cannot execute shell commands.

## Persisted data (local only)

- **Config**: `~/.config/winmuxx/winmux.toml` (your settings, rules, labels).
- **State and recovery**: `~/Library/Application Support/WinMux-GF/` —
  saved layout, window frames for restoration, and the recovery journal
  (mode `0600`). Window titles are used in memory for matching and
  diagnostics; treat state files as private.
- **Diagnostics**: `winmuxx doctor` output is generated locally. Redact
  window titles and paths before pasting it into an issue.

## Reporting a vulnerability

Open a private report via GitHub Security Advisories on this repository
(**Security → Report a vulnerability**) rather than a public issue, especially
for anything in the socket surface, config parsing, or state restoration.
Include the version (`winmuxx doctor` header), steps to reproduce, and the
impact you observed. There is no bounty program; expect best-effort response
times from a single maintainer.
