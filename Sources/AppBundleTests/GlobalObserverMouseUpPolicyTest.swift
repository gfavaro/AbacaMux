import AppKit
import Common
import XCTest
@testable import AppBundle

final class GlobalObserverMouseUpPolicyTest: XCTestCase {
    func testManagedWindowClickDoesNotRequestGlobalRefresh() {
        XCTAssertFalse(shouldRefreshAfterGlobalMouseUp(hitWindowId: 42, managedWindowIds: [42]))
    }

    func testScrollDoesNotScheduleFocusFollowsMouseButMovementDoes() {
        XCTAssertFalse(shouldScheduleFocusFollowsMouse(for: .scrollWheel),
                       "Scroll keeps the FFM dwell untouched; only the hover bar re-arms on it")
        XCTAssertTrue(shouldScheduleFocusFollowsMouse(for: .mouseMoved))
        XCTAssertTrue(shouldScheduleFocusFollowsMouse(for: .leftMouseDragged))
    }

    func testUnknownOrUnmanagedHitKeepsRefreshFallback() {
        XCTAssertTrue(shouldRefreshAfterGlobalMouseUp(hitWindowId: nil, managedWindowIds: [42]))
        XCTAssertTrue(shouldRefreshAfterGlobalMouseUp(hitWindowId: 99, managedWindowIds: [42]))
    }

    func testAXGeometryRefreshAlwaysRunsLayoutToCorrectNativeFrameDrift() {
        XCTAssertTrue(shouldRunWorkspaceLayoutAfterRefresh(
            event: .ax(kAXMovedNotification as String), layoutStateChanged: false))
        XCTAssertTrue(shouldRunWorkspaceLayoutAfterRefresh(
            event: .ax(kAXResizedNotification as String), layoutStateChanged: false))
    }

    @MainActor
    func testAXDestructionRequiresLayoutEvenWhenTheTileWasAlreadyRemoved() {
        let destroyed = RefreshSessionEvent.ax(kAXUIElementDestroyedNotification as String)
        let created = RefreshSessionEvent.ax(kAXWindowCreatedNotification as String)
        XCTAssertTrue(shouldRunWorkspaceLayoutAfterRefresh(event: destroyed, layoutStateChanged: false))
        XCTAssertEqual(RefreshCoordinator.merge(destroyed, created).description, destroyed.description)
    }

    func testOtherAXRefreshSkipsLayoutOnlyWhenLayoutStateIsUnchanged() {
        XCTAssertFalse(shouldRunWorkspaceLayoutAfterRefresh(
            event: .ax(kAXFocusedWindowChangedNotification as String), layoutStateChanged: false))
        XCTAssertTrue(shouldRunWorkspaceLayoutAfterRefresh(
            event: .ax(kAXFocusedWindowChangedNotification as String), layoutStateChanged: true))
        XCTAssertTrue(shouldRunWorkspaceLayoutAfterRefresh(event: .onModeChanged, layoutStateChanged: false))
    }
}
