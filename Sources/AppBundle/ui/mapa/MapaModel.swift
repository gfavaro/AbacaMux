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

/// One connected display the Mapa can show workspaces on. `key` matches
/// `MapaWorkspaceCard.monitorKey` (the display's top-left corner), so a
/// card and its display group join without a second identity scheme.
struct MapaMonitorInfo: Identifiable, Equatable {
    let key: String
    let name: String
    let frame: CGRect
    let isMain: Bool
    var id: String { key }
}

/// How much text a schematic window rectangle can carry. Pure geometry:
/// the tile view renders exactly this, clipped to the rectangle, so a
/// long title can never spill over neighbours or shift the layout.
struct MapaTileTextLayout: Equatable {
    let iconSize: CGFloat
    /// 0 hides the title (icon only); the full title stays in the
    /// tooltip, the selection bar and the VoiceOver label.
    let titleLines: Int
    let showsBadges: Bool
    /// Character budget across all title lines at the footnote size.
    let maxTitleCharacters: Int
}

/// Title budget scaled to the rectangle: wide/tall tiles get two lines,
/// short ones one, and tiles under 56x48pt are icon-only — a truncated
/// fragment that small reads as noise, and the icon already identifies
/// the app. Badges (floating/minimized/tabs) need real room too.
func mapaTileTextLayout(frameSize: CGSize, hasBadges: Bool) -> MapaTileTextLayout {
    let width = max(0, frameSize.width)
    let height = max(0, frameSize.height)
    // Footnote (11pt) averages ~5.5pt per character; padding is 4pt/side.
    let charactersPerLine = max(4, Int((width - 8) / 5.5))
    if width < 56 || height < 48 {
        return MapaTileTextLayout(iconSize: min(28, max(12, min(width, height) * 0.55)),
                                  titleLines: 0, showsBadges: false, maxTitleCharacters: 0)
    }
    if width >= 64, height >= 78 {
        return MapaTileTextLayout(iconSize: 24, titleLines: 2,
                                  showsBadges: hasBadges && width >= 88 && height >= 98,
                                  maxTitleCharacters: charactersPerLine * 2)
    }
    return MapaTileTextLayout(iconSize: 18, titleLines: 1, showsBadges: false,
                              maxTitleCharacters: charactersPerLine)
}

/// The title as drawn inside the rectangle, or nil when the tile is
/// icon-only. Middle truncation: window titles share long prefixes
/// (paths, stories, documents), so keeping the tail distinguishes them
/// where a tail ellipsis would leave identical fragments. Whitespace
/// runs collapse so embedded newlines cannot break the line budget.
/// Search/filter and VoiceOver always use the full, untouched title.
func mapaTruncatedTileTitle(_ title: String, layout: MapaTileTextLayout) -> String? {
    guard layout.titleLines > 0, layout.maxTitleCharacters > 0 else { return nil }
    let collapsed = title.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    let characters = Array(collapsed)
    guard characters.count > layout.maxTitleCharacters else { return collapsed }
    let budget = layout.maxTitleCharacters - 1 // room for the ellipsis
    let head = (budget * 3 + 4) / 5 // ~60% head, ~40% tail
    let tail = budget - head
    return String(characters.prefix(head)) + "\u{2026}" + String(characters.suffix(tail))
}

/// Subsequence fuzzy score: consecutive and word-start matches weigh more.
/// Nil when the needle is not a subsequence of the haystack.
func mapaFuzzyScore(_ needle: String, in haystack: String) -> Int? {
    var score = 0
    var previousMatched = false
    var previousChar: Character? = nil
    var index = haystack.startIndex
    for char in needle {
        var found = false
        while index < haystack.endIndex {
            let candidate = haystack[index]
            let isWordStart = previousChar == nil || previousChar == " " || previousChar == "-" || previousChar == "." || previousChar == "/"
            previousChar = candidate
            index = haystack.index(after: index)
            if candidate == char {
                score += previousMatched ? 2 : (isWordStart ? 3 : 1)
                previousMatched = true
                found = true
                break
            }
            previousMatched = false
        }
        if !found { return nil }
    }
    return score
}

/// Filter fused from the palette: typing matches workspace name/label,
/// app name or window title (fuzzy).
/// A card survives if it matches itself or any of its windows does.
func mapaFilterCards(_ cards: [MapaWorkspaceCard], query: String) -> [MapaWorkspaceCard] {
    let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
    guard !needle.isEmpty else { return cards }
    return cards.filter { card in
        if mapaFuzzyScore(needle, in: "\(card.displayName) \(card.id)".lowercased()) != nil {
            return true
        }
        return card.tiles.contains { tile in
            mapaFuzzyScore(needle, in: "\(tile.appName) \(tile.title)".lowercased()) != nil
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
            mapaFuzzyScore(needle, in: "\(tile.appName) \(tile.title)".lowercased()).map { (tile, $0) }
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
    /// Connected displays, for the explicit show-on-display choice.
    var monitors: [MapaMonitorInfo] = []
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

/// Whether an explicit show-on-display request does anything. Ordinary
/// selection never moves a workspace; this is only for the deliberate
/// Mapa choice (display menu, drag onto a display group, Cmd+Option+
/// arrows), and it is a graceful no-op on a single display or when the
/// workspace already shows there.
enum MapaMonitorAssignmentDecision: Equatable {
    case assign, alreadyThere, singleDisplay
}

func mapaMonitorAssignmentDecision(currentKey: String, targetKey: String,
                                   monitorCount: Int) -> MapaMonitorAssignmentDecision {
    if monitorCount < 2 { return .singleDisplay }
    return currentKey == targetKey ? .alreadyThere : .assign
}

/// The display in a direction from the current one (Cmd+Option+arrows):
/// nearest centre among displays whose centre lies that way, penalising
/// sideways offset so a stacked pair does not steal a left/right move.
/// Nil at the edge — no wrap, matching card navigation.
func mapaMonitorInDirection(from currentKey: String, dx: Int, dy: Int,
                            monitors: [MapaMonitorInfo]) -> MapaMonitorInfo? {
    guard let current = monitors.first(where: { $0.key == currentKey }) else { return nil }
    let origin = CGPoint(x: current.frame.midX, y: current.frame.midY)
    return monitors
        .filter { $0.key != currentKey }
        .compactMap { monitor -> (MapaMonitorInfo, CGFloat)? in
            let deltaX = monitor.frame.midX - origin.x
            let deltaY = monitor.frame.midY - origin.y
            let primary = dx != 0 ? deltaX * CGFloat(dx) : deltaY * CGFloat(dy)
            let sideways = dx != 0 ? abs(deltaY) : abs(deltaX)
            // 45-degree cone: a taller side-by-side display is not
            // "below" just because its centre sits lower.
            guard primary > sideways else { return nil }
            return (monitor, primary + 2 * sideways)
        }
        .min { $0.1 < $1.1 }?.0
}

/// Notch/menu-bar clearance for Mapa content: how far the monitor's
/// visible frame starts below its full frame. On a notched MacBook the
/// visible frame already excludes the notch-height menu bar; on an
/// external display it excludes only the menu bar. When the menu bar
/// auto-hides the visible frame starts at the very top, so reserve the
/// menu-bar height anyway: the reveal strip must not land on the search
/// field. All values are points, so scaled resolutions need no special
/// case. Never negative.
func mapaTopContentInset(monitorTop: CGFloat, visibleTop: CGFloat,
                         menuBarHeight: CGFloat = 0) -> CGFloat {
    max(0, visibleTop - monitorTop, menuBarHeight)
}
