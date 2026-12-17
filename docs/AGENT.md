# Using AbacaMux from an agent

AbacaMux is schematic-only: geometry, icons and titles, never screen
capture, and it never needs Screen Recording permission. Agents drive
it through the `winmuxx` CLI (legacy name; the binary inside the app
is `Contents/MacOS/winmuxx-cli`, with an `abacamux` helper in
`Contents/Helpers/` that is not on PATH by default).

First, on a new machine:

```sh
winmuxx --version   # client and server hashes must match
```

If they differ, the `winmuxx` symlink probably points at an older app
(for example a rollback copy) and newer commands such as `ctl` will be
missing. Use `/Applications/AbacaMux.app/Contents/MacOS/winmuxx-cli`
directly and tell the user the symlink is stale; the fix is
`ln -sfn /Applications/AbacaMux.app/Contents/MacOS/winmuxx-cli /opt/homebrew/bin/winmuxx`.

Exit code 0 is success, 1 is failure, everywhere below. Errors go to
stderr. Agent-command errors start with a stable code —
`error[stale-world]:`, `error[invalid-json]:`,
`error[unsupported-schema]:`, `error[missing-edit]:`,
`error[validation]:`, `error[protected-path]:` — branch on the code,
not the prose.

## Read-only first

Most questions need no mutation:

| Need | Command | Notes |
|---|---|---|
| Whole desktop, title-free | `winmuxx state --json` | Schema 1 envelope (`schemaVersion`, `revision`, `instanceId`, `state`). See [State API](STATE_API.md). |
| Health check | `winmuxx doctor --json` | `{schemaVersion, ok, accessibilityTrusted, permission, scopedDeniedAppBundleIds, findings, configWarnings, hints, ...}`, no titles; exit code mirrors `ok`. Plain `doctor` is the human report — redact titles before sharing it. |
| Workspaces / monitors / windows | `winmuxx list-workspaces --all --json`, `list-monitors --json`, `list-windows --all --json` | Kebab-case keys (`window-id`, `window-title`), no schema envelope. `list-windows` includes titles. |
| One event, then exit | `winmuxx subscribe state-changed --once` | One newline-delimited JSON snapshot. Without `--once`, subscribe streams until killed — never leave one running. |
| Layout inventory for editing | `winmuxx agent query --no-titles` | Agent snapshot without window/tab titles (`titlesIncluded: false`). Drop `--no-titles` only when titles are needed to identify a window. |
| Something looks wrong | `winmuxx ctl wrong [--note <text>]` | Appends a title-free diagnostic snapshot to the local log `doctor` reads. |

## Permission state (macOS 27.3 split)

`doctor --json`'s `permission` field is the truth; read it before
mutating anything:

| `permission` | Meaning | What an agent should expect |
| --- | --- | --- |
| `allApps` | macOS 27.3+, Bypass System Protections | Every app tiles, including future installs. |
| `scoped` | macOS 27.3+, Choose Apps (Ask First / At Any Time) | Only authorized apps tile. `scopedDeniedAppBundleIds` lists running apps whose windows will not move, park or focus. This is graceful degradation by the user's choice, not a bug: do not retry those windows, do not report layout failures for them, and do not work around it. |
| `none` | macOS 27.3+, no grant | Nothing tiles. `ok` is false and doctor exits non-zero. |
| `legacyGranted` / `legacyMissing` | Before macOS 27.3, binary Accessibility grant | Granted tiles everything; missing tiles nothing. |

`accessibilityTrusted` is the legacy plain-trust answer; on 27.3 it
only means at least one app is allowed, so never treat it as full
access. Scoped is a warning: `ok` stays true and doctor exits zero.
Only `none` / `legacyMissing` fails doctor.

Reporting inaccessible apps: name the **apps only** (name and/or bundle
ID from `scopedDeniedAppBundleIds`), never window titles. Say it
plainly, for example: "AbacaMux is on a scoped Choose Apps grant, so
Bank and Mail are not tiled; everything else is. That is the grant
working as chosen — say the word if you want to change it in Privacy &
Security › System & App Protection Override."

Never ask the user to switch to Bypass without explaining both halves:
why a window manager needs it (it must move, resize, focus and park
windows in every app, including ones installed later, which Choose
Apps cannot promise) and what AbacaMux does **not** do (no screen
capture ever — the Mapa is geometry, icons and titles, so no Screen
Recording; no typing or clicking inside apps; no network requests;
diagnostics stay local). Never change the permission for the user,
never ask for Screen Recording, and on 27.3+ never point at
Accessibility — that pane is for assistive technology there, and
AbacaMux claims no assistive entitlement. Existing grants carry over
the 27.3 update; a fresh prompt after updating is a stale-grant
problem to report, not a reason to re-grant blindly.

Workspace naming trap: a workspace's command `name`, its stable `id`
and its `displayName` are three different things and need not agree
(the `slot` is its current position in the ordered list, ADR-021,
and renumbers on reorder; inventory workspaces are listed in slot
order). Always address workspaces by the `name` from the current
inventory, never by a remembered slot.

## Mutating: query, edit, check, apply

`winmuxx agent skill` prints the full operation reference; load it
before inventing operation names. The safe loop:

```sh
winmuxx agent query --path /tmp/abacamux-agent.json   # or stdout, no --path
# edit only the "edit" object in that exact file
winmuxx agent apply --path /tmp/abacamux-agent.json --dry-run --json
winmuxx agent apply --path /tmp/abacamux-agent.json --json
```

- `check` and `apply --dry-run` validate everything and change
  nothing. `--json` prints a receipt
  `{ok, action, dryRun, schemaVersion, operations, layoutWorkspaces, worldId}`;
  failures print `{ok: false, errors: [...]}` to stderr. Without
  `--json`, `check` prints `OK` and a successful `apply` prints
  nothing — silence plus exit 0 is success.
- The snapshot's `worldId` is a freshness guard. After a successful
  apply it usually changes, so re-applying the same file fails with
  `error[stale-world]:` instead of double-applying: re-query before
  the next change. Focus-only changes do not stale the file.
- An empty `operations` array is a valid no-op. A file with no
  `edit`, or a `schemaVersion` other than 1, is rejected.
- `closeWindow` is irreversible (and `quitAppIfLastWindow` can quit
  the app). Close only when the user asked; prefer `parkWindow` or
  `moveWindowToWorkspace` for "hide this".
- There is no agent undo token. `winmuxx undo-layout` restores the
  focused workspace's layout from before its last layout command; it
  does not reopen closed windows or undo focus changes. Do not
  promise a rollback you cannot do.
- Use a unique `--path` per agent/session instead of a shared fixed
  file, and never write snapshots over the config or app-support
  files (the query refuses protected paths).

## Events and hooks

`winmuxx subscribe state-changed` streams complete replacement
snapshots as newline-delimited JSON (initial snapshot first, unless
`--no-send-initial`); `--all` retains the legacy event set and does
not include `state-changed`. Config hook subprocesses
(`on-focus-changed`, `exec-on-workspace-change`, …) receive the
`WINMUX_*` context described in [State API](STATE_API.md); hooks may
finish out of order, so compare instance/revision or use a single
subscriber.
