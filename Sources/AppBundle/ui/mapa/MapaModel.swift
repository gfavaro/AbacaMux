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
    /// Native macOS fullscreen: the window lives in its own Space, so
    /// the tile is badged and never dragged between workspaces.
    var isNativeFullscreen: Bool = false
    /// Display the window lives on, full macOS name; the short form
    /// ("S34CG50", "Built-in") is what chips and labels draw. Empty
    /// in tests/previews that never named a display.
    var monitorName: String = ""
    /// >1 when the window sits in a tab group of that many tabs.
    let tabCount: Int
    /// Every window this tile stands for: a tab group is ONE tile (its
    /// windows share one frame, so one tile per window drew their titles
    /// on top of each other), and Tab cycling / search / Enter still
    /// reach each member by id. Empty means just `id`.
    var memberIds: [UInt32] = []
    /// Member titles parallel to `memberIds`, for filter, the selection
    /// bar and the tile's mini tab strip.
    var memberTitles: [String] = []
    /// Member app names and icons parallel to `memberIds`: tabs of one
    /// group can be different apps, and the strip shows each tab's own.
    var memberAppNames: [String] = []
    var memberIcons: [NSImage?] = []
    /// The tab the group is showing, for the strip's highlight; nil
    /// falls back to the representative (`id`).
    var activeMemberId: UInt32? = nil

    var allMemberIds: [UInt32] { memberIds.isEmpty ? [id] : memberIds }

    /// Every tab this tile stands for, in bar order, each with its own
    /// identity — a lone window is its own single member.
    var tabMembers: [MapaTabMember] {
        guard memberIds.count > 1 else {
            return [MapaTabMember(id: id, title: title, appName: appName, icon: icon, isActive: true)]
        }
        let activeId = activeMemberId ?? id
        return memberIds.enumerated().map { index, memberId in
            MapaTabMember(
                id: memberId,
                title: memberTitles.indices.contains(index) ? memberTitles[index] : title,
                appName: memberAppNames.indices.contains(index) ? memberAppNames[index] : appName,
                icon: memberIcons.indices.contains(index) ? memberIcons[index] : icon,
                isActive: memberId == activeId)
        }
    }

    /// This tile as a specific member (Enter / selection bar target).
    func asMember(_ memberId: UInt32) -> MapaWindowTile {
        guard memberId != id, let index = memberIds.firstIndex(of: memberId) else { return self }
        return MapaWindowTile(id: memberId,
                              title: memberTitles.indices.contains(index) ? memberTitles[index] : title,
                              appName: memberAppNames.indices.contains(index) ? memberAppNames[index] : appName,
                              icon: memberIcons.indices.contains(index) ? memberIcons[index] : icon,
                              unitFrame: unitFrame,
                              isFocused: isFocused, isFloating: isFloating,
                              isMinimized: isMinimized, isNativeFullscreen: isNativeFullscreen,
                              monitorName: monitorName,
                              tabCount: tabCount,
                              memberIds: memberIds, memberTitles: memberTitles,
                              memberAppNames: memberAppNames, memberIcons: memberIcons,
                              activeMemberId: activeMemberId)
    }

    var searchText: String {
        // State words are searchable too: typing "fullscreen" finds
        // the native-fullscreen window even when its title does not
        // say so.
        var parts = [appName, title] + memberTitles + memberAppNames
        if isNativeFullscreen {
            parts += ["fullscreen", "native fullscreen", "full screen", monitorName,
                      mapaShortMonitorName(monitorName)]
        }
        if isMinimized { parts.append("minimized") }
        return parts.joined(separator: " ").lowercased()
    }
}

/// One tab of a Mapa tile's mini tab strip: identity only — icon, title,
/// app — never captured pixels.
struct MapaTabMember: Identifiable {
    let id: UInt32
    let title: String
    let appName: String
    let icon: NSImage?
    let isActive: Bool
}

/// How a tabbed tile's mini strip degrades with the rectangle it gets:
/// titled segments, icon-only segments (with a "+N" overflow segment
/// when even icons run out), or no strip at all, where the count badge
/// and the representative title carry the tile as before.
enum MapaTabStripMode: Equatable {
    case hidden
    case icons
    case titled
}

