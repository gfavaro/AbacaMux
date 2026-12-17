import AppKit
import Common
import SwiftUI

/// Drag preview for the Mapa: exact-geometry ghost, insertion bar,
/// floating chip. Split from MapaView for the file-size gate.
extension MapaView {
    /// Floating chip + intent-zone preview in miniature while dragging.
    @ViewBuilder
    var dragPreview: some View {
        if let draggingWindow {
            if isNewWorkspaceDropTarget, let ghostFrame = newWorkspaceFrame {
                RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                    .fill(mapaAccentColor.opacity(0.18))
                    .overlay {
                        RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                            .strokeBorder(mapaAccentColor, lineWidth: 2)
                    }
                    .frame(width: ghostFrame.width, height: ghostFrame.height)
                    .position(x: ghostFrame.midX, y: ghostFrame.midY)
                    .allowsHitTesting(false)
            }
            if let target = dropTarget, target.cardId != draggingWindow.cardId || target.tileId != draggingWindow.tile.id {
                dropGhost(target: target, draggingWindow: draggingWindow)
            }
            dragChip(title: windowDragChipTitle(draggingWindow.tile),
                     subtitle: windowDragChipSubtitle(draggingWindow),
                     location: draggingWindow.location)
        } else if let draggingCard {
            if let preview = cardDragPreview {
                cardDropGhost(preview: preview, draggingCardId: draggingCard.cardId)
            }
            dragChip(title: cardDragChipTitle(draggingCard.cardId),
                     subtitle: cardDragChipSubtitle(draggingCard.cardId),
                     location: draggingCard.location)
        }
    }

    func windowDragChipTitle(_ tile: MapaWindowTile) -> String {
        tile.tabCount > 1
            ? "\(tile.appName) · \(pluralizedCount(tile.tabCount, "tab"))"
            : tile.title
    }

    func windowDragChipSubtitle(_ dragging: (tile: MapaWindowTile, cardId: String, location: CGPoint)) -> String? {
        if isNewWorkspaceDropTarget { return "New workspace · window moves into it" }
        guard let target = dropTarget else { return nil }
        let card: MapaWorkspaceCard? = model.cards.first(where: { $0.id == target.cardId })
        let name: String = card?.displayName ?? target.cardId
        let targetTile: MapaWindowTile? = card?.tiles.first(where: { $0.allMemberIds.contains(target.tileId ?? 0) })
        let appendsOnly: Bool = dragging.tile.isFloating
            || (dragging.tile.tabCount > 1 && target.zone == .tab)
            || targetTile?.isMinimized == true
        let action: String = appendsOnly ? "Move here" : target.label
        return "\(action) · \(name)"
    }

    func cardDragChipTitle(_ cardId: String) -> String {
        model.cards.first(where: { $0.id == cardId })?.displayName ?? cardId
    }

    func cardDragChipSubtitle(_ cardId: String) -> String? {
        if let target = cardSwapTarget {
            let mine: MapaWorkspaceCard? = model.cards.first(where: { $0.id == cardId })
            return "Swap displays with \(target.displayName) · it moves to \(mine?.monitorName ?? "your display")"
        }
        // Reorder / show-on-display / stays-here: the ghost label.
        if let preview = cardDragPreview { return preview.label }
        if let monitor = monitorDropTarget { return "Show on \(monitor.name)" }
        if let target = reorderTarget {
            let name: String = model.cards.first(where: { $0.id == target.targetId })?.displayName ?? target.targetId
            return target.placeAfter ? "Reorder · after \(name)" : "Reorder · before \(name)"
        }
        return nil
    }

