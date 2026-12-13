import Foundation

/// The flat workspace list for the selected display scope (ADR-018:
/// projects are gone, so there is no per-project grouping).
func workspaceSidebarVisibleWorkspaces(
    workspaces: [WorkspaceSidebarWorkspaceViewModel],
    selectedScopeId: String,
    focusedMonitorScopeId: String,
) -> [WorkspaceSidebarWorkspaceViewModel] {
    workspaces.filter {
        workspaceSidebarWorkspaceMatchesScope(
            $0,
            selectedScopeId: selectedScopeId,
            focusedMonitorScopeId: focusedMonitorScopeId,
        )
    }
}

func workspaceSidebarWorkspaceIsOnOtherDisplay(
    _ workspace: WorkspaceSidebarWorkspaceViewModel,
    selectedScopeId: String,
) -> Bool {
    guard selectedScopeId != workspaceSidebarDefaultScopeId,
          selectedScopeId != workspaceSidebarFocusedScopeId
    else {
        return false
    }
    return workspace.monitorScopeId != selectedScopeId
}

/// Showing on another display right now, not merely owned by one. Most workspaces another display
/// owns are hidden; only the one it shows is marked, as WinMux marked workspaces in use there.
func workspaceSidebarWorkspaceIsShownOnOtherDisplay(
    _ workspace: WorkspaceSidebarWorkspaceViewModel,
    selectedScopeId: String,
) -> Bool {
    workspace.isVisible && workspaceSidebarWorkspaceIsOnOtherDisplay(workspace, selectedScopeId: selectedScopeId)
}
