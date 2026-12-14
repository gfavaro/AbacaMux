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
let windowTabStripReservedHandleWidth: CGFloat = 20
let windowTabStripTrailingGroupDragGutterWidth: CGFloat = 22
let windowTabStripTabSpacing: CGFloat = 3
/// Compact chrome for mouse and keyboard, not touch: a resting tab caps
/// well under the old 240, and the active tab alone gets the roomier cap
/// so its title breathes without every pill paying for it.
let windowTabStripPreferredTabWidth: CGFloat = 184
let windowTabStripActivePreferredTabWidth: CGFloat = 248
let windowTabStripMinimumTabWidth: CGFloat = 112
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

/// Pill height inside a bar of `stripHeight`: 5pt of breathing above and
/// below at ordinary heights, capped at 22 so a tall configured bar does
/// not inflate the pill back to touch size, floored at 18 — a sane mouse
/// target that still fits the 12pt title and 14pt icon — so the 24pt
/// minimum bar keeps 3pt of breathing. The group buttons and handle use
/// the same height, so the whole row reads as one line of chrome.
func windowTabPillHeight(stripHeight: CGFloat) -> CGFloat {
    min(max(stripHeight - 10, 18), 22)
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
let workspaceTabBarControlWidth: CGFloat = 22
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

/// Per-tab widths: resting tabs cap at the compact preferred width, the
/// active tab at the roomier cap. With room to spare the caps hold and the
/// leftover stays empty; as the bar tightens the active tab keeps a bonus
/// that fades with the slack above the minimum, so a squeezed bar returns
/// to near-equal tabs instead of starving the resting ones. Below the
/// minimum every tab sits at the minimum and the strip scrolls, as before.
func windowTabStripTabWidths(
    stripWidth: CGFloat,
    isActive: [Bool],
    minimum: CGFloat = windowTabStripMinimumTabWidth,
) -> [CGFloat] {
    let count = max(isActive.count, 1)
    let availableWidth = windowTabStripScrollViewportWidth(stripWidth: stripWidth)
        - (windowTabStripContentHorizontalPadding * 2)
        - CGFloat(max(count - 1, 0)) * windowTabStripTabSpacing
    guard isActive.count > 1 else {
        return [min(max(availableWidth, minimum), windowTabStripActivePreferredTabWidth)]
    }
    guard availableWidth > CGFloat(count) * minimum else {
        return Array(repeating: minimum, count: count)
    }
    let base = availableWidth / CGFloat(count)
    if base >= windowTabStripPreferredTabWidth {
        let activeWidth = min(
            windowTabStripActivePreferredTabWidth,
            availableWidth - CGFloat(count - 1) * windowTabStripPreferredTabWidth,
        )
        return isActive.map { $0 ? activeWidth : windowTabStripPreferredTabWidth }
    }
    let bonus = min(48, max(0, base - minimum) / 2)
    let restingWidth = base - bonus / CGFloat(count - 1)
    return isActive.map { $0 ? base + bonus : restingWidth }
}

/// Where a dragged tab lands: the insertion index whose slot the dragged
/// tab's centre has crossed, over the original (variable-width) layout.
func windowTabReorderTargetIndex(
    widths: [CGFloat],
    sourceIndex: Int,
    translationX: CGFloat,
    spacing: CGFloat = windowTabStripTabSpacing,
) -> Int {
    guard widths.indices.contains(sourceIndex) else { return sourceIndex }
    var starts: [CGFloat] = []
    var x: CGFloat = 0
    for width in widths {
        starts.append(x)
        x += width + spacing
    }
    let draggedCentre = starts[sourceIndex] + widths[sourceIndex] / 2 + translationX
    var target = 0
    for (index, width) in widths.enumerated() where index != sourceIndex {
        if starts[index] + width / 2 < draggedCentre { target += 1 }
    }
    return min(max(target, 0), widths.count - 1)
}

/// Signed distance from one tab slot's start to another's, over the
/// original layout: how far a settled tab travels to its new slot.
func windowTabSlotOffset(
    widths: [CGFloat],
    sourceIndex: Int,
    targetIndex: Int,
    spacing: CGFloat = windowTabStripTabSpacing,
) -> CGFloat {
    guard widths.indices.contains(sourceIndex), widths.indices.contains(targetIndex),
          sourceIndex != targetIndex
    else { return 0 }
    if sourceIndex < targetIndex {
        return widths[sourceIndex ..< targetIndex].reduce(0) { $0 + $1 + spacing }
    }
    return -widths[targetIndex ..< sourceIndex].reduce(0) { $0 + $1 + spacing }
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
