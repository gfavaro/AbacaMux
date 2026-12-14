import AppKit
import Common
import Observation
import SwiftUI

/// What the menu bar and tab strips show, shared by every display.
@Observable
public final class TrayMenuModel {
    @MainActor public static let shared = TrayMenuModel()

    init() {}

    var modePresentation: ModePresentation?
    var menuBarWorkspaceIndicator: String = "1"
    var menuBarDisplayIndicators: [MenuBarDisplayIndicator] = []
    var menuBarWorkspaceName: String = ""
    var menuBarWorkspaceArrangement: WorkspaceLayoutName = .dwindle
    /// Is "layouting" enabled
    var isEnabled: Bool = true
    var shortcutHealth: ShortcutHealth = .available
    var shortcutRegistrationRevision: UInt64 = 0
    var workspaces: [WorkspaceViewModel] = []
    var windowTabStrips: [WindowTabStripViewModel] = []
    /// The menu bar's resolved light/dark scheme, reported by the status
    /// item; public state and mode colors read it from here.
    var menuBarColorScheme: ColorScheme?
    var menuBarConfiguration = MenuBarConfig()
    /// Bumped when the wallpaper changes, so whatever samples it samples again.
    var wallpaperRefreshGeneration: UInt64 = 0
}

/// Use the custom label's initial, then an explicit letter or the
/// workspace's positional number. (Bindings never rename a workspace here.)
@MainActor private func menuBarIndicatorText(for workspace: Workspace, focusedWorkspace: Workspace) -> String {
    // Effective label, not the raw config entry: a numeric-only label is
    // ignored here exactly as in the sidebar and tooltips, so the tray
    // number never disagrees with the card or title.
    let customLabel = workspaceEffectiveLabel(workspace.name, labels: config.legacySidebar.workspaceLabels)
    if customLabel?.isEmpty != false,
       let key = workspace.explicitWorkspaceLetter { return key }
    let number = automaticWorkspaceDisplayIndex(workspace, focusedWorkspace: focusedWorkspace)
        ?? Int(workspace.name)
        ?? userFacingWorkspaces(orderedWorkspacesForPresentation(), focusedWorkspace: focusedWorkspace)
            .firstIndex(of: workspace).map { $0 + 1 }
        ?? 1
    let persistentLabel = workspace.isConfiguredPersistent && parsePositiveWorkspaceDisplayIndex(workspace.name) == nil ? workspace.name : nil
    return menuBarWorkspaceIndicator(label: customLabel ?? persistentLabel, number: number)
}

@MainActor func updateTrayText() {
    let focus = focus
    let workspace = focus.workspace
    // Runs on every refresh session; assign only on change so an unchanged
    // session does not invalidate the menu bar / Settings observers.
    let model = TrayMenuModel.shared
    let indicator = menuBarIndicatorText(for: workspace, focusedWorkspace: workspace)
    if model.menuBarWorkspaceIndicator != indicator { model.menuBarWorkspaceIndicator = indicator }
    let mainPoint = mainMonitor.rect.topLeftCorner
    let displayIndicators = mainDisplayFirst(sortedMonitors) { $0.rect.topLeftCorner == mainPoint }.map {
        MenuBarDisplayIndicator(text: menuBarIndicatorText(for: $0.activeWorkspace, focusedWorkspace: workspace),
                                isFocused: $0.activeWorkspace == workspace)
    }
    if model.menuBarDisplayIndicators != displayIndicators { model.menuBarDisplayIndicators = displayIndicators }
    let workspaceName = workspaceDisplayName(workspace.name)
    if model.menuBarWorkspaceName != workspaceName { model.menuBarWorkspaceName = workspaceName }
    if model.menuBarWorkspaceArrangement != workspace.arrangement {
        model.menuBarWorkspaceArrangement = workspace.arrangement
    }
    let workspaces = userFacingWorkspaces(Workspace.all, focusedWorkspace: focus.workspace).map {
        let leaves = $0.allLeafWindowsRecursive
        let apps = leaves.map { $0.app.name?.takeIf { !$0.isEmpty } }.filterNotNil().toSet()
        let dash = " - "
        let suffix = switch true {
            case !apps.isEmpty: dash + apps.sorted().joinTruncating(separator: ", ", length: 25)
            default: ""
        }
        let hasFullscreenWindows = leaves.contains { $0.isFullscreen }
        return WorkspaceViewModel(
            name: $0.name,
            displayName: workspaceDisplayName($0.name),
            suffix: suffix,
            isFocused: focus.workspace == $0,
            isEffectivelyEmpty: !workspaceHasVisibleWindows($0),
            isVisible: $0.isVisible,
            hasFullscreenWindows: hasFullscreenWindows,
        )
    }
    if model.workspaces != workspaces { model.workspaces = workspaces }
}
