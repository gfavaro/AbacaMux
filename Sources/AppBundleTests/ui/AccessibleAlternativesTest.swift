@testable import AppBundle
import XCTest

@MainActor
final class AccessibleAlternativesTest: XCTestCase {
    func testTabMoveTargetStopsAtStripEnds() {
        let tabs = [1, 2, 3].map(makeTab)

        XCTAssertNil(windowTabStripMoveTargetIndex(1, by: -1, in: tabs))
        XCTAssertEqual(windowTabStripMoveTargetIndex(1, by: 1, in: tabs), 1)
        XCTAssertEqual(windowTabStripMoveTargetIndex(2, by: -1, in: tabs), 0)
        XCTAssertEqual(windowTabStripMoveTargetIndex(2, by: 1, in: tabs), 2)
        XCTAssertNil(windowTabStripMoveTargetIndex(3, by: 1, in: tabs))
    }

    func testTabMoveTargetIgnoresUnknownAndSingleTabs() {
        XCTAssertNil(windowTabStripMoveTargetIndex(9, by: 1, in: [1, 2].map(makeTab)))
        XCTAssertNil(windowTabStripMoveTargetIndex(1, by: -1, in: [makeTab(1)]))
        XCTAssertNil(windowTabStripMoveTargetIndex(1, by: 1, in: [makeTab(1)]))
    }

}

private func makeTab(_ windowId: UInt32) -> WindowTabItemViewModel {
    WindowTabItemViewModel(
        windowId: windowId, workspaceName: "tabs", appName: "App", appBundleId: nil,
        appBundlePath: nil, title: "Window \(windowId)", isActive: windowId == 1,
    )
}
