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
            dragChip(
                title: draggingWindow.tile.tabCount > 1
                    ? "\(draggingWindow.tile.appName) · \(pluralizedCount(draggingWindow.tile.tabCount, "tab"))"
                    : draggingWindow.tile.title,
                subtitle: isNewWorkspaceDropTarget ? "New workspace · window moves into it"
                    : dropTarget.map { target in
                        let name = model.cards.first(where: { $0.id == target.cardId })?.displayName ?? target.cardId
                        let targetTile = model.cards.first(where: { $0.id == target.cardId })?
                            .tiles.first(where: { $0.allMemberIds.contains(target.tileId ?? 0) })
                        let appendsOnly = draggingWindow.tile.isFloating
                            || (draggingWindow.tile.tabCount > 1 && target.zone == .tab)
                            || targetTile?.isMinimized == true
                        return "\(appendsOnly ? "Move here" : target.label) · \(name)"
                    },
                location: draggingWindow.location)
        } else if let draggingCard {
            dragChip(
                title: model.cards.first(where: { $0.id == draggingCard.cardId })?.displayName ?? draggingCard.cardId,
                subtitle: monitorDropTarget.map { "Show on \($0.name)" }
                    ?? cardSwapTarget.map { target in
                        let mine = model.cards.first(where: { $0.id == draggingCard.cardId })
                        return "Swap displays with \(target.displayName) · it moves to \(mine?.monitorName ?? "your display")"
                    }
                    ?? reorderTarget.map { target in
                    let name = model.cards.first(where: { $0.id == target.targetId })?.displayName ?? target.targetId
                    return target.placeAfter ? "After \(name)" : "Before \(name)"
                },
                location: draggingCard.location)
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
