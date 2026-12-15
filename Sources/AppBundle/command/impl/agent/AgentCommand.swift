import AppKit
import Common
import Foundation

struct AgentCommand: Command {
    var isQuery: Bool { args.subcommand.val != .apply }
    let args: AgentCmdArgs
    var shouldResetClosedWindowsCache: Bool { args.subcommand.val == .apply }
    var canSkipPostCommandRefresh: Bool { args.subcommand.val != .apply }

    func run(_ env: CmdEnv, _ io: CmdIo) async throws -> Bool {
        switch args.subcommand.val {
            case .query:
                let snapshot = try await AgentSnapshot.query(includeTitles: !args.noTitles)
                guard let json = JSONEncoder.winMuxDefault.encodeToString(snapshot) else {
                    return io.err("error[internal]: Failed to encode agent snapshot")
                }
                if let path = args.path {
                    if agentWritePathIsProtected(path) {
                        return io.err("error[protected-path]: Refusing to write agent snapshot to a protected path: \(path)")
                    }
                    do {
                        try json.write(to: URL(filePath: path), atomically: true, encoding: .utf8)
                    } catch {
                        return io.err("error[write-failed]: Failed to write agent snapshot to \(path): \(error.localizedDescription)")
                    }
                    return true
                }
                return io.out(json)
            case .check, .apply:
                let isApply = args.subcommand.val == .apply
                let request: AgentRequest
                do {
                    request = try AgentRequest.read(path: args.path.orDie())
                } catch {
                    return agentFailure(io, json: args.json, errors: ["error[invalid-json]: Failed to read agent JSON: \(describeAgentJsonError(error))"])
                }
                let errors = try await request.validate()
                if !errors.isEmpty {
                    // Validation errors that already carry a stable code keep
                    // it; the rest are operation/layout validation failures.
                    let coded = errors.map { $0.hasPrefix("error[") ? $0 : "error[validation]: \($0)" }
                    return agentFailure(io, json: args.json, errors: coded)
                }
                if isApply, !args.dryRun {
                    try await request.apply()
                }
                if args.json {
                    let receipt = AgentReceipt(
                        ok: true,
                        action: isApply ? "apply" : "check",
                        dryRun: isApply && args.dryRun,
                        schemaVersion: AgentRequest.supportedSchemaVersion,
                        operations: request.operations.count,
                        layoutWorkspaces: request.layoutWorkspaceCount,
                        worldId: currentAgentWorldId(),
                    )
                    guard let json = JSONEncoder.winMuxDefault.encodeToString(receipt) else {
                        return io.err("error[internal]: Failed to encode agent receipt")
                    }
                    return io.out(json)
                }
                if !isApply {
                    return io.out("OK")
                }
                if args.dryRun {
                    return io.out("OK (dry-run, nothing applied)")
                }
                return true
            case .skill:
                return io.out(agentSkillText)
        }
    }
}


/// Machine-readable result of `agent check` / `agent apply --json`.
/// `worldId` is the world after the command, so an agent can tell its
/// snapshot is spent and re-query instead of re-applying blindly.
private struct AgentReceipt: Encodable {
    let ok: Bool
    let action: String
    let dryRun: Bool
    let schemaVersion: Int
    let operations: Int
    let layoutWorkspaces: Int
    let worldId: String
}

private struct AgentFailure: Encodable {
    let ok: Bool
    let errors: [String]
}

/// Failures go to stderr in both modes; --json only changes the shape,
/// so stdout stays reserved for snapshots and receipts.
private func agentFailure(_ io: CmdIo, json: Bool, errors: [String]) -> Bool {
    if json, let encoded = JSONEncoder.winMuxDefault.encodeToString(AgentFailure(ok: false, errors: errors)) {
        return io.err(encoded)
    }
    return io.err(errors.joinErrors())
}

