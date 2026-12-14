import AppKit
import Common
import SwiftUI

// MARK: - Constants

// Fallback when the system window corner radius can't be probed from AppKit (see
// systemWindowCornerRadius). 16 is the measured unified radius on macOS 27.
let windowTabPreviewCornerRadius: CGFloat = 16
let windowTabStripContentHorizontalPadding: CGFloat = 3
/// Between the strip's leading edge and its scrolling tabs.
let windowTabStripLeadingInset: CGFloat = 2
let windowTabStripReservedHandleWidth: CGFloat = 24
let windowTabStripTrailingGroupDragGutterWidth: CGFloat = 28
let windowTabStripTabSpacing: CGFloat = 4
let windowTabStripPreferredTabWidth: CGFloat = 240
let windowTabStripMinimumTabWidth: CGFloat = 132
let windowTabStripScrollFadeWidth: CGFloat = 22
let windowTabStripScrollOriginTolerance: CGFloat = 0.5
let windowTabStripGroupDragMinimumDistance: CGFloat = 1
/// Resting tab titles recede further than other secondary text so the active tab reads first.
let windowTabRestingTextOpacity: Double = 0.6
/// Below this width a tab is its icon alone; the title lives in the tooltip.
let windowTabIconOnlyWidth: CGFloat = 72
/// Tabs are floating pills over a transparent bar, so each pill is a capsule
/// of its own height and needs no hairline separator beside it: the gap and
/// the pill's own edge separate it, as in Safari.
func windowTabPillCornerRadius(height: CGFloat) -> CGFloat {
    max(height, 0) / 2
}

/// State wash over a pill's material. The active pill reads first, a hovered
/// one warms up, a resting one is the material alone.
func windowTabPillTintOpacity(isActive: Bool, isHovered: Bool) -> Double {
    if isActive { return GlassToken.fillActive }
    return isHovered ? GlassToken.fillHover : 0
}

/// A resting pill still needs a visible edge against whatever shows through
/// the transparent bar, so its stroke never reaches zero.
func windowTabPillStrokeOpacity(isActive: Bool, isHovered: Bool) -> Double {
    if isActive { return GlassToken.strokeActive }
    return isHovered ? 0.18 : GlassToken.borderOpacity
}
// Must be >= the OS standard window corner radius (26pt on macOS 26, unified system-wide on
// macOS 27), otherwise the border clamps below the real window corners and visibly mismatches
// them. The actual radius comes from the system probe; this only bounds absurd estimates.
let windowTabGroupFrameMaxInnerCornerRadius: CGFloat = 36
let windowTabPillAnimation: Animation = MotionToken.pill

func windowTabStripContentPadding() -> CGFloat {
    windowTabStripContentHorizontalPadding
}

func windowTabStripReservedGroupHandleWidth() -> CGFloat {
    windowTabStripReservedHandleWidth
}

func windowTabStripScrollViewportWidth(stripWidth: CGFloat) -> CGFloat {
    max(
        0,
        stripWidth
            - 16
            - windowTabStripReservedGroupHandleWidth()
            - windowTabStripTrailingGroupDragGutterWidth
            - 18,
    )
}

/// The end of every Tabbed group's bar that holds the focused group's buttons, in place of the
/// drag gutter other bars have; the same on each bar, so tabs line up however focus moves.
let workspaceTabBarControlWidth: CGFloat = 26
let workspaceTabBarControlsWidth: CGFloat = 3 * workspaceTabBarControlWidth

/// The width a Tabbed group's bar gives its tabs, of all the bar's width.
func workspaceTabBarTabsStripWidth(_ barWidth: CGFloat) -> CGFloat {
    max(0, barWidth - (workspaceTabBarControlsWidth - windowTabStripTrailingGroupDragGutterWidth))
}

/// A Tabbed workspace's tabs shrink to an icon before any would scroll out of sight, as a browser's do.
let workspaceTabStripMinimumTabWidth: CGFloat = 40

func windowTabStripTabWidth(stripWidth: CGFloat, count: Int, minimum: CGFloat = windowTabStripMinimumTabWidth) -> CGFloat {
    let count = max(count, 1)
    let availableWidth = windowTabStripScrollViewportWidth(stripWidth: stripWidth)
        - (windowTabStripContentHorizontalPadding * 2)
        - CGFloat(max(count - 1, 0)) * windowTabStripTabSpacing
    return min(
        max(availableWidth / CGFloat(count), minimum),
        windowTabStripPreferredTabWidth
    )
}

func windowTabResolvedScrollFadeWidth(stripWidth: CGFloat) -> CGFloat {
    min(windowTabStripScrollFadeWidth, max(stripWidth / 5, 0))
}

func windowTabLeadingScrollFadeWidth(
    isScrollable: Bool,
    contentMinX: CGFloat,
    stripWidth: CGFloat,
) -> CGFloat {
    let firstTabMinX = contentMinX + windowTabStripContentHorizontalPadding
    guard isScrollable, firstTabMinX < -windowTabStripScrollOriginTolerance else { return 0 }
    return windowTabResolvedScrollFadeWidth(stripWidth: stripWidth)
}

func windowTabTrailingScrollFadeWidth(
    isScrollable: Bool,
    contentMaxX: CGFloat,
    viewportWidth: CGFloat,
    stripWidth: CGFloat,
) -> CGFloat {
    let lastTabMaxX = contentMaxX - windowTabStripContentHorizontalPadding
    guard isScrollable, lastTabMaxX > viewportWidth + windowTabStripScrollOriginTolerance else { return 0 }
    return windowTabResolvedScrollFadeWidth(stripWidth: stripWidth)
}

// MARK: - Tab Strip View (manages reorder drag state for all tabs)

let tabReorderVerticalEscapeThreshold: CGFloat = 18
