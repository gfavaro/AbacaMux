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

    func testFloatingPillIsACapsuleWithStateTintAndVisibleRestingEdge() {
        XCTAssertEqual(windowTabPillCornerRadius(height: 26), 13)
        XCTAssertEqual(windowTabPillCornerRadius(height: 0), 0)
        // Active reads first, hover warms up, resting is the material alone.
        XCTAssertGreaterThan(windowTabPillTintOpacity(isActive: true, isHovered: false),
                             windowTabPillTintOpacity(isActive: false, isHovered: true))
        XCTAssertGreaterThan(windowTabPillTintOpacity(isActive: false, isHovered: true),
                             windowTabPillTintOpacity(isActive: false, isHovered: false))
        XCTAssertEqual(windowTabPillTintOpacity(isActive: false, isHovered: false), 0)
        // Over the transparent bar a resting pill keeps a visible edge.
        XCTAssertGreaterThan(windowTabPillStrokeOpacity(isActive: false, isHovered: false), 0)
        XCTAssertGreaterThan(windowTabPillStrokeOpacity(isActive: true, isHovered: false),
                             windowTabPillStrokeOpacity(isActive: false, isHovered: true))
        XCTAssertGreaterThan(windowTabPillStrokeOpacity(isActive: false, isHovered: true),
                             windowTabPillStrokeOpacity(isActive: false, isHovered: false))
    }

    func testTabAccessibilityValueAnnouncesPositionAndSelection() {
        XCTAssertEqual(tabAccessibilityValue(index: 0, count: 1, isActive: true), "Tab 1 of 1, selected")
        XCTAssertEqual(tabAccessibilityValue(index: 1, count: 5, isActive: false), "Tab 2 of 5")
        XCTAssertEqual(tabAccessibilityValue(index: 4, count: 5, isActive: true), "Tab 5 of 5, selected")
    }
}