/// A socket caller may name any `--path`; refuse to clobber AbacaMux's own
/// config/state files or system locations. The atomic write already replaces
/// a symlink itself rather than following it.
@MainActor
private func agentWritePathIsProtected(_ path: String) -> Bool {
    let standardized = URL(filePath: path).standardizedFileURL.path
    if standardized == configUrl.path { return true }
    if ["/System/", "/usr/", "/etc/", "/bin/", "/sbin/", "/Library/"].contains(where: { standardized.hasPrefix($0) }) {
        return true
    }
    if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent(winMuxAppSupportDirectoryName).path,
       standardized == support || standardized.hasPrefix(support + "/")
    {
        return true
    }
    return false
}

private func describeAgentJsonError(_ error: Error) -> String {
    func path(_ codingPath: [any CodingKey]) -> String {
        let result = codingPath.map(\.stringValue).joined(separator: ".")
        return result.isEmpty ? "<root>" : result
    }
    switch error {
        case DecodingError.keyNotFound(let key, let context):
            return "missing key '\(key.stringValue)' at \(path(context.codingPath)): \(context.debugDescription)"
        case DecodingError.typeMismatch(_, let context):
            return "type mismatch at \(path(context.codingPath)): \(context.debugDescription)"
        case DecodingError.valueNotFound(_, let context):
            return "missing value at \(path(context.codingPath)): \(context.debugDescription)"
        case DecodingError.dataCorrupted(let context):
            return "invalid data at \(path(context.codingPath)): \(context.debugDescription)"
        default:
            return error.localizedDescription
    }
}

