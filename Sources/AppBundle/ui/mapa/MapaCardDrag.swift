import AppKit
import Common
import Foundation

// MARK: - Workspace-card drag intent (schematic miniature, no pixels)

/// What dropping a dragged workspace card would do, resolved once and
/// shown by the preview: the drop applies exactly this intent, never a
/// raw re-resolve at the release point. Precedence matches the drop
/// semantics that predate the preview: a display header wins (show
/// there), then a card on another display (swap displays), then plain
/// reorder among cards.
enum MapaCardDragIntent: Equatable {
    case reorder(targetId: String, placeAfter: Bool)
    case swap(targetId: String)
    case showOnDisplay(monitorKey: String)
}

/// Raw card-drag intent at a point, without hysteresis.
func mapaCardDragIntent(at point: CGPoint,
                        cardFrames: [(id: String, frame: CGRect)],
                        cards: [MapaWorkspaceCard],
                        monitorFrames: [String: CGRect],
                        draggingId: String) -> MapaCardDragIntent? {
    guard let dragging = cards.first(where: { $0.id == draggingId }) else { return nil }
    // Onto another display's header: show it there. Checked first so
    // the past-the-last-card reorder fallback cannot also claim a
    // header below the cards.
    if let monitorKey = monitorFrames.keys.sorted().first(where: { key in
        key != dragging.monitorKey && monitorFrames[key]?.contains(point) == true
    }) {
        return .showOnDisplay(monitorKey: monitorKey)
    }
    if let swapTargetId = mapaCardSwapTarget(at: point, cardFrames: cardFrames,
                                             cards: cards, draggingId: draggingId) {
        return .swap(targetId: swapTargetId)
    }
    if let target = mapaReorderTarget(at: point, cardFrames: cardFrames, draggingId: draggingId) {
        return .reorder(targetId: target.targetId, placeAfter: target.placeAfter)
    }
    return nil
}

/// The rectangle whose expanded bounds hold a shown intent: the half
/// of the target card the insertion seam belongs to, the whole swap
/// target, or the display header.
func mapaCardDragHoldFrame(_ intent: MapaCardDragIntent,
                           cardFrames: [(id: String, frame: CGRect)],
                           monitorFrames: [String: CGRect]) -> CGRect? {
    switch intent {
        case .reorder(let targetId, let placeAfter):
            guard let frame = cardFrames.first(where: { $0.id == targetId })?.frame else { return nil }
            return CGRect(x: placeAfter ? frame.midX : frame.minX, y: frame.minY,
                          width: frame.width / 2, height: frame.height)
        case .swap(let targetId):
            return cardFrames.first(where: { $0.id == targetId })?.frame
        case .showOnDisplay(let monitorKey):
            return monitorFrames[monitorKey]
    }
}

/// Card-drag intent with hysteresis: once an intent is shown, the
/// pointer must leave its hold frame expanded by `margin` before the
/// intent flips, so hovering on a card middle, a card seam or a
/// header edge does not flicker the ghost between slots. The same
/// margin the window intent zones use.
func mapaCardDragIntent(at point: CGPoint,
                        cardFrames: [(id: String, frame: CGRect)],
                        cards: [MapaWorkspaceCard],
                        monitorFrames: [String: CGRect],
                        draggingId: String,
                        previous: MapaCardDragIntent?,
                        margin: CGFloat = 8) -> MapaCardDragIntent? {
    let raw = mapaCardDragIntent(at: point, cardFrames: cardFrames, cards: cards,
                                 monitorFrames: monitorFrames, draggingId: draggingId)
    guard let previous, raw != previous,
          let hold = mapaCardDragHoldFrame(previous, cardFrames: cardFrames,
                                           monitorFrames: monitorFrames),
          hold.insetBy(dx: -margin, dy: -margin).contains(point)
    else { return raw }
    return previous
}

// MARK: - Exact card-drag preview geometry

/// The shown preview for a card drag: the whole-card ghost at the
/// exact slot the card will occupy, the insertion bar on the seam it
/// will land in (reorder / show-on-display; a swap's ghost over the
/// target card is the whole story), and the short action label.
struct MapaCardDragPreview: Equatable {
    let intent: MapaCardDragIntent
    let ghostFrame: CGRect
    let insertionBar: CGRect?
    let label: String
    /// Reorder that lands the card back in its own slot: dropping is
    /// a no-op, and the preview says so instead of promising a move.
    let isNoOp: Bool
}

private func mapaInsertionBar(seamX: CGFloat, in frame: CGRect, spacing: CGFloat) -> CGRect {
    let thickness: CGFloat = 4
    return CGRect(x: seamX - thickness / 2, y: frame.minY + spacing,
                  width: thickness, height: max(frame.height - spacing * 2, 0))
}

