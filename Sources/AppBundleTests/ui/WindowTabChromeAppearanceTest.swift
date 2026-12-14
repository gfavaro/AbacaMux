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

    func testCompactPillHeightCapsAndFloors() {
        // Default bar 30 -> 20pt pill; a tall configured bar no longer
        // inflates the pill past 22, and the 24pt floor bar keeps an 18pt
        // mouse target.
        XCTAssertEqual(windowTabPillHeight(stripHeight: 30), 20)
        XCTAssertEqual(windowTabPillHeight(stripHeight: 28), 18)
        XCTAssertEqual(windowTabPillHeight(stripHeight: 24), 18)
        XCTAssertEqual(windowTabPillHeight(stripHeight: 36), 22)
        XCTAssertEqual(windowTabPillHeight(stripHeight: 60), 22)
    }

    func testCompactTabWidthsCapRestingAndGiveActiveRoom() {
        // Room to spare: resting tabs cap at 184, the active at 248.
        XCTAssertEqual(
            windowTabStripTabWidths(stripWidth: 1200, isActive: [true, false, false]),
            [248, 184, 184])
        // Tightening: leftover above the resting cap goes to the active tab.
        XCTAssertEqual(
            windowTabStripTabWidths(stripWidth: 700, isActive: [false, true, false]),
            [184, 244, 184])
        // Squeezed: the active bonus fades with the slack, tabs near-equal.
        let squeezed = windowTabStripTabWidths(stripWidth: 560, isActive: [true, false, false])
        XCTAssertEqual(squeezed[0], 180, accuracy: 0.001)
        XCTAssertEqual(squeezed[1], 146, accuracy: 0.001)
        XCTAssertEqual(squeezed[2], 146, accuracy: 0.001)
        // Below the minimum every tab sits at the minimum and scrolls.
        XCTAssertEqual(
            windowTabStripTabWidths(stripWidth: 420, isActive: [true, false, false]),
            [112, 112, 112])
        // A lone tab is the active one and gets the roomier cap.
        XCTAssertEqual(windowTabStripTabWidths(stripWidth: 1200, isActive: [true]), [248])
    }

    func testVariableWidthReorderGeometry() {
        let widths: [CGFloat] = [248, 184, 184]
        // Centres at 124, 343, 530: crossing a centre moves the slot.
        XCTAssertEqual(windowTabReorderTargetIndex(widths: widths, sourceIndex: 0, translationX: 218), 0)
        XCTAssertEqual(windowTabReorderTargetIndex(widths: widths, sourceIndex: 0, translationX: 220), 1)
        XCTAssertEqual(windowTabReorderTargetIndex(widths: widths, sourceIndex: 2, translationX: -200), 1)
        XCTAssertEqual(windowTabReorderTargetIndex(widths: widths, sourceIndex: 2, translationX: -420), 0)
        XCTAssertEqual(windowTabSlotOffset(widths: widths, sourceIndex: 0, targetIndex: 2), 438)
        XCTAssertEqual(windowTabSlotOffset(widths: widths, sourceIndex: 2, targetIndex: 0), -438)
        XCTAssertEqual(windowTabSlotOffset(widths: widths, sourceIndex: 0, targetIndex: 1), 251)
        XCTAssertEqual(windowTabSlotOffset(widths: widths, sourceIndex: 1, targetIndex: 1), 0)
    }

    func testTabAccessibilityValueAnnouncesPositionAndSelection() {
        XCTAssertEqual(tabAccessibilityValue(index: 0, count: 1, isActive: true), "Tab 1 of 1, selected")
        XCTAssertEqual(tabAccessibilityValue(index: 1, count: 5, isActive: false), "Tab 2 of 5")
        XCTAssertEqual(tabAccessibilityValue(index: 4, count: 5, isActive: true), "Tab 5 of 5, selected")
    }
}
