import AppKit

struct WindowTabStripLayoutContext {
    let strip: WindowTabStripViewModel
    let width: CGFloat
    /// Per-tab widths in strip order: the active tab is roomier than the
    /// resting ones (see windowTabStripTabWidths). Computed once, since
    /// every tab, offset and drag event reads them.
    let tabWidths: [CGFloat]

    init(strip: WindowTabStripViewModel, width: CGFloat) {
        self.strip = strip
        self.width = width
        tabWidths = windowTabStripTabWidths(
            stripWidth: strip.isWorkspaceTabs ? workspaceTabBarTabsStripWidth(width) : width,
            isActive: strip.tabs.map(\.isActive),
            minimum: strip.isWorkspaceTabs ? workspaceTabStripMinimumTabWidth : windowTabStripMinimumTabWidth)
    }

    var tabOrder: [UInt32] {
        strip.tabs.map(\.windowId)
    }

    var tabIndicesById: [UInt32: Int] {
        Dictionary(uniqueKeysWithValues: strip.tabs.enumerated().map { ($0.element.windowId, $0.offset) })
    }

    func tabWidth(at index: Int) -> CGFloat {
        tabWidths.indices.contains(index) ? tabWidths[index] : windowTabStripPreferredTabWidth
    }

    /// The slot a tab arriving from elsewhere opens: a resting tab's width
    /// at this bar's current density.
    var incomingTabWidth: CGFloat {
        let widths = tabWidths
        let resting = strip.tabs.enumerated().first { !$0.element.isActive }?.offset
        return resting.map { widths[$0] } ?? widths.first ?? windowTabStripPreferredTabWidth
    }

    var scrollViewportWidth: CGFloat {
        windowTabStripScrollViewportWidth(stripWidth: strip.isWorkspaceTabs ? workspaceTabBarTabsStripWidth(width) : width)
    }

    var scrollContentWidth: CGFloat {
        tabWidths.reduce(0, +)
            + CGFloat(max(strip.tabs.count - 1, 0)) * windowTabStripTabSpacing
            + windowTabStripContentHorizontalPadding * 2
    }

    var scrollCoordinateSpaceName: String {
        "window-tab-strip-scroll-\(strip.id.hashValue)"
    }


    func trailingFadeWidth(contentMinX: CGFloat) -> CGFloat {
        windowTabTrailingScrollFadeWidth(
            isScrollable: shouldFadeTabScroll,
            contentMaxX: contentMinX + scrollContentWidth,
            viewportWidth: scrollViewportWidth,
            stripWidth: width,
        )
    }

    func leadingFadeWidth(contentMinX: CGFloat) -> CGFloat {
        windowTabLeadingScrollFadeWidth(
            isScrollable: shouldFadeTabScroll,
            contentMinX: contentMinX,
            stripWidth: width,
        )
    }

    private var shouldFadeTabScroll: Bool {
        scrollContentWidth > scrollViewportWidth + 1
    }
}
