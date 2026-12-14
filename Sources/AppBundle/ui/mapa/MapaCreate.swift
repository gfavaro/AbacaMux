import AppKit
import Common
import Foundation

/// The three ways to ask the Mapa for a new empty workspace. They do
/// not all land on the same display, so the entry point is explicit
/// instead of an optional display key whose nil meant two things.
enum MapaCreateEntry: Equatable {
    /// The "+" ghost card, carrying its own (main) display's key.
    case ghost(monitorKey: String)
    /// The header "New workspace" button: a global create, like the
    /// ghost — new workspaces are born on the main display, where the
    /// parked windows of hidden workspaces live. An external display
    /// receives a workspace only by an explicit move or swap.
    case headerButton
    /// Cmd+N: contextual, on the selected card's display.
    case keyboard
}

/// Which display a Mapa create lands on, per entry point.
func mapaCreateTargetMonitorKey(entry: MapaCreateEntry,
                                selectedCardMonitorKey: String?,
                                mainMonitorKey: String?) -> String? {
    switch entry {
        case .ghost(let monitorKey): monitorKey
        case .headerButton: mainMonitorKey
        case .keyboard: selectedCardMonitorKey
    }
}

struct MapaCreatedWorkspace {
    let name: String
    let undoEntry: MapaUndoEntry
}

/// Creates the explicitly requested empty workspace on the entry
/// point's display. Always a genuinely new workspace (never the
/// retained empty slot), marked user-created so reconciliation keeps
/// it visible in the Mapa while empty. Cmd+Z removes it again, but
/// only while it is still empty.
@MainActor
func mapaCreateWorkspace(entry: MapaCreateEntry,
                         selectedCardMonitorKey: String?,
                         monitors: [Monitor]) -> MapaCreatedWorkspace {
    let mainMonitor = monitors.first(where: \.isMain) ?? monitors.first
    let key = mapaCreateTargetMonitorKey(entry: entry,
                                         selectedCardMonitorKey: selectedCardMonitorKey,
                                         mainMonitorKey: mainMonitor.map(mapaMonitorKey))
    let targetMonitor = key.flatMap { key in
        monitors.first { mapaMonitorKey($0) == key }
    } ?? mainMonitor ?? focus.workspace.workspaceMonitor
    let workspace = createExplicitBlankWorkspace(
        projectId: workspaceProjectDefaultId,
        monitor: targetMonitor)
    let name = workspace.name
    let undoEntry = MapaUndoEntry(description: "remove created workspace \(name)") {
        guard let workspace = Workspace.existing(byName: name),
              workspace.allLeafWindowsRecursive.isEmpty
        else { return false }
        try? deleteWorkspace(workspace)
        return Workspace.existing(byName: name) == nil
    }
    return MapaCreatedWorkspace(name: name, undoEntry: undoEntry)
}
