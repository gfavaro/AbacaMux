import AppKit
import Foundation

/// One window drawn as a schematic rectangle inside a workspace card.
/// Geometry is unit-space (0...1 of the workspace's display) from the
/// layout tree's last trustworthy frame — never captured pixels, so the
/// Mapa needs no Screen Recording permission.
struct MapaWindowTile: Identifiable {
    let id: UInt32
    let title: String
    let appName: String
    let icon: NSImage?
    /// Unit frame within the card's schematic area; nil tiles get a
    /// fallback grid cell from `mapaFallbackUnitFrames`.
    let unitFrame: CGRect?
    let isFocused: Bool
    let isFloating: Bool
    let isMinimized: Bool
    /// >1 when the window sits in a tab group of that many tabs.
    let tabCount: Int
}

struct MapaWorkspaceCard: Identifiable {
    /// Internal workspace name (identity; labels live in config).
    let id: String
    var displayName: String
    let monitorName: String
    let monitorKey: String
    let isFocused: Bool
    let isVisible: Bool
    var tiles: [MapaWindowTile]
}

/// Filter fused from the palette: typing matches workspace name/label,
/// app name or window title (fuzzy, same scorer the palette used).
/// A card survives if it matches itself or any of its windows does.
func mapaFilterCards(_ cards: [MapaWorkspaceCard], query: String) -> [MapaWorkspaceCard] {
    let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
    guard !needle.isEmpty else { return cards }
    return cards.filter { card in
        if switcherPaletteFuzzyScore(needle, in: "\(card.displayName) \(card.id)".lowercased()) != nil {
            return true
        }
        return card.tiles.contains { tile in
            switcherPaletteFuzzyScore(needle, in: "\(tile.appName) \(tile.title)".lowercased()) != nil
        }
    }
}

/// Best matching window inside a card for a query, so Enter after typing
/// lands on the window the user searched for, not just its workspace.
func mapaBestMatchingTile(in card: MapaWorkspaceCard, query: String) -> MapaWindowTile? {
    let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
    guard !needle.isEmpty else { return nil }
    return card.tiles
        .compactMap { tile in
            switcherPaletteFuzzyScore(needle, in: "\(tile.appName) \(tile.title)".lowercased()).map { (tile, $0) }
        }
        .max { $0.1 < $1.1 }?.0
}

/// Arrow-key navigation over the card grid. Clamps at edges (no wrap:
/// wrapping in a spatial grid loses the user's place).
func mapaGridSelection(current: Int, dx: Int, dy: Int, count: Int, columns: Int) -> Int {
    guard count > 0 else { return 0 }
    let cols = max(1, columns)
    var next = current
    if dx != 0 {
        let rowStart = (current / cols) * cols
        let rowEnd = min(rowStart + cols, count) - 1
        next = min(max(current + dx, rowStart), rowEnd)
    }
    if dy != 0 {
        let candidate = current + dy * cols
        if candidate >= 0, candidate < count { next = candidate }
    }
    return min(max(next, 0), count - 1)
}

/// Equal grid cells for windows with no trustworthy saved frame yet
/// (cold start, never laid out on a visible workspace).
func mapaFallbackUnitFrames(count: Int) -> [CGRect] {
    guard count > 0 else { return [] }
    let columns = Int(ceil(Double(count).squareRoot()))
    let rows = Int(ceil(Double(count) / Double(columns)))
    return (0 ..< count).map { index in
        CGRect(x: CGFloat(index % columns) / CGFloat(columns),
               y: CGFloat(index / columns) / CGFloat(rows),
               width: 1 / CGFloat(columns), height: 1 / CGFloat(rows))
    }
}

/// Cards grouped by monitor, preserving presentation order inside each
/// group and first-appearance order of the monitors themselves.
func mapaCardsByMonitor(_ cards: [MapaWorkspaceCard]) -> [(monitorKey: String, monitorName: String, cards: [MapaWorkspaceCard])] {
    var order: [String] = []
    var groups: [String: (name: String, cards: [MapaWorkspaceCard])] = [:]
    for card in cards {
        if groups[card.monitorKey] == nil {
            order.append(card.monitorKey)
            groups[card.monitorKey] = (card.monitorName, [])
        }
        groups[card.monitorKey]?.cards.append(card)
    }
    return order.compactMap { key in
        groups[key].map { (monitorKey: key, monitorName: $0.name, cards: $0.cards) }
    }
}

