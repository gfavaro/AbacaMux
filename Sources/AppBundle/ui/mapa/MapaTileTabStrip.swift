import SwiftUI

/// The mini tab strip across a tabbed Mapa tile's top: one segment per
/// tab with its own icon and (room permitting) title, the shown tab
/// highlighted in the accent, the rest receding. Schematic only —
/// icons and titles, never captured pixels. The tile's VoiceOver label
/// names every tab, so the strip itself is decorative there.
struct MapaTileTabStripView: View {
    let tile: MapaWindowTile
    let layout: MapaTabStripLayout

    var body: some View {
        HStack(spacing: 3) {
            ForEach(mapaTabStripVisibleMembers(tile.tabMembers, layout: layout)) { member in
                MapaTileTabSegmentView(member: member, layout: layout)
            }
            if layout.overflowCount > 0 {
                Text("+\(layout.overflowCount)")
                    .font(.system(size: TypographyToken.caption, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: layout.segmentWidth, height: 20)
                    .background {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(GlassToken.fillResting))
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }
}

private struct MapaTileTabSegmentView: View {
    let member: MapaTabMember
    let layout: MapaTabStripLayout

    var body: some View {
        HStack(spacing: SpacingToken.xs) {
            if let icon = member.icon {
                Image(nsImage: icon).resizable()
                    .frame(width: 12, height: 12)
                    .opacity(member.isActive ? 1 : 0.75)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            if layout.mode == .titled {
                Text(mapaTruncatedTileTitle(member.title, layout: MapaTileTextLayout(
                        iconSize: 12, titleLines: 1, showsBadges: false,
                        maxTitleCharacters: max(4, Int((layout.segmentWidth - 28) / 5)))) ?? member.title)
                    .font(.system(size: TypographyToken.caption,
                                  weight: member.isActive ? .semibold : .medium))
                    .foregroundStyle(member.isActive ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, layout.mode == .titled ? SpacingToken.xs : 0)
        .frame(width: layout.segmentWidth, height: 20,
               alignment: layout.mode == .titled ? .leading : .center)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(member.isActive ? mapaAccentColor.opacity(0.20)
                                      : Color.primary.opacity(GlassToken.fillResting))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(member.isActive ? mapaAccentColor.opacity(0.55)
                                              : Color.primary.opacity(GlassToken.borderOpacity),
                              lineWidth: StrokeToken.hairline)
        }
        .clipped()
    }
}

/// A tile's state badge (floating, minimized, tab count when the strip
/// cannot show the tabs themselves).
struct MapaTileBadgeView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: TypographyToken.caption))
            .padding(.horizontal, SpacingToken.xs)
            .background(Capsule().fill(Color.primary.opacity(GlassToken.fillActive)))
    }
}

/// A Mapa tile's card surface. A tabbed tile stacks two cards behind
/// the front one, offset toward the top-right, all inside the tile's
/// rectangle so neighbours are never covered.
struct MapaTileBackgroundView: View {
    let stacked: Bool
    let isFocused: Bool
    let isFloating: Bool

    var body: some View {
        ZStack {
            if stacked {
                layer(fill: GlassToken.fillFaint)
                    .padding(.leading, 8).padding(.bottom, 8)
                layer(fill: GlassToken.fillResting)
                    .padding(.leading, 4).padding(.bottom, 4)
            }
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .fill(Color.primary.opacity(isFocused ? GlassToken.fillHover : GlassToken.fillResting))
                .shadow(color: .black.opacity(isFloating ? ShadowToken.resting.opacity : 0),
                        radius: ShadowToken.resting.radius, y: ShadowToken.resting.y)
                .padding(.top, stacked ? 8 : 0)
                .padding(.trailing, stacked ? 8 : 0)
        }
    }

    private func layer(fill: Double) -> some View {
        RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
            .fill(Color.primary.opacity(fill))
            .overlay {
                RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                    .strokeBorder(Color.primary.opacity(GlassToken.borderOpacity),
                                  lineWidth: StrokeToken.hairline)
            }
    }
}
