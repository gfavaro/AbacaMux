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
let windowTabStripCornerRadius: CGFloat = RadiusToken.section
let windowTabStripInnerCornerRadius: CGFloat = 7
let windowTabStripTabSpacing: CGFloat = 4
let windowTabStripPreferredTabWidth: CGFloat = 240
let windowTabStripMinimumTabWidth: CGFloat = 132
let windowTabStripScrollFadeWidth: CGFloat = 22
let windowTabStripScrollOriginTolerance: CGFloat = 0.5
let windowTabStripGroupDragMinimumDistance: CGFloat = 1
let windowTabGroupFrameStrokeWidth: CGFloat = 0.5
/// Resting tab titles recede further than other secondary text so the active tab reads first.
let windowTabRestingTextOpacity: Double = 0.6
/// Below this width a tab is its icon alone; the title lives in the tooltip.
let windowTabIconOnlyWidth: CGFloat = 72
/// The hover close button that takes the app icon's place, as in Safari and Finder tabs.
let windowTabCloseButtonSize: CGFloat = 18

/// A tab offers its close button on hover, over the icon slot, so neither the
/// title nor the tab's width moves. Icon-only tabs keep the whole tab a focus
/// target — closing one stays in the context menu and VoiceOver actions —
/// and a tab being dragged shows no button under the pointer.
func windowTabShowsCloseButton(tabWidth: CGFloat, isHovered: Bool, isDragging: Bool) -> Bool {
    isHovered && !isDragging && tabWidth >= windowTabIconOnlyWidth
}

/// Safari and Finder draw a hairline between resting tabs and none beside the
/// active or hovered one, whose pill already sets it apart. A folded group's
/// first tab keeps its stronger group line instead.
func windowTabShowsSeparator(
    index: Int,
    isActive: Bool,
    previousIsActive: Bool,
    isHovered: Bool,
    previousIsHovered: Bool,
    isGroupStart: Bool,
) -> Bool {
    index > 0 && !isGroupStart && !isActive && !previousIsActive && !isHovered && !previousIsHovered
}
// Must be >= the OS standard window corner radius (26pt on macOS 26, unified system-wide on
// macOS 27), otherwise the chrome frame's inner cutout clamps below the real window corners
// and visibly mismatches them. The actual radius comes from per-window measurement; this only
// bounds absurd estimates.
let windowTabGroupFrameMaxInnerCornerRadius: CGFloat = 36
let windowTabGroupFrameMaxTopInnerCornerRadius: CGFloat = 40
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
