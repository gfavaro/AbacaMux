import Foundation

/// One display's sidebar: the shared flat workspace list, as that display's panel shows it.
@MainActor
func workspaceSidebarSnapshot(shared: TrayMenuModel, panel: WorkspaceSidebarPanelState) -> WorkspaceSidebarSnapshot {
    let visibleWorkspaceNames = visibleWorkspaceNamesForSidebar(
        workspaces: shared.workspaceSidebarWorkspaces,
        selectedMonitorScopeId: panel.selectedMonitorScopeId,
        focusedMonitorScopeId: shared.workspaceSidebarFocusedMonitorScopeId,
    )
    return WorkspaceSidebarSnapshot(
        workspaces: shared.workspaceSidebarWorkspaces,
        monitorScopes: shared.workspaceSidebarMonitorScopes,
        selectedMonitorScopeId: panel.selectedMonitorScopeId,
        targetMonitorScopeId: panel.targetMonitorScopeId,
        focusedMonitorScopeId: shared.workspaceSidebarFocusedMonitorScopeId,
        visibleWidth: panel.visibleWidth,
        // Hover is shared; the panel under the pointer shows it, on a workspace it lists.
        hoveredWorkspaceName: panel.pointerIsInside ? sanitizedWorkspaceSidebarHoveredWorkspaceName(
            visibleWorkspaceNames: visibleWorkspaceNames,
            hoveredWorkspaceName: shared.workspaceSidebarHoveredWorkspaceName,
        ) : nil,
        dropPreview: shared.workspaceSidebarDropPreview,
        configuration: panel.configuration,
        // Reorder state is one active drag (one pointer), stored shared, but only
        // the panel the drag is on shows the carried card and slide-aside; other
        // displays keep their resting layout. A nil scope (drag began outside a
        // panel) shows everywhere rather than nowhere.
        reorderPreview: shared.workspaceSidebarReorderPreview.flatMap {
            $0.monitorScopeId == nil || $0.monitorScopeId == panel.targetMonitorScopeId ? $0 : nil
        },
        reorderDrag: shared.workspaceSidebarReorderDrag.flatMap {
            $0.monitorScopeId == nil || $0.monitorScopeId == panel.targetMonitorScopeId ? $0 : nil
        },
    )
}
