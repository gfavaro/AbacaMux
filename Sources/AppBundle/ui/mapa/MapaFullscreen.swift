import Foundation

/// Native-fullscreen identification in the Mapa: which tile is
/// fullscreen and where it sits on which monitor. The window lives
/// in its own macOS Space, not over the workspace behind it, so the
/// card draws it as its own card in the monitor group, not tiles — never a
/// full-card frame behind them, which read as covering them — and
/// every label says the app, the window and the monitor instead of
/// a bare "fullscreen" badge.

/// Short display name a tile's labels use: the tile's own display,
/// falling back to its card's when the tile never named one.
func mapaTileMonitorShortName(_ tile: MapaWindowTile, monitorName: String = "") -> String {
    mapaShortMonitorName(tile.monitorName.isEmpty ? monitorName : tile.monitorName)
}

/// Chip text naming where the fullscreen window is, not just that
/// it exists: "fullscreen · S34CG50", "fullscreen · Built-in".
func mapaFullscreenChipText(_ tile: MapaWindowTile, monitorName: String = "") -> String {
    let monitor = mapaTileMonitorShortName(tile, monitorName: monitorName)
    return monitor.isEmpty ? "fullscreen" : "fullscreen \u{00b7} \(monitor)"
}

/// Position on the monitor in words. Native fullscreen has exactly
/// one position — the whole display — so say that and name the
/// display instead of leaving the tile floating in a stale frame.
func mapaTilePositionDescription(_ tile: MapaWindowTile, monitorName: String = "") -> String? {
    guard tile.isNativeFullscreen else { return nil }
    let monitor = mapaTileMonitorShortName(tile, monitorName: monitorName)
    return monitor.isEmpty ? "full screen" : "full screen on \(monitor)"
}

/// One line naming the fullscreen tile and its place, for the
/// selection bar and tooltips: app, title, chip, position.
func mapaFullscreenSummary(_ tile: MapaWindowTile, monitorName: String = "") -> String {
    var summary = "\(tile.appName) \u{2014} \(tile.title) \u{00b7} "
        + mapaFullscreenChipText(tile, monitorName: monitorName)
    if let position = mapaTilePositionDescription(tile, monitorName: monitorName) {
        summary += " (\(position))"
    }
    return summary
}

/// Short display name for group headers and card badges: the full
/// macOS name stays in tooltips, menus and VoiceOver, but a header
/// next to its cards reads "Built-in" / "iPad" / "S34CG50", never a
/// truncated "Built-in Retina Display" or "OpenDisplay — iPad".
func mapaShortMonitorName(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespaces)
    if trimmed.hasPrefix("Built-in") { return "Built-in" }
    if let separator = trimmed.range(of: " \u{2014} ") {
        return String(trimmed[separator.upperBound...])
    }
    return trimmed
}

/// Label shown beside the big slot number in a card header, or nil
/// when the workspace has no label beyond its slot: an automatic
/// "Workspace 4" never draws next to the 4 (that pair truncated to
/// "Workspa…" in the old header), a real label or explicit name does.
func mapaCardHeaderLabel(slot: Int, displayName: String) -> String? {
    let trimmed = displayName.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, trimmed != "Workspace \(slot)", trimmed != "\(slot)" else {
        return nil
    }
    return trimmed
}

/// A native-fullscreen window as its own card in its monitor's
/// group: it lives in its own Space, so it gets a card beside the
/// workspaces instead of a strip inside one — but no invented
/// slot or workspace. The card names its origin workspace's slot,
/// Enter/double-click goes to its Space, and it never drags.
struct MapaFullscreenCardEntry: Identifiable {
    var tile: MapaWindowTile
    var originCard: MapaWorkspaceCard
    var id: String { "fullscreen-\(tile.id)" }
}

/// Fullscreen cards for a display group, in workspace order.
func mapaFullscreenCardEntries(
    _ cards: [MapaWorkspaceCard]
) -> [MapaFullscreenCardEntry] {
    cards.flatMap { card in
        card.tiles.filter(\.isNativeFullscreen).map {
            MapaFullscreenCardEntry(tile: $0, originCard: card)
        }
    }
}

/// One item in a display group: a workspace card, or the exceptional
/// fullscreen card that belongs to it. Fullscreen sits immediately
/// after its origin workspace, never appended after every workspace
/// where it reads as the next slot.
enum MapaDisplayGroupItem: Identifiable {
    case workspace(MapaWorkspaceCard)
    case fullscreen(MapaFullscreenCardEntry)

    var id: String {
        switch self {
            case .workspace(let card): card.id
            case .fullscreen(let entry): entry.id
        }
    }
}

func mapaDisplayGroupItems(_ cards: [MapaWorkspaceCard]) -> [MapaDisplayGroupItem] {
    cards.flatMap { card in
        [.workspace(card)] + mapaFullscreenCardEntries([card]).map(MapaDisplayGroupItem.fullscreen)
    }
}