@MainActor
@Observable
final class MapaModel {
    var query = "" {
        didSet { if query != oldValue { selection = 0; selectedTileId = nil } }
    }
    var cards: [MapaWorkspaceCard] = []
    var selection = 0
    var columns = 3
    /// Explicitly Tab-selected window inside the selected card.
    var selectedTileId: UInt32?
    var renamingCardId: String?
    var renameText = ""
    /// 0 at presentation, animated to 1 with the WindowMotion glide.
    var openingProgress: Double = 1
    /// Card armed for close confirmation (it has windows).
    var confirmCloseCardId: String?
    var statusMessage: String?
    /// Description of the last reorganize action Cmd+Z would undo.
    var undoDescription: String?
    /// Extra top padding so content clears the menu bar / notch: the
    /// panel background is fullscreen, the content is not. Set from the
    /// focused monitor's visible frame at presentation.
    var topContentInset: CGFloat = 0

    var filteredCards: [MapaWorkspaceCard] { mapaFilterCards(cards, query: query) }

    var selectedCard: MapaWorkspaceCard? {
        let filtered = filteredCards
        return filtered.indices.contains(selection) ? filtered[selection] : nil
    }

    /// Window Enter should focus: explicit Tab selection wins, then the
    /// best query match in the selected card, else none (Enter switches
    /// to the workspace itself).
    var enterTile: MapaWindowTile? {
        guard let card = selectedCard else { return nil }
        if let selectedTileId, let tile = card.tiles.first(where: { $0.id == selectedTileId }) {
            return tile
        }
        return mapaBestMatchingTile(in: card, query: query)
    }

    func move(dx: Int, dy: Int) {
        selection = mapaGridSelection(current: selection, dx: dx, dy: dy,
                                      count: filteredCards.count, columns: columns)
        selectedTileId = nil
    }

    func cycleTile(backwards: Bool) {
        guard let card = selectedCard, !card.tiles.isEmpty else { return }
        guard let selectedTileId,
              let index = card.tiles.firstIndex(where: { $0.id == selectedTileId })
        else {
            self.selectedTileId = backwards ? card.tiles.last?.id : card.tiles.first?.id
            return
        }
        let next = backwards
            ? (index - 1 + card.tiles.count) % card.tiles.count
            : (index + 1) % card.tiles.count
        self.selectedTileId = card.tiles[next].id
    }

    func select(cardId: String) {
        if let index = filteredCards.firstIndex(where: { $0.id == cardId }) {
            selection = index
            selectedTileId = nil
        }
    }
}

/// Glide opening baseline: the configured window-animation duration,
/// clamped to a readable overview glide. Zero means instant (animations
/// off or Reduce Motion), matching WindowMotion's own gates.
func mapaGlideBaseline(durationMs: Int, animationsEnabled: Bool, reduceMotion: Bool) -> Double {
    guard animationsEnabled, !reduceMotion, durationMs > 0 else { return 0 }
    return min(0.26, max(0.16, Double(durationMs) / 1000))
}

/// Opening progress on WindowMotion's critically damped spring, so the
/// Mapa lands with the same motion as the windows it reorganizes.
func mapaGlideProgress(elapsed: Double, baseline: Double) -> Double {
    guard baseline > 0 else { return 1 }
    return windowMotionSpringProgress(elapsed: elapsed, rate: windowMotionSpringRate(baselineDuration: baseline))
}

/// Notch/menu-bar clearance for Mapa content: how far the monitor's
/// visible frame starts below its full frame. On a notched MacBook the
/// visible frame already excludes the notch-height menu bar; on an
/// external display it excludes only the menu bar (zero when it
/// auto-hides). Never negative.
func mapaTopContentInset(monitorTop: CGFloat, visibleTop: CGFloat) -> CGFloat {
    max(0, visibleTop - monitorTop)
}