struct MapaTabStripLayout: Equatable {
    let mode: MapaTabStripMode
    /// Segments drawn for real tabs; the rest collapse into "+N".
    let visibleCount: Int
    let overflowCount: Int
    /// Width of one segment, spacing included in the caller's HStack.
    let segmentWidth: CGFloat
}

/// Pure strip geometry, mirroring `mapaTileTextLayout`: a segment needs
/// ~64pt to carry an icon plus a readable title fragment and ~24pt for
/// its icon alone. Tiles too small for a strip keep the badge.
func mapaTabStripLayout(frameSize: CGSize, tabCount: Int) -> MapaTabStripLayout {
    let hidden = MapaTabStripLayout(mode: .hidden, visibleCount: 0, overflowCount: 0, segmentWidth: 0)
    guard tabCount > 1, frameSize.width >= 72, frameSize.height >= 54 else { return hidden }
    let spacing: CGFloat = 3
    let available = frameSize.width - 12 // tile padding both sides
    let segment = (available - spacing * CGFloat(tabCount - 1)) / CGFloat(tabCount)
    if segment >= 64 {
        return MapaTabStripLayout(mode: .titled, visibleCount: tabCount, overflowCount: 0, segmentWidth: segment)
    }
    if segment >= 24 {
        return MapaTabStripLayout(mode: .icons, visibleCount: tabCount, overflowCount: 0, segmentWidth: segment)
    }
    // Even icons run out: as many 24pt segments as fit, the last of them
    // the "+N" overflow, so at least one real tab always shows.
    let slots = max(2, Int((available + spacing) / (24 + spacing)))
    let visible = min(tabCount, slots - 1)
    let drawn = visible + 1
    return MapaTabStripLayout(
        mode: .icons, visibleCount: visible, overflowCount: tabCount - visible,
        segmentWidth: (available - spacing * CGFloat(drawn - 1)) / CGFloat(drawn))
}

/// Which members the strip draws when not all fit: the first ones, but
/// the active tab always among them — it is the window the tile shows.
func mapaTabStripVisibleMembers(_ members: [MapaTabMember], layout: MapaTabStripLayout) -> [MapaTabMember] {
    guard layout.visibleCount < members.count else { return members }
    var visible = Array(members.prefix(layout.visibleCount))
    if let active = members.first(where: \.isActive), !visible.contains(where: { $0.id == active.id }) {
        visible[visible.count - 1] = active
    }
    return visible
}

/// VoiceOver reads every tab, not just the representative: the count
/// badge is a visual summary, never the tile's whole identity.
func mapaTileAccessibilityLabel(_ tile: MapaWindowTile) -> String {
    var label = "\(tile.appName): \(tile.title)"
    if tile.tabCount > 1 {
        let tabs = tile.tabMembers.map { member in
            "\(member.appName): \(member.title)" + (member.isActive ? " (selected)" : "")
        }
        label += ", \(tile.tabCount) tabs: " + tabs.joined(separator: ", ")
    }
    if tile.isFocused { label += ", focused" }
    if tile.isMinimized { label += ", minimized" }
    if tile.isNativeFullscreen {
        label += ", native fullscreen"
        if let position = mapaTilePositionDescription(tile) { label += ", \(position)" }
    }
    return label
}

