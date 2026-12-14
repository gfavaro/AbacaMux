@testable import AppBundle
import Foundation
import XCTest

final class NativeTabIdentityTest: XCTestCase {
    private func obs(_ id: UInt32, pid: Int32 = 42, frame: Rect? = Rect(topLeftX: 100, topLeftY: 100, width: 800, height: 600),
                     eligible: Bool = true) -> NativeTabWindowObservation {
        NativeTabWindowObservation(windowId: id, pid: pid, frame: frame, isEligibleLogicalTile: eligible)
    }

    func testUnambiguousTabSwitchIsRecognised() {
        let transition = nativeTabTransition(disappeared: [obs(1)], appeared: [obs(2, eligible: false)])
        XCTAssertEqual(transition?.old.windowId, 1)
        XCTAssertEqual(transition?.new.windowId, 2)
    }

    func testSmallFrameDriftStillMatches() {
        let drifted = Rect(topLeftX: 102, topLeftY: 99, width: 804, height: 598)
        XCTAssertNotNil(nativeTabTransition(disappeared: [obs(1)], appeared: [obs(2, frame: drifted, eligible: false)]))
    }

    func testAmbiguousTransitionsAreNeverGuessed() {
        // Two vanished or two appeared: deferred to normal close/open.
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1), obs(3)], appeared: [obs(2, eligible: false)]))
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1)], appeared: [obs(2, eligible: false), obs(3, eligible: false)]))
        XCTAssertNil(nativeTabTransition(disappeared: [], appeared: [obs(2, eligible: false)]))
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1)], appeared: []))
        // Different process: a new window of another app is not a tab.
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1)], appeared: [obs(2, pid: 7, eligible: false)]))
        // Same id reappearing is registration reuse, not a switch.
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1)], appeared: [obs(1, eligible: false)]))
    }

    func testIneligibleOrUnplacedOldWindowIsNotInherited() {
        // Popup/minimized/hidden/unfocused old window: no logical tile to keep.
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1, eligible: false)], appeared: [obs(2, eligible: false)]))
        // Unknown frames cannot prove sameness.
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1, frame: nil)], appeared: [obs(2, eligible: false)]))
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1)], appeared: [obs(2, frame: nil, eligible: false)]))
        // Moved/resized appearing window is a genuinely new placement.
        let elsewhere = Rect(topLeftX: 900, topLeftY: 100, width: 800, height: 600)
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1)], appeared: [obs(2, frame: elsewhere, eligible: false)]))
        let resized = Rect(topLeftX: 100, topLeftY: 100, width: 400, height: 600)
        XCTAssertNil(nativeTabTransition(disappeared: [obs(1)], appeared: [obs(2, frame: resized, eligible: false)]))
    }
}
