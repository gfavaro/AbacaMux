import AppKit

@MainActor
func clearWorkspaceSidebarModelState() {
    TrayMenuModel.shared.workspaceSidebarWorkspaces = []
    TrayMenuModel.shared.workspaceSidebarMonitorScopes = []
    TrayMenuModel.shared.workspaceSidebarShowsMonitorSelector = false
    WorkspaceSidebarPanel.refreshAll()
}

@MainActor
func applyWorkspaceSidebarModelState(_ state: WorkspaceSidebarModelState) {
    // One compare pass: each field is written only when it differs, so views
    // observing one field are not redrawn by a change to another. Comparing
    // the whole state first and then each field again deep-compared the
    // workspace list twice on every refresh.
    let model = TrayMenuModel.shared
    var changed = false
    if model.workspaceSidebarWorkspaces != state.workspaces {
        model.workspaceSidebarWorkspaces = state.workspaces
        changed = true
    }
    if model.workspaceSidebarMonitorScopes != state.monitorScopes {
        model.workspaceSidebarMonitorScopes = state.monitorScopes
        changed = true
    }
    if model.workspaceSidebarFocusedMonitorScopeId != state.focusedMonitorScopeId {
        model.workspaceSidebarFocusedMonitorScopeId = state.focusedMonitorScopeId
        changed = true
    }
    if model.workspaceSidebarShowsMonitorSelector != state.showsMonitorSelector {
        model.workspaceSidebarShowsMonitorSelector = state.showsMonitorSelector
        changed = true
    }
    if model.workspaceSidebarTopPadding != state.topPadding {
        model.workspaceSidebarTopPadding = state.topPadding
        changed = true
    }
    WorkspaceSidebarPanel.syncVisiblePanelModelsFromShared()
    if changed || WorkspaceSidebarPanel.visiblePanels.isEmpty {
        WorkspaceSidebarPanel.refreshAll()
    }
}