/// Tile frames as actually drawn in a card, guaranteed non-overlapping
/// for tiled windows. Saved preview frames go stale exactly when the
/// Mapa reorganizes: a window moved into a hidden workspace keeps the
/// geometry it had where it came from, and the windows already there
/// keep theirs, so trusting both drew titles on top of each other.
/// When the tiled frames are missing or overlap, the card falls back
/// to an equal grid in tree order — membership and order stay truthful
/// even when exact geometry is not known yet. Floating windows keep
/// their real frame (overlap is their nature), nudged only when they
/// would exactly cover another tile.
func mapaResolvedUnitFrames(_ tiles: [MapaWindowTile]) -> [CGRect] {
    func valid(_ frame: CGRect?) -> CGRect? {
        guard let frame, frame.width > 0.01, frame.height > 0.01,
              [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite)
        else { return nil }
        if CGRect(x: 0, y: 0, width: 1, height: 1).contains(frame) { return frame }
        let clamped = frame.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return clamped.width > 0.01 && clamped.height > 0.01 ? clamped : nil
    }
    var resolved = [CGRect?](repeating: nil, count: tiles.count)
    // Native fullscreen occupies its own Space: whatever stale
    // preview frame it kept from before it went fullscreen, the
    // Mapa draws it as its own card in the monitor group, and
    // it takes no part in the other tiles
    // overlap/grid resolution.
    for index in tiles.indices where tiles[index].isNativeFullscreen {
        resolved[index] = CGRect(x: 0, y: 0, width: 1, height: 1)
    }
    let tiled = tiles.indices.filter { !tiles[$0].isFloating && !tiles[$0].isNativeFullscreen }
    let tiledFrames = tiled.map { valid(tiles[$0].unitFrame) }
    let tiledOverlap = tiledFrames.indices.contains { i in
            tiledFrames.indices.contains { j in
                guard j > i, let a = tiledFrames[i], let b = tiledFrames[j] else { return false }
                let overlap = a.intersection(b)
                return !overlap.isNull && overlap.width * overlap.height > 0.001
            }
        }
    if !tiled.isEmpty, tiledFrames.allSatisfy({ $0 != nil }), !tiledOverlap {
        for (index, frame) in zip(tiled, tiledFrames) { resolved[index] = frame }
    } else {
        for (index, frame) in zip(tiled, mapaFallbackUnitFrames(count: tiled.count)) {
            resolved[index] = frame
        }
    }
    let floating = tiles.indices.filter { tiles[$0].isFloating && !tiles[$0].isNativeFullscreen }
    for (offset, index) in floating.enumerated() {
        var frame = valid(tiles[index].unitFrame)
            ?? CGRect(x: 0.62, y: 0.62, width: 0.34, height: 0.34)
        // Exact cover (stale preview identical to another tile) reads as
        // one window with two titles; cascade it visibly instead.
        var nudges = 0
        while resolved.compactMap({ $0 }).contains(where: { abs($0.minX - frame.minX) < 0.005 && abs($0.minY - frame.minY) < 0.005 && abs($0.width - frame.width) < 0.005 && abs($0.height - frame.height) < 0.005 }),
              nudges < 6 {
            frame.origin.x = min(0.95 - frame.width, frame.minX + 0.03)
            frame.origin.y = min(0.95 - frame.height, frame.minY + 0.03)
            nudges += 1
        }
        _ = offset
        resolved[index] = frame
    }
    return resolved.map { $0 ?? CGRect(x: 0, y: 0, width: 1, height: 1) }
}

struct MapaWorkspaceCard: Identifiable {
    /// Internal workspace name (identity; labels live in config).
    let id: String
    var displayName: String
    /// Global slot address (ADR-021): 1-based place in the ordered
    /// user-facing array. 0 when a test/preview card has no slot yet;
    /// the model then derives it from the card's place in `cards`.
    var slot: Int = 0
    let monitorName: String
    let monitorKey: String
    let isFocused: Bool
    let isVisible: Bool
    var tiles: [MapaWindowTile]
}

extension MapaWorkspaceCard {
    /// First native-fullscreen window in the card, if any. It lives
    /// in its own macOS Space, so it is the card's visible content
    /// whenever its Space is up.
    var nativeFullscreenTile: MapaWindowTile? { tiles.first(where: \.isNativeFullscreen) }
    var hasNativeFullscreen: Bool { nativeFullscreenTile != nil }
}

/// What Enter (or a double-click) on the Mapa selection does.
/// A selected/searched window wins; a card holding a native
/// fullscreen window goes to that window's Space (switching to the
/// workspace behind it would show nothing new); any other card
/// switches to its workspace.
enum MapaActivateTarget: Equatable {
    case window(UInt32)
    case workspace(String)
}

func mapaActivateTarget(card: MapaWorkspaceCard, enterTile: MapaWindowTile?) -> MapaActivateTarget {
    if let enterTile { return .window(enterTile.id) }
    if let fullscreen = card.nativeFullscreenTile { return .window(fullscreen.id) }
    return .workspace(card.id)
}

