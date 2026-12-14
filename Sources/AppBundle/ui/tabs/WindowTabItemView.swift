import SwiftUI

/// One tab as a floating pill. The bar itself is transparent — no background
/// rectangle of its own — so each pill carries its own material, as Safari's
/// tabs do over the toolbar: native glass, opaque under Reduce Transparency,
/// the custom solid chrome when chosen. The window's own close button closes
/// the window; the pill offers Close Window in its context menu and
/// VoiceOver actions instead of a hover close button duplicating it.
struct WindowTabItemView: View {
    @ChromeColors var colors

    let tab: WindowTabItemViewModel
    let width: CGFloat
    let height: CGFloat
    let isDragSource: Bool
    let isHovered: Bool

    var body: some View {
        // A tab squeezed to its icon drops the title, which its tooltip still gives.
        let iconOnly = width < windowTabIconOnlyWidth
        let pillRadius = windowTabPillCornerRadius(height: height)
        HStack(spacing: SpacingToken.s) {
            // Resting tabs recede as a whole, icon included, so the active
            // tab's app reads first.
            appIcon(size: 14)
                .opacity(tab.isActive || isDragSource ? 1 : 0.75)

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
            // The pill's own material, then the state tint over it: the
            // active pill is washed strongest, a hovered one less, a
            // resting one is the material alone.
            ZStack {
                OverlaySurface(cornerRadius: pillRadius)
                Capsule(style: .continuous)
                    .fill(colors.foreground.opacity(
                        windowTabPillTintOpacity(isActive: tab.isActive, isHovered: isHovered)))
            }
        }
        .overlay {
            Capsule(style: .continuous)
                .stroke(tabStrokeStyle, lineWidth: colors.increasedContrast ? StrokeToken.emphasis : StrokeToken.control)
        }
        // The active pill sits raised over the transparent bar; resting
        // pills stay flat on their material.
        .shadow(
            color: tab.isActive && !isDragSource ? Color.black.opacity(0.12) : Color.clear,
            radius: tab.isActive && !isDragSource ? 3 : 0,
            y: tab.isActive && !isDragSource ? 1 : 0,
        )
        .opacity(isDragSource ? 0.55 : 1.0)
        .contentShape(Capsule(style: .continuous))
    }

    private var tabForegroundStyle: Color {
        if tab.isActive { return colors.text(opacity: GlassToken.textPrimary) }
        if isDragSource { return colors.text(opacity: GlassToken.textSecondary) }
        return colors.text(opacity: isHovered ? GlassToken.textPrimary : windowTabRestingTextOpacity)
    }

    private var tabStrokeStyle: Color {
        if colors.increasedContrast {
            return colors.foreground.opacity(tab.isActive ? 1 : 0.6)
        }
        return colors.foreground.opacity(
            windowTabPillStrokeOpacity(isActive: tab.isActive, isHovered: isHovered))
    }
}
