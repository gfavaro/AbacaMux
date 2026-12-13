import AppKit

@MainActor
func updateWorkspaceSidebarModel() async {
    let signpostState = signposter.beginInterval("updateWorkspaceSidebarModel")
    defer { signposter.endInterval("updateWorkspaceSidebarModel", signpostState) }
    guard TrayMenuModel.shared.isEnabled, config.workspaceSidebar.enabled else {
        clearWorkspaceSidebarModelState()
        return
    }

    pruneCachedWindowTitles()
    let state = await buildWorkspaceSidebarModelState()
    applyWorkspaceSidebarModelState(state)
}
