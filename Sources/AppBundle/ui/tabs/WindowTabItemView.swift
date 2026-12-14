import SwiftUI

struct WindowTabItemView: View {
    @ChromeColors var colors

    let tab: WindowTabItemViewModel
    let width: CGFloat
    let height: CGFloat
    let isDragSource: Bool
    let isHovered: Bool
    var showsSeparator = false

    var body: some View {
        // A tab squeezed to its icon drops the title, which its tooltip still gives.
        let iconOnly = width < windowTabIconOnlyWidth
        HStack(spacing: SpacingToken.s) {
            // Resting tabs recede as a whole, icon included, so the active
            // tab's app reads first. On hover the close button takes the
            // icon's place, as in Safari and Finder, so the icon steps aside.
            appIcon(size: 14)
                .opacity(iconOpacity)

            if !iconOnly {
                Text(tab.title)
                    .font(.system(size: TypographyToken.body, weight: tab.isActive ? .semibold : .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .foregroundStyle(tabForegroundStyle)
        .padding(.horizontal, iconOnly ? 0 : 10)
        .frame(width: width, height: height, alignment: iconOnly ? .center : .leading)
        .help(tab.title.isEmpty ? tab.appName : tab.title)
        .background {
            RoundedRectangle(cornerRadius: windowTabStripInnerCornerRadius, style: .continuous)
                .fill(tabFill)
        }
        .overlay {
            RoundedRectangle(cornerRadius: windowTabStripInnerCornerRadius, style: .continuous)
                .stroke(tabStrokeStyle, lineWidth: colors.increasedContrast ? StrokeToken.emphasis : StrokeToken.control)
        }
        .overlay(alignment: .leading) {
            if showsSeparator {
                Capsule()
                    .fill(colors.separator)
                    .frame(width: 1, height: height * 0.55)
                    .offset(x: -(windowTabStripTabSpacing / 2) - 0.5)
                    .allowsHitTesting(false)
            }
        }
        // The active pill sits raised on the bar; resting tabs stay flat.
        .shadow(
            color: tab.isActive && !isDragSource ? Color.black.opacity(0.12) : Color.clear,
            radius: tab.isActive && !isDragSource ? 3 : 0,
            y: tab.isActive && !isDragSource ? 1 : 0,
        )
        .opacity(isDragSource ? 0.55 : 1.0)
        .contentShape(Rectangle())
    }

    private var iconOpacity: Double {
        if isHovered && !isDragSource && width >= windowTabIconOnlyWidth { return 0 }
        return tab.isActive || isDragSource ? 1 : 0.75
    }

    // Only the active tab is a raised pill; resting tabs sit on the bar, as in Safari. With a pill
    // on every tab, the active one differed by a slightly lighter grey and was hard to pick out.
    private var tabFill: Color {
        if tab.isActive { return colors.foreground.opacity(GlassToken.fillActive) }
        return isHovered ? colors.foreground.opacity(GlassToken.fillFaint) : .clear
    }

    private var tabForegroundStyle: Color {
        if tab.isActive { return colors.text(opacity: GlassToken.textPrimary) }
        if isDragSource { return colors.text(opacity: GlassToken.textSecondary) }
        return colors.text(opacity: isHovered ? GlassToken.textPrimary : windowTabRestingTextOpacity)
    }

    private var tabStrokeStyle: Color {
        if tab.isActive { return colors.foreground.opacity(colors.increasedContrast ? 1 : GlassToken.strokeActive) }
        if colors.increasedContrast { return colors.foreground.opacity(0.6) }
        return isHovered ? colors.foreground.opacity(GlassToken.strokeResting) : .clear
    }
}

/// The × a hovered tab shows over its app icon, as Safari and Finder tabs do.
/// Closing runs the ordinary `close` command for that window, so an app that
/// wants to prompt (unsaved work) prompts exactly as it would for Cmd+W.
struct WindowTabCloseButton: View {
    @ChromeColors var colors
    let windowId: UInt32
    @State private var isHovered = false

    var body: some View {
        Button {
            guard !isWindowTabStripDragInProgress() else { return }
            closeWindowFromTabStrip(windowId)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(colors.text(opacity: isHovered ? GlassToken.textPrimary : GlassToken.textSecondary))
                .frame(width: windowTabCloseButtonSize, height: windowTabCloseButtonSize)
                .background {
                    Circle()
                        .fill(colors.foreground.opacity(isHovered ? GlassToken.fillHover : GlassToken.fillFaint))
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Close Window")
        .accessibilityLabel("Close Window")
    }
}
