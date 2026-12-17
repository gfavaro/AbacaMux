import Common
import Foundation
import HotKey

func isDraftWorkspaceName(_ name: String) -> Bool {
    name.hasPrefix(draftWorkspacePrefix)
}

func draftWorkspaceIndex(_ name: String) -> Int? {
    guard isDraftWorkspaceName(name) else { return nil }
    let suffix = name.replacingOccurrences(of: draftWorkspacePrefix, with: "")
    return Int(suffix)
}

@MainActor
func clearWorkspaceLabelIfNeeded(_ workspaceName: String) {
    guard config.legacySidebar.workspaceLabels.removeValue(forKey: workspaceName) != nil else { return }
    if !isUnitTest {
        try? persistWorkspaceLabel(workspaceName: workspaceName, label: nil)
    }
}

/// Only internal sidebar draft names are recycled, so only their stale labels go. A label
/// the user wrote for a workspace that does not exist yet (one a rule or a window will
/// create) stays in the config (WinMux issue #27).
@MainActor
func clearOrphanedWorkspaceLabels() {
    // Persistent workspaces may not have been created yet, but they are not orphans:
    // their configured labels must survive until the workspace first appears.
    for workspaceName in config.legacySidebar.workspaceLabels.keys
    where isDraftWorkspaceName(workspaceName) && runtime.workspaces.workspace(named: workspaceName) == nil
    {
        clearWorkspaceLabelIfNeeded(workspaceName)
    }
}

/// The workspace's slot number: its 1-based place in the ordered
/// user-facing array (ADR-021). Every user-facing workspace has one,
/// whatever its naming style; the number is an address, not identity.
@MainActor
func workspacePresentationDisplayIndex(_ workspace: Workspace, focusedWorkspace: Workspace? = nil) -> Int? {
    workspaceSlotIndex(workspace, focusedWorkspace: focusedWorkspace ?? focus.workspace)
}

@MainActor
func workspaceDefaultDisplayName(_ workspaceName: String) -> String {
    if let workspace = Workspace.existing(byName: workspaceName) {
        if let letter = workspace.explicitWorkspaceLetter { return letter }
        // Explicit non-numeric names display verbatim and travel with the
        // workspace; numeric names (automatic or persistent) display the
        // slot the workspace currently occupies.
        if parsePositiveWorkspaceDisplayIndex(workspaceName) == nil,
           !workspace.usesAutomaticDisplayName || workspace.isConfiguredPersistent {
            return workspaceName
        }
        if let index = workspacePresentationDisplayIndex(workspace) {
            return "Workspace \(index)"
        }
        // A slot not yet presented still uses its provisional name number.
        if let number = parsePositiveWorkspaceDisplayIndex(workspaceName) {
            return "Workspace \(number)"
        }
        return workspaceName
    }
    if let index = draftWorkspaceIndex(workspaceName) {
        return "Workspace \(index)"
    }
    return workspaceName
}

/// The label to honor for a workspace, if any. A label that is only a number
/// on an automatically named workspace is always corruption — an
/// unchanged-number rename commit or stray keystrokes captured by the rename
/// editor — because slot numbers are computed, never labeled. Ignoring such
/// labels here self-heals existing configs (e.g. `workspace-labels.5 = "7"`,
/// which made that workspace display as "Workspace 7").
@MainActor
func workspaceEffectiveLabel(_ workspaceName: String, labels: [String: String]) -> String? {
    // Labels display as written — except numbers alone: a numeric-only
    // label collides with positional numbering everywhere (sidebar, tray,
    // alt-N), so it is ignored and the workspace shows its position.
    // The rename writer likewise treats numeric text as a reset.
    guard let label = labels[workspaceName]?.trimmingCharacters(in: .whitespacesAndNewlines),
          !label.isEmpty,
          parsePositiveWorkspaceDisplayIndex(label) == nil
    else { return nil }
    return label
}

@MainActor
func workspaceDisplayName(_ workspaceName: String) -> String {
    if let configuredName = workspaceEffectiveLabel(workspaceName, labels: config.legacySidebar.workspaceLabels) {
        return configuredName
    }
    return workspaceDefaultDisplayName(workspaceName)
}

