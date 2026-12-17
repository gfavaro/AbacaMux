import AppKit
import Common
import SwiftUI

extension MapaView {
    func selectionSummary(_ card: MapaWorkspaceCard) -> String {
        let count = card.tiles.reduce(0) { $0 + $1.allMemberIds.count }
        let windows = pluralizedCount(count, "window")
        let slot = model.slot(of: card)
        let title = mapaCardHeaderLabel(slot: slot, displayName: card.displayName)
            .map { "\(slot) \($0)" } ?? "\(slot)"
        let fullscreen = card.nativeFullscreenTile.map {
            " · \(mapaFullscreenSummary($0, monitorName: card.monitorName))"
        } ?? ""
        guard !card.monitorName.isEmpty else {
            return "\(title) · \(windows)\(fullscreen)"
        }
        return "\(title) · \(mapaShortMonitorName(card.monitorName)) · \(windows)\(fullscreen)"
    }

    /// A native-fullscreen window as its own card in its monitor's
    /// group, linked to its origin workspace: the header says the
    /// origin slot, no slot of its own is invented, and there is
    /// no rename/close/display menu. Click selects the origin
    /// workspace and this tile (Tab/search reach it the same way);
    /// click/double-click/Enter goes to its Space, the explicit
    /// Exit fullscreen button (or Ctrl+Cmd+F) undoes fullscreen and
    /// returns it as a tile; it never drags.
    func fullscreenCardView(_ entry: MapaFullscreenCardEntry, width: CGFloat) -> some View {
        let tile = entry.tile
        let origin = entry.originCard
        let isEnterTarget = model.enterTile.map { tile.allMemberIds.contains($0.id) } == true
        let slot = model.slot(of: origin)
        return VStack(alignment: .leading, spacing: SpacingToken.s) {
            HStack(spacing: SpacingToken.s) {
                Text("\u{21b3} \(slot)")
                    .font(.system(size: TypographyToken.title, weight: .bold))
                    .foregroundStyle(mapaAccentColor)
                Spacer()
                MapaTileBadgeView(
                    text: mapaFullscreenChipText(tile, monitorName: origin.monitorName))
            }
            .frame(height: 24)
            HStack(spacing: SpacingToken.m) {
                if let icon = tile.icon {
                    Image(nsImage: icon).resizable()
                        .frame(width: 36, height: 36)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "macwindow")
                        .font(.system(size: 30))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: SpacingToken.xs) {
                    Text("\(tile.appName) \u{2014} \(tile.title)")
                        .font(.system(size: TypographyToken.footnote, weight: .semibold))
                        .lineLimit(3).truncationMode(.tail).fixedSize(horizontal: false, vertical: true)
                    Text("own Space \u{00b7} from slot \(slot)")
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).fixedSize()
                    Text("Click goes there \u{00b7} \u{2303}\u{2318}F exits")
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).fixedSize()
                }
                Spacer(minLength: 0)
            }
            .padding(SpacingToken.m)
            .frame(maxWidth: .infinity, minHeight: mapaCardSchematicHeight - 34)
            .background {
                RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                    .fill(mapaAccentColor.opacity(0.10))
            }
            .overlay {
                RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                    .strokeBorder(mapaAccentColor.opacity(0.55), lineWidth: 1)
            }
            Button {
                model.select(cardId: origin.id)
                model.selectedTileId = tile.id
                actions.exitNativeFullscreen(tile.id)
            } label: {
                Label("Exit fullscreen", systemImage: "arrow.down.right.and.arrow.up.left")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .help("Exit native fullscreen: the window returns as a tile in workspace slot \(slot) (Ctrl+Cmd+F)")
            .accessibilityLabel("Exit fullscreen for \(tile.appName) \(tile.title), return to workspace slot \(slot)")
        }
        .padding(10)
        .frame(width: width, height: mapaCardHeight)
        .background {
            RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                .fill(Color.primary.opacity(isEnterTarget ? GlassToken.fillActive : GlassToken.fillResting))
        }
        .overlay {
            RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                .strokeBorder(isEnterTarget ? mapaAccentColor : mapaAccentColor.opacity(0.55),
                              lineWidth: isEnterTarget ? 2 : 1)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            model.select(cardId: origin.id)
            model.selectedTileId = tile.id
            onActivate()
        }
        .onTapGesture {
            model.select(cardId: origin.id)
            model.selectedTileId = tile.id
            onActivate()
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: MapaTileFramesKey.self,
                    value: [tile.id: MapaTileFrame(
                        cardId: origin.id, frame: proxy.frame(in: .named("mapa")))])
            }
        }
        .help("\(mapaFullscreenSummary(tile, monitorName: origin.monitorName)), in its own Space, from workspace slot \(slot) \u{00b7} click or Enter goes there \u{00b7} Exit fullscreen undoes it \u{00b7} cannot be dragged between workspaces")
        .accessibilityLabel("\(mapaTileAccessibilityLabel(tile)), fullscreen card from workspace slot \(slot)")
    }

    /// The schematic: window rectangles at their real relative geometry,
    /// icon + title inside, state as ring/opacity/badges. No thumbnails.
    func schematic(_ card: MapaWorkspaceCard, selected: Bool) -> some View {
        GeometryReader { proxy in
            // Resolved, never raw: stale/overlapping saved frames fall
            // back to a grid instead of drawing titles over each other.
            let resolved = mapaResolvedUnitFrames(card.tiles)
            // Native fullscreen lives in its own Space and gets
            // its own card in the monitor group, so the normal
            // tiles map into the whole schematic here.
            let split = (mainFrame: CGRect(origin: .zero, size: proxy.size),
                         stripFrames: [CGRect]())
            ZStack {
                RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                    .fill(Color.primary.opacity(GlassToken.fillFaint))
                if card.tiles.isEmpty {
                    Text("Empty").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(card.tiles.enumerated()), id: \.element.id) { index, tile in
                    if !tile.isNativeFullscreen {
                        let unit = resolved[index]
                        let main = split.mainFrame
                        let frame = CGRect(x: main.minX + unit.minX * main.width + 2,
                                           y: main.minY + unit.minY * main.height + 2,
                                           width: max(24, unit.width * main.width - 4),
                                           height: max(20, unit.height * main.height - 4))
                        tileView(tile, in: frame, card: card, cardSelected: selected)
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                    }
                }
            }
        }
    }

}
