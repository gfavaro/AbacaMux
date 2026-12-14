import AppKit
import Common

/// Builds Mapa cards from the live tree: every workspace in presentation
/// order, grouped by its monitor, windows as schematic tiles. Titles and
/// icons come from the same caches the palette used; geometry is the
/// window's saved unit frame. No pixel capture anywhere.
@MainActor
func buildMapaCards() async -> [MapaWorkspaceCard] {
    let focusedWindowId = focus.windowOrNil?.windowId
    let focusedWorkspace = focus.workspace
    let monitors = sortedMonitors
    var cards: [MapaWorkspaceCard] = []
    var seen = Set<String>()
    for workspace in orderedWorkspacesForPresentation() {
        guard seen.insert(workspace.name).inserted else { continue }
        let monitor = workspace.workspaceMonitor
        var tiles: [MapaWindowTile] = []
        for window in workspace.allLeafWindowsRecursive where window.isBound {
            tiles.append(await makeMapaTile(window, focusedWindowId: focusedWindowId, minimized: false))
        }
        // Minimized windows belong to the workspace they were minimized from.
        for node in macosMinimizedWindowsContainer.children {
            guard let window = node as? Window, window.isBound,
                  window.minimizedOriginWorkspace === workspace
            else { continue }
            tiles.append(await makeMapaTile(window, focusedWindowId: focusedWindowId, minimized: true))
        }
        cards.append(MapaWorkspaceCard(
            id: workspace.name,
            displayName: workspaceDisplayName(workspace.name),
            monitorName: monitors.count > 1 ? monitor.name : "",
            monitorKey: mapaMonitorKey(monitor),
            isFocused: workspace === focusedWorkspace,
            isVisible: workspace.isVisible,
            tiles: tiles,
        ))
    }
    return cards
}

@MainActor
private func makeMapaTile(_ window: Window, focusedWindowId: UInt32?, minimized: Bool) async -> MapaWindowTile {
    let appName = window.app.name ?? window.app.rawAppBundleId ?? "Unknown"
    let title = await getSessionWindowTitle(window) ?? appName
    let tabCount: Int = if let container = window.parent as? TilingContainer, container.layout == .tabGroup {
        container.children.filter { $0 is Window }.count
    } else {
        1
    }
    return MapaWindowTile(
        id: window.windowId,
        title: title,
        appName: appName,
        icon: (window as? MacWindow)?.macApp.nativeApplication?.icon,
        unitFrame: window.workspacePreviewFrame,
        isFocused: window.windowId == focusedWindowId,
        isFloating: window.isFloating,
        isMinimized: minimized,
        tabCount: tabCount,
    )
}

/// Card/display join key: the display's top-left corner, the same
/// identity viewports use, stable across a Mapa session.
@MainActor
func mapaMonitorKey(_ monitor: Monitor) -> String {
    "\(monitor.rect.topLeftCorner.x),\(monitor.rect.topLeftCorner.y)"
}

/// Connected displays for the explicit show-on-display choice, in the
/// same sorted order the cards group by.
@MainActor
func buildMapaMonitors() -> [MapaMonitorInfo] {
    sortedMonitors.map { monitor in
        MapaMonitorInfo(
            key: mapaMonitorKey(monitor),
            name: monitor.name,
            frame: CGRect(x: monitor.rect.topLeftX, y: monitor.rect.topLeftY,
                          width: monitor.rect.width, height: monitor.rect.height),
            isMain: monitor.isMain,
        )
    }
}