    /// Exact-slot ghost for a dragged workspace card: the whole card,
    /// translucent, at the size and position of the slot it will
    /// occupy (destination display's card width included), its name
    /// where the card header would be, the action label on the ghost,
    /// and the insertion bar on the seam it will land in.
    @ViewBuilder
    func cardDropGhost(preview: MapaCardDragPreview, draggingCardId: String) -> some View {
        let ghost = preview.ghostFrame
        let card: MapaWorkspaceCard? = model.cards.first(where: { $0.id == draggingCardId })
        let windowCount: Int = card?.tiles.reduce(0) { $0 + $1.allMemberIds.count } ?? 0
        RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
            .fill(mapaAccentColor.opacity(0.22))
            .overlay {
                RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                    .strokeBorder(mapaAccentColor, lineWidth: 2)
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(card?.displayName ?? draggingCardId)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Text(pluralizedCount(windowCount, "window"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
            }
            .overlay(alignment: .bottom) {
                Text(preview.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(mapaAccentColor)
                    .lineLimit(1)
                    .padding(.horizontal, SpacingToken.s)
                    .padding(.vertical, SpacingToken.xxs)
                    .background(Capsule().fill(Color.primary.opacity(GlassToken.fillActive)))
                    .padding(.bottom, SpacingToken.s)
            }
            .frame(width: ghost.width, height: ghost.height)
            .position(x: ghost.midX, y: ghost.midY)
            .allowsHitTesting(false)
        if let bar = preview.insertionBar {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(mapaAccentColor)
                .frame(width: bar.width, height: bar.height)
                .position(x: bar.midX, y: bar.midY)
                .allowsHitTesting(false)
        }
    }

    /// Exact-geometry drop ghost: the translucent tile the window will
    /// occupy, the insertion bar on a split seam, and the action label
    /// on the ghost itself. Append (no tile) ghosts the whole card.
    @ViewBuilder
    func dropGhost(target: MapaDropTarget,
                           draggingWindow: (tile: MapaWindowTile, cardId: String, location: CGPoint)) -> some View {
        let appendsOnly = draggingWindow.tile.isFloating
            || (draggingWindow.tile.tabCount > 1 && target.zone == .tab)
        if let tileId = target.tileId, let zone = target.zone, !appendsOnly,
           let tileFrame = tileFrames[tileId]?.frame {
            let ghost = mapaDropGhostFrame(zone, in: tileFrame)
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .fill(mapaAccentColor.opacity(0.28))
                .overlay {
                    RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                        .strokeBorder(mapaAccentColor, lineWidth: 2)
                }
                .overlay {
                    if ghost.width > 64, ghost.height > 28 {
                        Text(target.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(mapaAccentColor)
                            .lineLimit(1)
                    }
                }
                .frame(width: ghost.width, height: ghost.height)
                .position(x: ghost.midX, y: ghost.midY)
                .allowsHitTesting(false)
            if let bar = mapaDropInsertionBar(zone, in: tileFrame) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(mapaAccentColor)
                    .frame(width: bar.width, height: bar.height)
                    .position(x: bar.midX, y: bar.midY)
                    .allowsHitTesting(false)
            }
        } else if let cardFrame = cardFrames[target.cardId] {
            let ghost = cardFrame.insetBy(dx: 4, dy: 4)
            RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                .fill(mapaAccentColor.opacity(0.14))
                .overlay {
                    RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .foregroundStyle(mapaAccentColor)
                }
                .overlay(alignment: .bottom) {
                    Text("Move here")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(mapaAccentColor)
                        .padding(.bottom, SpacingToken.s)
                }
                .frame(width: ghost.width, height: ghost.height)
                .position(x: ghost.midX, y: ghost.midY)
                .allowsHitTesting(false)
        }
    }

    func dragChip(title: String, subtitle: String?, location: CGPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.middle)
            if let subtitle {
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, SpacingToken.s)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .fill(Color.primary.opacity(GlassToken.fillActive))
                .shadow(radius: 8, y: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .strokeBorder(mapaAccentColor, lineWidth: 1.5)
        }
        .frame(maxWidth: 280, alignment: .leading)
        .position(x: location.x + 90, y: location.y + 28)
        .allowsHitTesting(false)
    }

}