/// VoiceOver name for a workspace card, fullscreen included: the
/// chip is visual, never the card's whole identity.
func mapaCardAccessibilityLabel(slot: Int, card: MapaWorkspaceCard) -> String {
    var label = "Workspace \(slot)"
    if let name = mapaCardHeaderLabel(slot: slot, displayName: card.displayName) {
        label += ", \(name)"
    }
    label += ", \(card.tiles.count) window\(card.tiles.count == 1 ? "" : "s")"
    if let fullscreen = card.nativeFullscreenTile {
        label += ", contains a native fullscreen window, \(fullscreen.appName): \(fullscreen.title)"
        if let position = mapaTilePositionDescription(fullscreen, monitorName: card.monitorName) {
            label += ", \(position)"
        }
    }
    if card.isFocused { label += ", current" }
    return label
}

/// One connected display the Mapa can show workspaces on. `key` matches
/// `MapaWorkspaceCard.monitorKey` (the display's top-left corner), so a
/// card and its display group join without a second identity scheme.
struct MapaMonitorInfo: Identifiable, Equatable {
    let key: String
    let name: String
    let frame: CGRect
    var isMain: Bool = false
    var id: String { key }
}

/// The one display group that carries the "+" New workspace ghost: the
/// main display's group, always (Gabriel: "main sempre"). Non-main
/// groups never get a ghost; when an external display is main, the
/// ghost is there, and a single display is its own ghost group.
func mapaGhostMonitorKey(monitors: [MapaMonitorInfo]) -> String? {
    monitors.first(where: \.isMain)?.key ?? monitors.first?.key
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
            mapaFuzzyScore(needle, in: tile.searchText) != nil
        }
    }
}

/// Best matching window inside a card for a query, so Enter after typing
/// lands on the window the user searched for, not just its workspace.
func mapaBestMatchingTile(in card: MapaWorkspaceCard, query: String) -> MapaWindowTile? {
    let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
    guard !needle.isEmpty else { return nil }
    return card.tiles
        .compactMap { tile -> (MapaWindowTile, Int)? in
            // A tab-group member can be the match: Enter lands on that
            // member, not just the tile's representative window.
            let memberMatches = zip(tile.allMemberIds, tile.memberTitles.isEmpty ? [tile.title] : tile.memberTitles)
                .compactMap { memberId, title in
                    mapaFuzzyScore(needle, in: "\(tile.appName) \(title)".lowercased())
                        .map { (tile.asMember(memberId), $0) }
                }
            if let best = memberMatches.max(by: { $0.1 < $1.1 }) { return best }
            return mapaFuzzyScore(needle, in: tile.searchText).map { (tile, $0) }
        }
        .max { $0.1 < $1.1 }?.0
}

/// Fixed card row height: every card — and the ghost — is this tall,
/// whatever display it belongs to. The schematic inside keeps a fixed
/// height too, so rows never change height between display groups.
/// Kept short so cards read horizontal, like the displays they show:
/// width carries each display's aspect, height stays moderate.
let mapaCardSchematicHeight: CGFloat = 112
let mapaCardHeight: CGFloat = 164

/// Card width for a display: the schematic keeps the display's real
/// aspect ratio at the fixed schematic height (an ultrawide's cards
/// are wider, a built-in's squarer), plus card padding. Clamped so a
/// portrait display still gets a usable card and a 32:9 does not eat
/// the row, and capped at the panel's content width so a card never
/// overflows sideways — extra cards wrap to more rows and scroll.
func mapaCardWidth(displayFrame: CGRect, contentWidth: CGFloat = 0) -> CGFloat {
    guard displayFrame.width > 0, displayFrame.height > 0,
          displayFrame.width.isFinite, displayFrame.height.isFinite
    else { return 300 }
    // 1.25x aspect width so the whole card reads horizontal/legible.
    let schematicWidth = min(420, max(190, mapaCardSchematicHeight * displayFrame.width / displayFrame.height * 1.25))
    let width = schematicWidth + 20 // card padding, both sides
    guard contentWidth > 0 else { return width }
    return min(width, max(210, contentWidth))
}

