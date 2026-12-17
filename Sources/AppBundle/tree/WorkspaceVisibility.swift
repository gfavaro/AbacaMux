@MainActor
func orderedUserFacingWorkspaces(in scope: WorkspaceScope, focusedWorkspace: Workspace? = nil) -> [Workspace] {
    userFacingWorkspaces(orderedWorkspaces(in: scope), focusedWorkspace: focusedWorkspace)
}

@MainActor
func orderedUserFacingWorkspaces(in projectId: WorkspaceProjectId, focusedWorkspace: Workspace? = nil) -> [Workspace] {
    userFacingWorkspaces(orderedWorkspaces(in: projectId), focusedWorkspace: focusedWorkspace)
}

@MainActor
func workspaceHasVisibleWindows(_ workspace: Workspace) -> Bool {
    !workspace.rootTilingContainer.isEffectivelyEmpty ||
        !workspace.floatingWindows.isEmpty
}

@MainActor
func workspaceOwnedMinimizedWindows(_ workspace: Workspace) -> [Window] {
    macosMinimizedWindowsContainer.children.filterIsInstance(of: Window.self).filter {
        if $0.minimizedOriginWorkspace === workspace { return true }
        switch $0.layoutReason {
            case .macos(_, let prevWorkspaceName): return prevWorkspaceName == workspace.name
            case .standard: return false
        }
    }
}

@MainActor
func workspaceHasLifecycleWindows(_ workspace: Workspace) -> Bool {
    !workspace.isEffectivelyEmpty || !workspaceOwnedMinimizedWindows(workspace).isEmpty
}

/// Names of workspaces that own a macOS-minimized window, from one scan of
/// the minimized container. Checking each workspace against the container
/// instead made a full sidebar build O(workspaces x minimized windows).
@MainActor
func minimizedWindowOwnerWorkspaceNames() -> Set<String> {
    Set(macosMinimizedWindowsContainer.children.filterIsInstance(of: Window.self).compactMap { window in
        if let origin = window.minimizedOriginWorkspace { return origin.name }
        switch window.layoutReason {
            case .macos(_, let prevWorkspaceName): return prevWorkspaceName
            case .standard: return nil
        }
    })
}

/// Visibility derives from workspace state alone (windows, visibility,
/// persistence, restoration, retained slots). `focusedWorkspace` is accepted
/// for call-site symmetry with upstream and is intentionally unused.
@MainActor
func isUserFacingWorkspace(_ workspace: Workspace, focusedWorkspace: Workspace? = nil) -> Bool {
    isUserFacingWorkspace(workspace, minimizedOwnerNames: nil)
}

/// `minimizedOwnerNames` is the precomputed `minimizedWindowOwnerWorkspaceNames()`
/// set for batch callers; nil scans the minimized container for this one
/// workspace (preserving the short-circuit for single checks).
@MainActor
func isUserFacingWorkspace(_ workspace: Workspace, minimizedOwnerNames: Set<String>?) -> Bool {
    return !workspace.isArchived &&
        (
            workspaceHasVisibleWindows(workspace) ||
                workspace.isVisible ||
                workspace.isConfiguredPersistent ||
                workspace.isUserCreatedEmpty || workspace.isEmptiedByClosure ||
                workspaceIsAwaitingRestoredWindows(workspace.name) ||
                (minimizedOwnerNames?.contains(workspace.name) ?? !workspaceOwnedMinimizedWindows(workspace).isEmpty) ||
                workspaceIsRetainedEmptySlot(workspace)
        )
}

@MainActor
func userFacingWorkspaces(_ workspaces: [Workspace], focusedWorkspace: Workspace? = nil) -> [Workspace] {
    let minimizedOwnerNames = minimizedWindowOwnerWorkspaceNames()
    return workspaces.filter { isUserFacingWorkspace($0, minimizedOwnerNames: minimizedOwnerNames) }
}
