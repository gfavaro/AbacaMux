---
name: abacamux-agent
description: Use when an agent needs to inspect or arrange AbacaMux windows/workspaces on macOS through the winmuxx CLI — read-only state/doctor/list queries, the experimental agent layout JSON, subscriptions, or diagnostics. Not for changing AbacaMux source code.
---

# Driving AbacaMux as an agent

AbacaMux is schematic-only (geometry, icons, titles); never use
screen capture to understand the desktop, and never ask for Screen
Recording permission.

1. Verify the CLI first: `winmuxx --version` — client and server
   hashes must match. If they differ, the symlink likely points at
   an older app; use
   `/Applications/AbacaMux.app/Contents/MacOS/winmuxx-cli` directly
   and tell the user.
2. Read before mutating: `winmuxx state --json` (title-free,
   schema 1), `winmuxx doctor --json` (health, exit code mirrors
   `ok`), `list-workspaces|list-monitors|list-windows --all --json`
   (kebab-case keys; list-windows includes titles).
   `winmuxx subscribe state-changed --once` prints one snapshot line
   and exits; never leave a plain subscription running.
3. For layout changes, run `winmuxx agent skill` and follow it: it
   is the operation reference. Query (`agent query --no-titles`
   when titles are not needed), edit only the `edit` object,
   preview with `agent apply --dry-run --json` (or `agent check`),
   then `agent apply --json` and read the receipt.
4. Exit 0 is success, 1 is failure; errors are on stderr with stable
   codes such as `error[stale-world]:`. After a successful apply,
   re-query — the same file will not apply twice.
5. Address workspaces by inventory `name`, never by remembered
   number, `id` or `displayName`. `closeWindow` is irreversible;
   prefer parking/moving unless the user asked to close. There is
   no agent undo token (`undo-layout` only restores the focused
   workspace's previous layout).

Full guide: [docs/AGENT.md](../../../docs/AGENT.md) and
[docs/STATE_API.md](../../../docs/STATE_API.md).