/// How many cards of this width fit one row of the panel content.
func mapaCardColumns(contentWidth: CGFloat, cardWidth: CGFloat, spacing: CGFloat = 12) -> Int {
    guard contentWidth > 0, cardWidth > 0 else { return 3 }
    return max(1, Int((contentWidth + spacing) / (cardWidth + spacing)))
}

/// Rows a group wraps into at this column count (the Mapa scrolls
/// vertically; cards never shrink below their aspect width to fit).
func mapaCardRows(count: Int, columns: Int) -> Int {
    guard count > 0 else { return 0 }
    return Int(ceil(Double(count) / Double(max(1, columns))))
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

/// One visual line of the Mapa: every external display's group on the
/// first line, the main display's group on the line below. Grouping
/// is presentation only — slot order inside each group and the global
/// slot numbers are untouched, so alt-N still follows the slot array
/// even when the lines interleave slots (external 1 and 4 above main
/// 2, 3, 5). A filter that leaves only externals or only main yields
/// a single line, as does a single connected display.
struct MapaDisplayLine: Identifiable {
    let isExternal: Bool
    let groups: [(monitorKey: String, monitorName: String, cards: [MapaWorkspaceCard])]
    var id: Bool { isExternal }
}

func mapaDisplayLines(
    _ cards: [MapaWorkspaceCard], monitors: [MapaMonitorInfo]
) -> [MapaDisplayLine] {
    let groups = mapaCardsByMonitor(cards)
    guard monitors.count > 1, let mainKey = mapaGhostMonitorKey(monitors: monitors) else {
        return groups.isEmpty ? [] : [MapaDisplayLine(isExternal: false, groups: groups)]
    }
    // External groups in connected-display order, so the line reads
    // left-to-right the way the displays were sorted, not in slot
    // first-appearance order. Groups with no known monitor (stale
    // snapshot) keep their relative order after the known externals.
    let monitorOrder = Dictionary(monitors.enumerated().map { ($0.element.key, $0.offset) },
                                  uniquingKeysWith: { first, _ in first })
    let external = groups.filter { $0.monitorKey != mainKey }
        .sorted { (monitorOrder[$0.monitorKey] ?? .max) < (monitorOrder[$1.monitorKey] ?? .max) }
    let main = groups.filter { $0.monitorKey == mainKey }
    var lines: [MapaDisplayLine] = []
    if !external.isEmpty { lines.append(MapaDisplayLine(isExternal: true, groups: external)) }
    if !main.isEmpty { lines.append(MapaDisplayLine(isExternal: false, groups: main)) }
    return lines
}

/// Columns each external group block wraps into on the first line.
/// Each group keeps its own display's aspect card width — an
/// ultrawide's cards stay wide beside an iPad's narrower ones, the
/// horizontal proportion is the point — while the line's width is
/// shared in proportion to card count, then the widest block gives
/// up a column at a time until the blocks plus their gutters fit
/// the content width (or every block is one column and the line
/// wraps into rows instead of clipping).
func mapaGroupBlockColumns(
    cardCounts: [Int], cardWidths: [CGFloat], contentWidth: CGFloat,
    spacing: CGFloat = 12, groupSpacing: CGFloat = 24
) -> [Int] {
    guard !cardCounts.isEmpty, cardCounts.count == cardWidths.count else {
        return cardCounts.map { max(1, $0) }
    }
    guard contentWidth > 0, cardWidths.allSatisfy({ $0 > 0 }) else {
        return cardCounts.map { max(1, $0) }
    }
    let totalCards = max(1, cardCounts.reduce(0, +))
    var columns = zip(cardCounts, cardWidths).map { count, cardWidth -> Int in
        let share = contentWidth * CGFloat(max(1, count)) / CGFloat(totalCards)
        let fit = Int((share + spacing) / (cardWidth + spacing))
        return min(max(1, count), max(1, fit))
    }
    func totalWidth() -> CGFloat {
        zip(columns, cardWidths).reduce(0) {
            $0 + CGFloat($1.0) * $1.1 + CGFloat(max(0, $1.0 - 1)) * spacing
        } + CGFloat(max(0, columns.count - 1)) * groupSpacing
    }
    while totalWidth() > contentWidth,
          let widest = columns.indices.max(by: { columns[$0] < columns[$1] }),
          columns[widest] > 1 {
        columns[widest] -= 1
    }
    return columns
}

/// Greedy rows of group blocks for a line that cannot fit side by
/// side: blocks keep their order and wrap whole, header with cards,
/// never splitting a display group across rows.
func mapaGroupBlockRows(
    blockWidths: [CGFloat], contentWidth: CGFloat, spacing: CGFloat = 24
) -> [[Int]] {
    guard contentWidth > 0 else { return blockWidths.indices.map { [$0] } }
    var rows: [[Int]] = []
    var row: [Int] = []
    var rowWidth: CGFloat = 0
    for (index, width) in blockWidths.enumerated() {
        let needed = row.isEmpty ? width : rowWidth + spacing + width
        if !row.isEmpty, needed > contentWidth {
            rows.append(row)
            row = [index]
            rowWidth = width
        } else {
            row.append(index)
            rowWidth = needed
        }
    }
    if !row.isEmpty { rows.append(row) }
    return rows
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
    /// Panel content width, fed by the view's geometry; card widths
    /// cap at it and per-group column counts derive from it.
    var contentWidth: CGFloat = 0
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
        if let selectedTileId,
           let tile = card.tiles.first(where: { $0.allMemberIds.contains(selectedTileId) }) {
            return tile.asMember(selectedTileId)
        }
        return mapaBestMatchingTile(in: card, query: query)
    }

    /// Global slot of a card: the snapshot's slot when it has one,
    /// else its place in the ordered card array.
    func slot(of card: MapaWorkspaceCard) -> Int {
        if card.slot > 0 { return card.slot }
        return (cards.firstIndex { $0.id == card.id } ?? 0) + 1
    }

    /// Card width for one display group: the display's own aspect
    /// width, external line included. Sharing one width across the
    /// external line squashed the ultrawide and stretched the iPad;
    /// each group keeps its display's horizontal proportion.
    func cardWidth(monitorKey: String) -> CGFloat {
        let frame = monitors.first { $0.key == monitorKey }?.frame ?? .zero
        return mapaCardWidth(displayFrame: frame, contentWidth: contentWidth)
    }

    /// Columns in the selected card's display group block: vertical
    /// moves stride by the row the selection actually sits in, which
    /// differs between the external line's shared blocks and the
    /// main line's full-width grid.
    var selectedCardColumns: Int {
        guard let selectedCard else { return 3 }
        let lines = mapaDisplayLines(filteredCards, monitors: monitors)
        guard let line = lines.first(where: { line in
            line.groups.contains { $0.monitorKey == selectedCard.monitorKey }
        }), let groupIndex = line.groups.firstIndex(where: {
            $0.monitorKey == selectedCard.monitorKey
        }) else {
            return mapaCardColumns(contentWidth: contentWidth,
                                   cardWidth: cardWidth(monitorKey: selectedCard.monitorKey))
        }
        if line.isExternal {
            let columns = mapaGroupBlockColumns(
                cardCounts: line.groups.map { $0.cards.count },
                cardWidths: line.groups.map { cardWidth(monitorKey: $0.monitorKey) },
                contentWidth: contentWidth)
            return columns.indices.contains(groupIndex) ? columns[groupIndex] : 1
        }
        return mapaCardColumns(contentWidth: contentWidth,
                               cardWidth: cardWidth(monitorKey: selectedCard.monitorKey))
    }

    func move(dx: Int, dy: Int) {
        selection = mapaGridSelection(current: selection, dx: dx, dy: dy,
                                      count: filteredCards.count, columns: selectedCardColumns)
        selectedTileId = nil
    }

    func cycleTile(backwards: Bool) {
        guard let card = selectedCard, !card.tiles.isEmpty else { return }
        // Cycle every window, including tab-group members behind their
        // single tile, so collapsing the tile hides nobody from Tab.
        let members = card.tiles.flatMap(\.allMemberIds)
        guard let selectedTileId, let index = members.firstIndex(of: selectedTileId) else {
            self.selectedTileId = backwards ? members.last : members.first
            return
        }
        let next = backwards
            ? (index - 1 + members.count) % members.count
            : (index + 1) % members.count
        self.selectedTileId = members[next]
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
