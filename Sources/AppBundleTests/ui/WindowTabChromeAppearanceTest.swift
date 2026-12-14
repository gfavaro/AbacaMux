@testable import AppBundle
import AppKit
import XCTest

@MainActor
final class WindowTabChromeAppearanceTest: XCTestCase {
    func testSidebarColorAndTintChangesInvalidateCachedChrome() {
        let previous = config
        defer { config = previous }
        let owner = NSObject()
        let strip = WindowTabStripViewModel(id: ObjectIdentifier(owner), workspaceName: "tabs",
            frame: CGRect(x: 0, y: 0, width: 300, height: 28),
            groupFrame: CGRect(x: 0, y: 0, width: 300, height: 208),
            activeWindowId: 1, activeWindowCornerRadius: 12, tabs: [], occludingFloatingWindowFrames: [])
        let initial = WindowTabGroupChromeContent(strip: strip)
        config.appearance = .dark
        XCTAssertNotEqual(initial, WindowTabGroupChromeContent(strip: strip))
        config.appearance = previous.appearance
        config.legacySidebar.solidChromeCustomColor = "#123456"
        let custom = WindowTabGroupChromeContent(strip: strip)
        XCTAssertNotEqual(initial, custom)
        config.legacySidebar.frostedTint = .cyan
        XCTAssertNotEqual(custom, WindowTabGroupChromeContent(strip: strip))
    }

    func testCloseButtonShowsOnHoverOverTheIconSlotOnly() {
        // Hovered, room for a title: the \u{00d7} takes the icon's place.
        XCTAssertTrue(windowTabShowsCloseButton(tabWidth: 240, isHovered: true, isDragging: false))
        XCTAssertTrue(windowTabShowsCloseButton(tabWidth: windowTabIconOnlyWidth, isHovered: true, isDragging: false))
        // Not hovered, icon-only, or mid-drag: no button under the pointer.
        XCTAssertFalse(windowTabShowsCloseButton(tabWidth: 240, isHovered: false, isDragging: false))
        XCTAssertFalse(windowTabShowsCloseButton(tabWidth: 40, isHovered: true, isDragging: false))
        XCTAssertFalse(windowTabShowsCloseButton(tabWidth: 240, isHovered: true, isDragging: true))
    }

    func testSeparatorSitsOnlyBetweenRestingTabs() {
        func separator(index: Int = 1, active: Bool = false, prevActive: Bool = false,
                       hovered: Bool = false, prevHovered: Bool = false, groupStart: Bool = false) -> Bool {
            windowTabShowsSeparator(index: index, isActive: active, previousIsActive: prevActive,
                                    isHovered: hovered, previousIsHovered: prevHovered, isGroupStart: groupStart)
        }
        XCTAssertTrue(separator())
        XCTAssertFalse(separator(index: 0))
        XCTAssertFalse(separator(active: true))
        XCTAssertFalse(separator(prevActive: true))
        XCTAssertFalse(separator(hovered: true))
        XCTAssertFalse(separator(prevHovered: true))
        XCTAssertFalse(separator(groupStart: true))
    }

    func testTabAccessibilityValueAnnouncesPositionAndSelection() {
        XCTAssertEqual(tabAccessibilityValue(index: 0, count: 1, isActive: true), "Tab 1 of 1, selected")
        XCTAssertEqual(tabAccessibilityValue(index: 1, count: 5, isActive: false), "Tab 2 of 5")
        XCTAssertEqual(tabAccessibilityValue(index: 4, count: 5, isActive: true), "Tab 5 of 5, selected")
    }
}
