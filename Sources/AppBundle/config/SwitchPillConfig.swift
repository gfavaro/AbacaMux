import Foundation

/// The workspace switch pill: a brief, non-interactive strip shown only on a
/// confirmed workspace switch (keyboard, horizontal gesture, CLI, external
/// app activation, move-workspace-to-monitor). It never shows window titles,
/// only workspace names and app icons, and needs no Screen Recording.
/// `switch-pill = 'icons'` (default) or `'off'`;
/// `switch-pill-position = 'bottom'` (default) or `'top'`, both anchored to
/// the changed display's visible frame so the notch and Dock are cleared.
/// `switch-pill-size = 'small'|'medium'|'large'` (default `'medium'`)
/// scales the pill's geometry; medium is the original size exactly.
enum SwitchPillMode: String, CaseIterable, Identifiable, Sendable {
    case icons, off
    var id: String { rawValue }
}

enum SwitchPillPosition: String, CaseIterable, Identifiable, Sendable {
    case bottom, top
    var id: String { rawValue }
}

enum SwitchPillSize: String, CaseIterable, Identifiable, Sendable {
    case small, medium, large
    var id: String { rawValue }

    /// Geometry scale relative to medium. Medium is 1, so the default
    /// pill keeps its original geometry point for point.
    var scale: CGFloat {
        switch self {
            case .small: 0.8
            case .medium: 1.0
            case .large: 1.25
        }
    }

    var metrics: SwitchPillMetrics { SwitchPillMetrics(scale: scale) }
}

/// Every pill dimension, derived from the medium values by one scale so
/// small and large stay proportional (icons, name, padding, marker).
struct SwitchPillMetrics: Equatable {
    let cellSpacing: CGFloat
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let cornerRadius: CGFloat
    let cellContentSpacing: CGFloat
    let iconSpacing: CGFloat
    let currentIconSize: CGFloat
    let otherIconSize: CGFloat
    let currentEmptySymbolSize: CGFloat
    let otherEmptySymbolSize: CGFloat
    let nameFontSize: CGFloat
    let currentCellHorizontalPadding: CGFloat
    let otherCellHorizontalPadding: CGFloat
    let cellVerticalPadding: CGFloat
    let cellCornerRadius: CGFloat
    let markerWidth: CGFloat
    let markerHeight: CGFloat

    init(scale: CGFloat) {
        // Medium (scale 1) values: SpacingToken xs/s/m/xxs, RadiusToken
        // section, TypographyToken.headline and the original literals.
        cellSpacing = 4 * scale
        horizontalPadding = 12 * scale
        verticalPadding = 8 * scale
        cornerRadius = 22 * scale
        cellContentSpacing = 2 * scale
        iconSpacing = 2 * scale
        currentIconSize = 22 * scale
        otherIconSize = 16 * scale
        currentEmptySymbolSize = 18 * scale
        otherEmptySymbolSize = 14 * scale
        nameFontSize = 13 * scale
        currentCellHorizontalPadding = 8 * scale
        otherCellHorizontalPadding = 4 * scale
        cellVerticalPadding = 4 * scale
        cellCornerRadius = 12 * scale
        markerWidth = 18 * scale
        markerHeight = 3 * scale
    }
}