/// Full titles use the workspace noun once, including for custom labels.
func workspaceTitle(_ displayName: String) -> String {
    let lowercased = displayName.lowercased()
    if lowercased == "workspace" || lowercased.hasPrefix("workspace ") { return displayName }
    return "Workspace \(displayName)"
}

/// Natural order for visible workspace lists. Equal labels keep their existing order.
func workspaceTitlePrecedes(_ lhs: String, _ rhs: String) -> Bool {
    let prefix = "workspace "
    func label(_ title: String) -> String {
        title.lowercased().hasPrefix(prefix) ? String(title.dropFirst(prefix.count)) : title
    }
    let left = label(lhs)
    let right = label(rhs)
    switch (Int(left), Int(right)) {
        case let (a?, b?): return a < b
        case (_?, nil): return true
        case (nil, _?): return false
        case (nil, nil): return left.localizedStandardCompare(right) == .orderedAscending
    }
}

/// Only direct Go bindings name a workspace. Send, relative and compound bindings
/// can have different keys and do not identify one destination.
/// Per-workspace shortcut resolution walks every main-mode binding and, for
/// direct targets, the display-index allocation. Sidebar rows re-evaluate
/// it on every render (every drag event), so memoize briefly: keyed by the
/// allocation signature (renumbering invalidates) with a short TTL for
/// binding/config changes.
@MainActor
private var navigationShortcutCache: [WorkspaceId: (signature: Int, computedAt: Date, result: (key: String, notation: String)?)] = [:]

@MainActor
func clearWorkspaceNavigationShortcutCache() {
    navigationShortcutCache.removeAll()
}

@MainActor
func workspaceNavigationShortcut(_ workspace: Workspace) -> (key: String, notation: String)? {
    let signature = automaticWorkspaceDisplayIndicesSignature(in: workspace.projectId, focusedWorkspace: workspace)
    if let cached = navigationShortcutCache[workspace.id],
       cached.signature == signature,
       Date().timeIntervalSince(cached.computedAt) < 0.5
    {
        return cached.result
    }
    let result = computeWorkspaceNavigationShortcut(workspace)
    navigationShortcutCache[workspace.id] = (signature: signature, computedAt: Date(), result: result)
    return result
}

@MainActor
private func computeWorkspaceNavigationShortcut(_ workspace: Workspace) -> (key: String, notation: String)? {
    let bindings = config.modes[mainModeId]?.bindings.values.sorted {
        $0.descriptionWithKeyNotation > $1.descriptionWithKeyNotation
    } ?? []
    for binding in bindings {
        guard binding.commands.count == 1, let command = binding.commands.first as? WorkspaceCommand,
              command.args.monitorDescription == nil else { continue }
        let key = binding.keyCode.toString().uppercased()
        guard key.utf8.count == 1, key.first?.isLetter == true || key.first?.isNumber == true else { continue }
        if let name = command.args.internalName {
            if name.raw == workspace.name { return (key, binding.descriptionWithKeyNotation) }
        } else if case .direct(let name) = command.args.target.val,
                  findDirectWorkspaceTarget(named: name.raw, from: workspace) === workspace {
            return (key, binding.descriptionWithKeyNotation)
        }
    }
    return nil
}

/// One entry of a `[workspace-sidebar.<table>]` table; a nil value removes it. The key is quoted
/// because workspace names may contain dots, which a TOML path would split.
private func legacySidebarEntryEdit(table: String, key: String, value: String?) -> SettingsConfigEdit {
    SettingsConfigEdit(
        section: "workspace-sidebar.\(table)",
        key: settingsQuotedString(key),
        renderedValue: value.map(settingsQuotedString),
    )
}

func workspaceLabelEdit(workspaceName: String, label: String?) -> SettingsConfigEdit {
    legacySidebarEntryEdit(table: "workspace-labels", key: workspaceName, value: label)
}

/// Persist a rename label into the user's config file under
/// `[workspace-sidebar.workspace-labels]`, so labels survive restarts
/// exactly where existing configs already keep them.
@MainActor
func persistWorkspaceLabel(workspaceName: String, label: String?) throws {
    try ConfigFileStore.edit(at: preferredEditableConfigUrl()) {
        applyingSettingsConfigEdits([workspaceLabelEdit(workspaceName: workspaceName, label: label)], to: $0)
    }
}
