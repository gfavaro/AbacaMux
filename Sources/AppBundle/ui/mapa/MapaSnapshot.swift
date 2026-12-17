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
    // Cards are the slot array (ADR-021): user-facing workspaces in
    // presentation order, so card position and slot number agree.
    for workspace in userFacingWorkspaces(orderedWorkspacesForPresentation(), focusedWorkspace: focusedWorkspace) {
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
    return zip(workspaces, entriesByWorkspace).enumerated().map { index, pair in
        let (workspace, entries) = pair
        let monitor = workspace.workspaceMonitor
        return MapaWorkspaceCard(
            id: workspace.name,
            displayName: workspaceDisplayName(workspace.name),
            slot: index + 1,
            monitorName: monitor.name,
            monitorKey: mapaMonitorKey(monitor),
            isFocused: workspace === focusedWorkspace,
            isVisible: workspace.isVisible,
            tiles: mapaTiles(for: entries, workspace: workspace, monitor: monitor,
                             titles: titles, icon: icon,
                             focusedWindowId: focusedWindowId),
        )
    }
}

/// One tile per window, except a tab group is one tile for the whole
/// group: its windows share a single frame, so a tile each drew every
/// title in the same rectangle. Members stay reachable (Tab, search,
/// Enter) through `memberIds`; the representative is the focused tab
/// when there is one, else the first.
@MainActor
private func mapaTiles(for entries: [(window: Window, minimized: Bool)],
                       workspace: Workspace, monitor: Monitor,
                       titles: [UInt32: String],
                       icon: (Window) -> NSImage?,
                       focusedWindowId: UInt32?) -> [MapaWindowTile] {
    var tiles: [MapaWindowTile] = []
    var seenGroups = Set<ObjectIdentifier>()
    for entry in entries {
        let window = entry.window
        if !entry.minimized,
           let container = window.parent as? TilingContainer, container.layout == .tabGroup {
            guard seenGroups.insert(ObjectIdentifier(container)).inserted else { continue }
            let members = entries.filter {
                !$0.minimized && ($0.window.parent as? TilingContainer) === container
            }.map(\.window)
            let representative = members.first { $0.windowId == focusedWindowId } ?? members.first ?? window
            tiles.append(makeMapaTile(
                representative, title: titles[representative.windowId],
                icon: icon(representative), focusedWindowId: focusedWindowId,
                minimized: false,
                nativeFullscreen: representative.lastKnownNativeFullscreen == true,
                monitorName: monitor.name,
                unitFrame: mapaUnitFrame(for: representative, container: container,
                                         workspace: workspace, monitor: monitor),
                tabCount: members.count,
                memberIds: members.map(\.windowId),
                memberTitles: members.map { titles[$0.windowId] ?? $0.app.name ?? "Unknown" },
                memberAppNames: members.map { $0.app.name ?? $0.app.rawAppBundleId ?? "Unknown" },
                memberIcons: members.map { icon($0) },
                activeMemberId: container.tabActiveWindow?.windowId))
        } else {
            tiles.append(makeMapaTile(
                window, title: titles[window.windowId], icon: icon(window),
                focusedWindowId: focusedWindowId, minimized: entry.minimized,
                nativeFullscreen: window.lastKnownNativeFullscreen == true,
                monitorName: monitor.name,
                unitFrame: entry.minimized
                    ? window.workspacePreviewFrame
                    : mapaUnitFrame(for: window, container: nil,
                                    workspace: workspace, monitor: monitor),
                tabCount: 1, memberIds: [], memberTitles: []))
        }
    }
    return tiles
}

/// Schematic geometry from the freshest trustworthy source. A visible
/// workspace's layout tree knows where its tiles are right now
/// (`lastAppliedLayoutVirtualRect`, rewritten by the light session's
/// layout pass before the Mapa reloads after a drop); the saved
/// preview frame is only updated when a window parks, so it is the
/// fallback for hidden workspaces, never the first choice. Floating
/// windows use their last observed native frame while visible.
@MainActor
private func mapaUnitFrame(for window: Window, container: TilingContainer?,
                           workspace: Workspace, monitor: Monitor) -> CGRect? {
    if workspace.isVisible {
        if let virtual = container?.lastAppliedLayoutVirtualRect
            ?? window.lastAppliedLayoutVirtualRect {
            return normalizedWorkspacePreviewFrame(
                CGRect(origin: virtual.topLeftCorner, size: virtual.size),
                origin: monitor.rect.topLeftCorner, desktopSize: monitor.rect.size)
                ?? window.workspacePreviewFrame
        }
        if window.isFloating, let actual = window.lastKnownActualRect {
            return normalizedWorkspacePreviewFrame(
                CGRect(origin: actual.topLeftCorner, size: actual.size),
                origin: monitor.rect.topLeftCorner, desktopSize: monitor.rect.size)
                ?? window.workspacePreviewFrame
        }
    }
    return window.workspacePreviewFrame
}

@MainActor
private func makeMapaTile(_ window: Window, title: String?, icon: NSImage?,
                          focusedWindowId: UInt32?, minimized: Bool,
                          nativeFullscreen: Bool = false, monitorName: String = "",
                          unitFrame: CGRect?, tabCount: Int,
                          memberIds: [UInt32], memberTitles: [String],
                          memberAppNames: [String] = [], memberIcons: [NSImage?] = [],
                          activeMemberId: UInt32? = nil) -> MapaWindowTile {
    let appName = window.app.name ?? window.app.rawAppBundleId ?? "Unknown"
    return MapaWindowTile(
        id: window.windowId,
        title: title ?? appName,
        appName: appName,
        icon: icon,
        unitFrame: unitFrame,
        isFocused: window.windowId == focusedWindowId,
        isFloating: window.isFloating,
        isMinimized: minimized,
        isNativeFullscreen: nativeFullscreen,
        monitorName: monitorName,
        tabCount: tabCount,
        memberIds: memberIds,
        memberTitles: memberTitles,
        memberAppNames: memberAppNames,
        memberIcons: memberIcons,
        activeMemberId: activeMemberId,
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