/// Preview geometry for a shown intent. `cards` is the displayed
/// (filtered) card list the frames belong to, in presentation order;
/// slot math runs inside the destination display group, whose grid
/// slots keep their frames when the order changes. The ghost frame
/// accounts for the dragged card leaving its origin slot, so it is
/// the slot the card really ends in, not the target card's frame.
func mapaCardDragPreview(intent: MapaCardDragIntent,
                         draggingId: String,
                         cards: [MapaWorkspaceCard],
                         cardFrames: [(id: String, frame: CGRect)],
                         monitorNames: [String: String],
                         contentWidth: CGFloat,
                         cardWidth: (String) -> CGFloat,
                         spacing: CGFloat = 12) -> MapaCardDragPreview? {
    guard let dragging = cards.first(where: { $0.id == draggingId }) else { return nil }
    let frameById = Dictionary(cardFrames.map { ($0.id, $0.frame) },
                               uniquingKeysWith: { _, new in new })
    switch intent {
        case .swap(let targetId):
            guard let targetFrame = frameById[targetId] else { return nil }
            return MapaCardDragPreview(intent: intent, ghostFrame: targetFrame,
                                       insertionBar: nil, label: "Swap displays",
                                       isNoOp: false)
        case .reorder(let targetId, let placeAfter):
            let group = cards.filter { $0.monitorKey == dragging.monitorKey }
            guard let originIndex = group.firstIndex(where: { $0.id == draggingId })
            else { return nil }
            let without = group.filter { $0.id != draggingId }
            // Insertion index in the group without the dragged card.
            // A target outside the group is the past-the-end fallback:
            // the card lands last in its own group.
            let insertion: Int
            if let targetIndex = without.firstIndex(where: { $0.id == targetId }) {
                insertion = targetIndex + (placeAfter ? 1 : 0)
            } else {
                insertion = without.count
            }
            // The final slot: the frame of the group card currently
            // sitting at the destination index (slots do not move,
            // cards shift through them).
            guard group.indices.contains(insertion),
                  let ghost = frameById[group[insertion].id]
            else { return nil }
            // Seam between the predecessor and successor of the
            // insertion point in the group without the dragged card.
            let bar: CGRect?
            if without.indices.contains(insertion), let successor = frameById[without[insertion].id] {
                bar = mapaInsertionBar(seamX: successor.minX - spacing / 2,
                                       in: successor, spacing: spacing)
            } else if insertion > 0, let predecessor = frameById[without[insertion - 1].id] {
                bar = mapaInsertionBar(seamX: predecessor.maxX + spacing / 2,
                                       in: predecessor, spacing: spacing)
            } else {
                bar = nil
            }
            let isNoOp = insertion == originIndex
            let targetName = cards.first(where: { $0.id == targetId })?.displayName ?? targetId
            let label = isNoOp ? "Stays here"
                : "Reorder · \(placeAfter ? "after" : "before") \(targetName)"
            return MapaCardDragPreview(intent: intent, ghostFrame: ghost,
                                       insertionBar: bar, label: label, isNoOp: isNoOp)
        case .showOnDisplay(let monitorKey):
            let group = cards.filter { $0.monitorKey == monitorKey }
            guard let firstFrame = group.first.flatMap({ frameById[$0.id] }) else { return nil }
            // Presentation order does not change when a workspace
            // moves display, so it lands among the destination group
            // wherever its order puts it.
            let draggingOrder = cards.firstIndex(where: { $0.id == draggingId }) ?? 0
            let insertion = group.filter { card in
                (cards.firstIndex(where: { $0.id == card.id }) ?? 0) < draggingOrder
            }.count
            let ghost: CGRect
            if group.indices.contains(insertion), let slot = frameById[group[insertion].id] {
                ghost = slot
            } else {
                // Append slot: the next grid cell of the destination
                // group, wrapping to a new row at its column count,
                // sized like that group's cards (aspect width).
                let width = cardWidth(monitorKey)
                let columns = mapaCardColumns(contentWidth: contentWidth,
                                              cardWidth: width, spacing: spacing)
                ghost = CGRect(
                    x: firstFrame.minX + CGFloat(insertion % columns) * (width + spacing),
                    y: firstFrame.minY + CGFloat(insertion / columns) * (mapaCardHeight + spacing),
                    width: width, height: mapaCardHeight)
            }
            let name = monitorNames[monitorKey] ?? group.first?.monitorName ?? "display"
            return MapaCardDragPreview(
                intent: intent, ghostFrame: ghost,
                insertionBar: mapaInsertionBar(seamX: ghost.minX - spacing / 2,
                                               in: ghost, spacing: spacing),
                label: "Show on \(name)", isNoOp: false)
    }
}
