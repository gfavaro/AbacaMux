import AppKit
import Common

/// Workspace-list maintenance. Projects were removed as a user-facing
/// concept (ADR-018); one implicit container holds the flat order.

@MainActor
func materializePersistedWorkspaces() {
    for rawName in config.persistentWorkspaces {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { continue }
        let workspace = Workspace.get(byName: name)
        workspace.assignProject(workspace.projectId)
        workspace.lifecycle = .durable
        workspace.seedMonitorIfNeeded(mainMonitor)
    }
}

@MainActor
func ensureMinimumWorkspace(monitor: Monitor = mainMonitor) {
    guard !Workspace.all.contains(where: { !$0.isArchived }) else { return }
    _ = createBlankWorkspace(projectId: workspaceProjectDefaultId, monitor: monitor)
}

@MainActor
func renameWorkspaceForSidebar(workspaceName: String, displayName: String) throws {
    guard let workspace = Workspace.existing(byName: workspaceName) else {
        throw WorkspaceMutationError.workspaceNotFound(workspaceName)
    }
    let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty else {
        throw WorkspaceMutationError.emptyName
    }
    // Untouched commits (outside click, unchanged text) and numeric-only
    // text are resets, never labels: numbers alone collide with positional
    // numbering on every surface (see workspaceSidebarEffectiveLabel).
    if trimmedName == workspaceName
        || trimmedName == workspaceDefaultDisplayName(workspaceName)
        || parsePositiveWorkspaceDisplayIndex(trimmedName) != nil
    {
        try resetWorkspaceSidebarName(workspaceName: workspaceName)
        return
    }
    config.workspaceSidebar.workspaceLabels[workspaceName] = trimmedName
    if !isUnitTest {
        try persistWorkspaceSidebarLabel(workspaceName: workspaceName, label: trimmedName)
    }
}

@MainActor
func resetWorkspaceSidebarName(workspaceName: String) throws {
    guard Workspace.existing(byName: workspaceName) != nil else {
        throw WorkspaceMutationError.workspaceNotFound(workspaceName)
    }
    config.workspaceSidebar.workspaceLabels.removeValue(forKey: workspaceName)
    if !isUnitTest {
        try persistWorkspaceSidebarLabel(workspaceName: workspaceName, label: nil)
    }
}


@MainActor
func deleteWorkspaceForSidebar(workspaceName: String) throws {
    guard let workspace = Workspace.existing(byName: workspaceName) else {
        throw WorkspaceMutationError.workspaceNotFound(workspaceName)
    }
    try deleteWorkspace(workspace)
}

