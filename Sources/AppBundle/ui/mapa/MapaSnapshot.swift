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
    // Minimized windows belong to the workspace they were minimized from;
    // group them once instead of rescanning the container per workspace.
    var minimizedByWorkspace: [ObjectIdentifier: [Window]] = [:]
    for node in macosMinimizedWindowsContainer.children {
        guard let window = node as? Window, window.isBound,
              let origin = window.minimizedOriginWorkspace else { continue }
        minimizedByWorkspace[ObjectIdentifier(origin), default: []].append(window)
    }
    var workspaces: [Workspace] = []
    var entriesByWorkspace: [[(window: Window, minimized: Bool)]] = []
    var seen = Set<String>()
    for workspace in orderedWorkspacesForPresentation() {
        guard seen.insert(workspace.name).inserted else { continue }
        workspaces.append(workspace)
        var entries: [(window: Window, minimized: Bool)] =
            workspace.allLeafWindowsRecursive.filter(\.isBound).map { ($0, false) }
        entries += (minimizedByWorkspace[ObjectIdentifier(workspace)] ?? []).map { ($0, true) }
        entriesByWorkspace.append(entries)
    }
    // Titles for windows the cache has never seen are AX round-trips.
    // Fetch them concurrently (each app answers on its own thread) instead
    // of serializing one wait per window in front of the Mapa opening;
    // cached titles return immediately either way.
    var titles: [UInt32: String] = [:]
    await withTaskGroup(of: (UInt32, String?).self) { group in
        for entries in entriesByWorkspace {
            for entry in entries {
                let window = entry.window
                group.addTask { @Sendable @MainActor in
                    (window.windowId, await getSessionWindowTitle(window))
                }
            }
        }
        for await (windowId, title) in group {
            if let title { titles[windowId] = title }
        }
    }
    // One icon lookup per app, not per window: several windows of one app
    // share the tile icon.
    var iconsByPid: [Int32: NSImage?] = [:]
    func icon(for window: Window) -> NSImage? {
        let pid = window.app.pid
        if let cached = iconsByPid[pid] { return cached }
        let icon = (window as? MacWindow)?.macApp.nativeApplication?.icon
        iconsByPid[pid] = icon
        return icon
    }
    return zip(workspaces, entriesByWorkspace).map { workspace, entries in
        let monitor = workspace.workspaceMonitor
        return MapaWorkspaceCard(
            id: workspace.name,
            displayName: workspaceDisplayName(workspace.name),
            monitorName: monitors.count > 1 ? monitor.name : "",
            monitorKey: mapaMonitorKey(monitor),
            isFocused: workspace === focusedWorkspace,
            isVisible: workspace.isVisible,
            tiles: entries.map { entry in
                makeMapaTile(entry.window, title: titles[entry.window.windowId],
                             icon: icon(for: entry.window),
                             focusedWindowId: focusedWindowId, minimized: entry.minimized)
            },
        )
    }
}

@MainActor
private func makeMapaTile(_ window: Window, title: String?, icon: NSImage?,
                          focusedWindowId: UInt32?, minimized: Bool) -> MapaWindowTile {
    let appName = window.app.name ?? window.app.rawAppBundleId ?? "Unknown"
    let tabCount: Int = if let container = window.parent as? TilingContainer, container.layout == .tabGroup {
        container.children.filter { $0 is Window }.count
    } else {
        1
    }
    return MapaWindowTile(
        id: window.windowId,
        title: title ?? appName,
        appName: appName,
        icon: icon,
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
        )
    }
}
