import Foundation

struct WorkspaceSidebarWorkspaceViewModel: Hashable, Identifiable {
    let name: String
    let projectId: WorkspaceProjectId
    let displayName: String
    let sidebarLabel: String
    let isGeneratedName: Bool
    let monitorScopeId: String
    let monitorName: String?
    let isFocused: Bool
    let isVisible: Bool
    let items: [WorkspaceSidebarItemViewModel]
    /// Accessibility "Move to…" destinations, precomputed at model-build time
    /// so row bodies never re-derive workspace ordering per render. One array
    /// is shared by every workspace in the project and includes this
    /// workspace's own name; the use site filters it out.
    var moveDestinationNames: [String] = []
    /// Lowercased workspace-level search fields, precomputed at build time so
    /// each search keystroke does not re-lowercase every row. Derived from
    /// the fields above, so equality is unchanged in effect.
    let searchText: String

    init(
        name: String,
        projectId: WorkspaceProjectId,
        displayName: String,
        sidebarLabel: String,
        isGeneratedName: Bool,
        monitorScopeId: String,
        monitorName: String?,
        isFocused: Bool,
        isVisible: Bool,
        items: [WorkspaceSidebarItemViewModel],
        moveDestinationNames: [String] = [],
    ) {
        self.name = name
        self.projectId = projectId
        self.displayName = displayName
        self.sidebarLabel = sidebarLabel
        self.isGeneratedName = isGeneratedName
        self.monitorScopeId = monitorScopeId
        self.monitorName = monitorName
        self.isFocused = isFocused
        self.isVisible = isVisible
        self.items = items
        self.moveDestinationNames = moveDestinationNames
        searchText = [displayName, sidebarLabel, name, monitorName]
            .compactMap { $0?.localizedLowercase }
            .joined(separator: " ")
    }

    var id: String { name }
}

struct WorkspaceSidebarMonitorScopeViewModel: Hashable, Identifiable {
    let id: String
    let displayName: String
    let subtitle: String?
    let systemImageName: String
    let isFocusedMonitor: Bool
}
