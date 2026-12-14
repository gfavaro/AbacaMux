@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor
final class InactiveDisplayDimTest: XCTestCase {
    private func monitor(id: Int, x: CGFloat) -> TestMonitor {
        let rect = Rect(topLeftX: x, topLeftY: 0, width: 1000, height: 800)
        return TestMonitor(monitorAppKitNsScreenScreensId: id, name: "M\(id)",
                           rect: rect, visibleRect: rect, isMain: id == 1)
    }

    func testWashesEveryDisplayExceptTheFocusedOne() {
        let left = monitor(id: 1, x: 0), right = monitor(id: 2, x: 1000), third = monitor(id: 3, x: 2000)
        XCTAssertEqual(
            InactiveDisplayDim.dimmedRects(enabled: true, appEnabled: true,
                                           monitors: [left, right, third], focusedMonitor: right),
            [left.rect, third.rect])
        XCTAssertEqual(
            InactiveDisplayDim.dimmedRects(enabled: true, appEnabled: true,
                                           monitors: [left, right], focusedMonitor: left),
            [right.rect])
    }

    func testOffSingleDisplayAndUnknownFocusWashNothing() {
        let left = monitor(id: 1, x: 0), right = monitor(id: 2, x: 1000)
        // Labs off (the default) and app disabled: no wash, no panel.
        XCTAssertEqual(InactiveDisplayDim.dimmedRects(enabled: false, appEnabled: true,
                                                      monitors: [left, right], focusedMonitor: left), [])
        XCTAssertEqual(InactiveDisplayDim.dimmedRects(enabled: true, appEnabled: false,
                                                      monitors: [left, right], focusedMonitor: left), [])
        // One display is always the active one.
        XCTAssertEqual(InactiveDisplayDim.dimmedRects(enabled: true, appEnabled: true,
                                                      monitors: [left], focusedMonitor: left), [])
        // Focus resolving off the connected set must never wash everything.
        XCTAssertEqual(InactiveDisplayDim.dimmedRects(enabled: true, appEnabled: true,
                                                      monitors: [left, right], focusedMonitor: nil), [])
        XCTAssertEqual(InactiveDisplayDim.dimmedRects(enabled: true, appEnabled: true,
                                                      monitors: [left, right],
                                                      focusedMonitor: monitor(id: 9, x: 9000)), [])
    }

    func testLayerSitsAboveWindowsBelowChromeMenuBarAndDock() {
        let level = WinMuxPanelLayer.inactiveDisplayDim.level.rawValue
        XCTAssertGreaterThan(level, NSWindow.Level.normal.rawValue)
        XCTAssertLessThan(level, NSWindow.Level.floating.rawValue)
        XCTAssertLessThan(level, NSWindow.Level.statusBar.rawValue)
        XCTAssertLessThan(level, NSWindow.Level.mainMenu.rawValue)
    }

    func testConfigDefaultsOffAndParsesExplicitOptIn() {
        XCTAssertFalse(Config().labs.dimInactiveDisplays)
        let (parsed, errors) = parseConfig("[labs]\ndim-inactive-displays = true\n")
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        XCTAssertTrue(parsed.labs.dimInactiveDisplays)
        XCTAssertFalse(parseConfig("[labs]\ndim-inactive-displays = 'yes'\n").errors.isEmpty)
        // Unknown Labs keys still fail, so a typo cannot silently no-op.
        XCTAssertFalse(parseConfig("[labs]\ndim-inactive-display = true\n").errors.isEmpty)
    }
}