private let agentSkillText = """
    ---
    name: winmux-agent
    description: Use when arranging AbacaMux windows through the experimental agent JSON interface. Query to a file, read that exact file, edit it, then apply that exact file.
    ---

    # AbacaMux Agent

    You MUST use the file workflow. Do not guess operation names. Do not search the repository for docs. This skill is the command reference.

    Required workflow for every user request:
    1. Query the current state into a JSON file:
       `winmuxx agent query --path /tmp/winmux-agent.json`
    2. Read the file you just wrote:
       `/tmp/winmux-agent.json`
       Important: `query --path` writes the JSON to the path. It does not print the JSON to stdout. Running `ls /tmp/winmux-agent.json` is not enough; you must read the file contents.
    3. Edit only the `edit` object inside `/tmp/winmux-agent.json`.
       Treat `schemaVersion`, `snapshotId`, `worldId`, `inventory`, and `reasoning` as read-only context. Do not edit titles, app names, frames, panes, workspace inventory, or the world id.
    4. For a small change, replace the entire `edit.operations` array with only the operations for the current user request. Do not append to operations left by an earlier request.
    5. For a full workspace redesign, edit `edit.layout.workspaces` instead of `edit.operations`.
    6. Apply the same file:
       `winmuxx agent apply --path /tmp/winmux-agent.json`
    7. If apply says the JSON is stale or the `worldId` does not match, discard `/tmp/winmux-agent.json`, run the query command again, read the new file, redo the edit, and apply again.
    8. Return a short summary of what changed.

    Discovery and version check (do this first on a new machine):
    - The CLI is `winmuxx` (legacy name). It is usually a symlink to
      `/Applications/AbacaMux.app/Contents/MacOS/winmuxx-cli`; an
      `abacamux` helper also ships inside the app at
      `Contents/Helpers/abacamux`, but it is not on PATH by default.
    - Run `winmuxx --version`. Client and server hashes must match. If
      they differ, the symlink probably points at an older app (for
      example a rollback copy): use the AbacaMux.app CLI path above
      directly, and tell the user the symlink is stale. Newer commands
      such as `ctl` are missing from an old client.
    - Exit code 0 means success, 1 means failure. Errors go to stderr
      and start with a stable code such as `error[stale-world]:`,
      `error[invalid-json]:`, `error[unsupported-schema]:`,
      `error[missing-edit]:`, `error[validation]:` or
      `error[protected-path]:`. Branch on the code, not the prose.

    Read-only first; most questions need no mutation:
    - `winmuxx state --json`: versioned, title-free snapshot
      (schemaVersion 1, revision, displays, workspaces, windows,
      focus). Workspace `name` is the command name; `id` and
      `displayName` are different things and need not agree with it —
      always address workspaces by `name` from the inventory.
    - `winmuxx doctor --json`: structured health summary (ok,
      permission, scopedDeniedAppBundleIds, config warnings, hints)
      with the same exit-code rule as text doctor. `permission` is
      the truth: allApps (Bypass System Protections, macOS 27.3+),
      scoped (Choose Apps — windows of scopedDeniedAppBundleIds apps
      will not move; do not retry them or call it a layout bug), none,
      or legacyGranted/legacyMissing before 27.3.
      accessibilityTrusted on 27.3 only means at least one app is
      allowed. Scoped is graceful degradation by the user's choice:
      report inaccessible apps by name/bundle ID only, never window
      titles, and expect authorized apps to tile normally. Never
      change the user's permission, never ask for Screen Recording
      (no screen capture ever), and on 27.3+ point at Privacy &
      Security > System & App Protection Override, not
      Accessibility. Never ask the user to switch to Bypass without
      explaining why a window manager needs it (move, resize, focus
      and park windows in every app, including future installs) and
      what AbacaMux does not do (no screen capture, no typing or
      clicking in apps, no network requests, local diagnostics).
      Plain
      `doctor` is the human report; redact window titles before
      sharing it.
    - `winmuxx list-workspaces --all --json`,
      `list-monitors --json`, `list-windows --all --json`: small
      lists. Their JSON keys are kebab-case (`window-id`,
      `window-title`) and there is no schema envelope, unlike
      `state`/`agent` camelCase. `list-windows` includes titles.
    - `winmuxx subscribe state-changed --once`: print the initial
      title-free snapshot as one JSON line and exit. Without `--once`
      subscribe streams newline-delimited JSON until killed; an agent
      that only needs the current state should use `--once` or
      `state --json`, never leave a subscription running.
    - `winmuxx agent query --no-titles`: the agent snapshot without
      window/tab titles (`titlesIncluded: false`). Prefer it when you
      only need geometry, workspaces or ids, or when the snapshot
      will be logged or shared. Query without `--path` prints the
      snapshot JSON to stdout.

    Safety, dry-run and undo:
    - Preview with `winmuxx agent check --path <file> --json` or
      `winmuxx agent apply --path <file> --dry-run --json`. Both
      validate everything and change nothing. A successful
      `apply --json` prints a receipt {ok, action, dryRun,
      operations, layoutWorkspaces, worldId}; failures print
      {ok: false, errors: [...]} to stderr and exit 1. Without
      `--json`, check prints `OK` and a successful apply prints
      nothing — silence plus exit 0 is success, not a hang.
    - Apply is not idempotent by file: after a successful apply the
      worldId usually changes, so re-applying the same file fails
      stale instead of double-applying. Re-query before the next
      change. An empty operations array is a valid no-op; a file
      with no `edit`, or a schemaVersion other than 1, is rejected.
    - `closeWindow` is irreversible and `quitAppIfLastWindow` can
      quit the app: only close when the user asked, and prefer
      `parkWindow`/`moveWindowToWorkspace` for "hide this".
    - There is no agent undo token. `winmuxx undo-layout` puts back
      the focused workspace's layout from before its last layout
      command; it does not reopen closed windows or undo focus
      changes. Say so instead of promising a rollback.
    - Never use screen capture to understand the desktop: AbacaMux
      is schematic-only (geometry, icons, titles) and needs no
      Screen Recording permission. `ctl wrong` records a title-free
      diagnostic snapshot when something looks off.

    Usually skip the separate check command. `apply` validates before changing anything. Use `winmuxx agent check --path /tmp/winmux-agent.json` only for complex edits or after a failed apply.

    The file includes a `worldId` freshness guard. If windows move, close, change fullscreen state, or the user manually changes the layout, discard the file and query again.

    For small changes, replace the entire `edit.operations` array. Do not append to old operations unless the user asked for one multi-step batch. Prefer operations for focus, moving one window, moving one tab group, swapping, placing one pane, setting AbacaMux fullscreen, closing, or parking windows.

    For full workspace setup, edit `edit.layout.workspaces`. Use layout mode for requests like "set up my coding workspace" or "organize all windows into workspaces".

    Use `windowId` for one window. Use `tabGroupId` for the whole tab group. If the user says "tab group", "tabs", "tap group", or "the whole group", do not move only the active window. `createTabGroup` takes `tabs`; `windows` is accepted as an alias.

    If the user says "all Chrome windows" or "all IDEs", scan every item in `inventory.windows` and include every matching `windowId`. Do not stop after the first match. Also inspect `inventory.tabGroups`, because an existing tab group may already contain more matching windows.

    If you create a tab group in `edit.operations` and need to refer to it later in the same operations array, give it a temporary `tabGroupId` and reuse that exact value later. Example: create with `"tabGroupId": "tabgroup-chrome"` and then refer to `{ "tabGroupId": "tabgroup-chrome" }`. The alias is only for the current apply; after applying, query again to see the real persistent tab group id.

    Read the query file before choosing IDs:
    - Find windows in `inventory.windows`. Match by `appName`, `title`, and `windowId`.
    - Find whole tab groups in `inventory.tabGroups`. Use `tabGroupId` when moving or editing the whole group.
    - Find current layout in `reasoning.panes`, `reasoning.relations`, and `reasoning.rawTrees`.
    - Use `size` and `sizeAxis` from the query file to understand current proportions before resizing.
    - Never invent a `windowId`, `paneId`, `tabGroupId`, or workspace name if the query file already gives the correct value.

    Canonical operation type names are camelCase. Common snake_case aliases are accepted, but prefer the exact schemas below.

    Pane refs:
    - Window: `{ "windowId": 123 }` or pane id `"pane-123"`
    - Tab group: `{ "tabGroupId": "tabgroup-123" }` or pane id `"pane-tabgroup-123"`

    All `edit.operations` commands:
    - `focusWindow`: `{ "type": "focusWindow", "windowId": 123 }`
    - `focusWindow` by match: `{ "type": "focusWindow", "match": { "appName": "Google Chrome", "titleContains": "Docs" } }`
    - `focusWorkspace`: `{ "type": "focusWorkspace", "workspace": "2" }`
    - `moveWindowToWorkspace`: `{ "type": "moveWindowToWorkspace", "windowId": 123, "workspace": "2", "focus": true }`
    - `moveTabGroupToWorkspace`: `{ "type": "moveTabGroupToWorkspace", "tabGroupId": "tabgroup-123", "workspace": "2", "focus": true }`
    - `swapPanes`: `{ "type": "swapPanes", "paneId1": "pane-123", "paneId2": "pane-456" }`
    - `swapPanes` alt: `{ "type": "swapPanes", "a": { "windowId": 123 }, "b": { "tabGroupId": "tabgroup-456" } }`
    - `placePane`: `{ "type": "placePane", "pane": { "windowId": 123 }, "relation": "below", "target": { "windowId": 456 } }`
    - `createTabGroup`: `{ "type": "createTabGroup", "tabGroupId": "tabgroup-chrome", "workspace": "1", "tabs": [123, 456, 789], "activeWindowId": 123 }`
    - `createTabGroup` alt: `{ "type": "createTabGroup", "tabGroupId": "tabgroup-chrome", "windows": [123, 456, 789] }`
    - `addWindowToTabGroup`: `{ "type": "addWindowToTabGroup", "windowId": 123, "tabGroupId": "tabgroup-456", "activeWindowId": 123 }`
    - `moveWindowOutOfTabGroup`: `{ "type": "moveWindowOutOfTabGroup", "windowId": 123 }`
    - `setActiveTab`: `{ "type": "setActiveTab", "tabGroupId": "tabgroup-123", "windowId": 456 }`
    - `setWinMuxFullscreen`: `{ "type": "setWinMuxFullscreen", "windowId": 123, "value": true, "noOuterGaps": true }`
    - `setFloating`: `{ "type": "setFloating", "windowId": 123, "value": true }`
    - `closeWindow`: `{ "type": "closeWindow", "windowId": 123, "quitAppIfLastWindow": true }`
    - `parkWindow`: `{ "type": "parkWindow", "pane": { "windowId": 123 }, "workspace": "__agent_parked" }`
    - `setPaneSize`: `{ "type": "setPaneSize", "pane": { "windowId": 123 }, "size": 0.8 }`
    - `setPaneSize` percent alt: `{ "type": "setPaneSize", "pane": { "tabGroupId": "tabgroup-123" }, "sizePercent": 80 }`
    - `setPaneSize` vertical split: `{ "type": "setPaneSize", "pane": { "windowId": 123 }, "axis": "vertical", "size": 0.75 }`
    - `setWorkspaceLayout`: `{ "type": "setWorkspaceLayout", "layout": { "name": "1", "arrangement": "master", "layout": { "kind": "window", "windowId": 123 } } }`

    `setWorkspaceLayout.arrangement` optionally selects `dwindle` or `master`; omitted arrangement retains the existing workspace mode. Nested groups remain separate from the arrangement.

    For a small change, the `edit` object in the queried file should look like this. Keep the rest of the queried file unchanged:
    ```json
    {
      "edit": {
        "operations": [
          { "type": "focusWindow", "windowId": 123 }
        ]
      }
    }
    ```

    Relations for `placePane`: `leftOf`, `rightOf`, `above`, `below`.

    AbacaMux fullscreen is not macOS native fullscreen. Use `setWinMuxFullscreen`.

    If the user wants a window not to show in the current workspace but does not ask to close it, use `parkWindow` or `moveWindowToWorkspace`, not native minimize.

    Full layout mode:
    - Edit `edit.layout.workspaces`.
    - Replace `edit.operations` with an empty array unless the user explicitly asked for extra operations in the same batch.
    - Prefer layout mode when the user asks to design or reorganize a workspace, especially when the request includes exact sizes like "80/20", "left takes 80%", or multiple groups/panes in one workspace.
    - A split's `direction` describes how children are arranged: `horizontal` means left/right; `vertical` means top/bottom.
    - Workspace layout shape: `{ "name": "coding", "layout": <layoutNode>, "focus": { "windowId": 123 }, "floating": [{ "windowId": 456 }] }`
    - Split node: `{ "kind": "split", "direction": "horizontal", "children": [<layoutNode>, <layoutNode>], "size": 0.5 }`
    - Window node: `{ "kind": "window", "windowId": 123, "size": 0.5 }`
    - Tab group node: `{ "kind": "tabGroup", "tabs": [123, 456], "activeWindowId": 123, "size": 0.5 }`
    - Directions: `horizontal`, `vertical`.
    - `size` is a proportional share of the parent split. Use `0.8` for 80%. `80` and `sizePercent: 80` are also accepted. If a sibling omits `size`, it receives an equal share of the remaining space.
    - For `setPaneSize`, add `"axis": "vertical"` when resizing a top/bottom split and `"axis": "horizontal"` when resizing a left/right split. Without `axis`, AbacaMux uses the nearest split containing the pane.
    - For "Chrome 80%, IDE column 20%, terminal below IDE", use a horizontal root split with Chrome tab group `size: 0.8` and a vertical split `size: 0.2` containing the IDE tab group and terminal.

    For a full layout redesign, the `edit` object in the queried file should look like this. Keep the rest of the queried file unchanged:
    ```json
    {
      "edit": {
        "layout": {
          "workspaces": [
            {
              "name": "1",
              "layout": {
                "kind": "split",
                "direction": "horizontal",
                "children": [
                  { "kind": "window", "windowId": 123, "size": 0.8 },
                  { "kind": "window", "windowId": 456, "size": 0.2 }
                ]
              },
              "focus": { "windowId": 123 }
            }
          ]
        }
      }
    }
    ```
    """
