@testable import AppBundle
import Foundation
import XCTest

@MainActor
final class WorkspaceTransitionTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testLastWindowClosureIgnoresTemporaryPromotionOfHiddenDocument() {
        let empty = Workspace.get(byName: "1")
        let hidden = Workspace.get(byName: "2")
        let document = TestWindow.new(id: 91001, parent: hidden.rootTilingContainer)
        _ = empty.focusWorkspace()
        let now = Date(timeIntervalSince1970: 100)
        holdFocusAfterLastWindowClosure(on: empty, appPid: document.app.pid, now: now)

        updateFocusCache(document, now: now.addingTimeInterval(0.1))
        XCTAssertTrue(focus.workspace === empty)
        XCTAssertNil(focus.windowOrNil)
        XCTAssertFalse(hidden.isVisible)

        updateFocusCache(document, now: now.addingTimeInterval(0.3))
        XCTAssertEqual(runtime.modelInvariantViolations(), [])
        XCTAssertTrue(focus.workspace === hidden, "Normal native focus resumes after the closure settles")
        XCTAssertTrue(focus.windowOrNil === document)
        XCTAssertEqual(runtime.modelInvariantViolations(), [])
    }

    func testEmptiedWorkspaceStaysFocusedIgnoringLaterPromotion() {
        let empty = Workspace.get(byName: "1")
        let hidden = Workspace.get(byName: "2")
        let document = TestWindow.new(id: 91003, parent: hidden.rootTilingContainer)
        _ = empty.focusWorkspace()
        empty.markAsEmptiedByClosure()
        let now = Date(timeIntervalSince1970: 100)
        holdFocusAfterLastWindowClosure(on: empty, appPid: document.app.pid, now: now)

        // Long past the old 0.25s hold: promotion still may not steal
        // the emptied workspace the user is standing in.
        updateFocusCache(document, now: now.addingTimeInterval(60))
        XCTAssertTrue(focus.workspace === empty)
        XCTAssertNil(focus.windowOrNil)
        XCTAssertFalse(hidden.isVisible)
        Workspace.reconcileWorkspaceState()
        XCTAssertTrue(Workspace.existing(byName: "1") === empty)
        XCTAssertTrue(focus.workspace === empty)
    }

    func testEmptiedWorkspaceGracePrunesAfterLeavingAndExpiry() {
        let occupied = Workspace.get(byName: "1")
        _ = TestWindow.new(id: 91004, parent: occupied.rootTilingContainer)
        let emptied = Workspace.get(byName: "2")
        _ = emptied.focusWorkspace()
        emptied.markAsEmptiedByClosure()
        Workspace.reconcileWorkspaceState()
        XCTAssertTrue(Workspace.existing(byName: "2") === emptied, "focused emptied workspace survives")

        _ = occupied.focusWorkspace()
        let left = Date(timeIntervalSince1970: 1_000)
        pruneEmptyWorkspaces(now: left)
        XCTAssertTrue(Workspace.existing(byName: "2") === emptied, "grace keeps it right after leaving")
        pruneEmptyWorkspaces(now: left.addingTimeInterval(emptiedWorkspaceGrace - 1))
        XCTAssertTrue(Workspace.existing(byName: "2") === emptied)
        pruneEmptyWorkspaces(now: left.addingTimeInterval(emptiedWorkspaceGrace + 1))
        XCTAssertNil(Workspace.existing(byName: "2"), "expired grace prunes it")
    }

    func testEmptiedWorkspaceReturningCancelsGraceAndWindowJoinMakesOrdinary() {
        let occupied = Workspace.get(byName: "1")
        _ = TestWindow.new(id: 91005, parent: occupied.rootTilingContainer)
        let emptied = Workspace.get(byName: "2")
        _ = emptied.focusWorkspace()
        emptied.markAsEmptiedByClosure()
        _ = occupied.focusWorkspace()
        let left = Date(timeIntervalSince1970: 2_000)
        pruneEmptyWorkspaces(now: left)
        XCTAssertNotNil(emptied.emptyGraceExpiresAt)

        _ = emptied.focusWorkspace()
        pruneEmptyWorkspaces(now: left.addingTimeInterval(emptiedWorkspaceGrace + 100))
        XCTAssertTrue(Workspace.existing(byName: "2") === emptied, "returning cancels the grace")
        XCTAssertNil(emptied.emptyGraceExpiresAt)

        _ = TestWindow.new(id: 91006, parent: emptied.rootTilingContainer)
        emptied.refreshEmptyLifecycle()
        XCTAssertEqual(emptied.lifecycle, .durable)
    }

    func testExplicitDeleteOfEmptiedWorkspaceIsImmediate() throws {
        let occupied = Workspace.get(byName: "1")
        _ = TestWindow.new(id: 91007, parent: occupied.rootTilingContainer)
        let emptied = Workspace.get(byName: "2")
        _ = emptied.focusWorkspace()
        emptied.markAsEmptiedByClosure()

        try deleteWorkspace(emptied)
        XCTAssertNil(Workspace.existing(byName: "2"))
    }

    func testExplicitWorkspaceChangeEndsLastWindowClosureHold() {
        let empty = Workspace.get(byName: "1")
        let destination = Workspace.get(byName: "2")
        let document = TestWindow.new(id: 91002, parent: destination.rootTilingContainer)
        _ = empty.focusWorkspace()
        let now = Date(timeIntervalSince1970: 100)
        holdFocusAfterLastWindowClosure(on: empty, appPid: document.app.pid, now: now)

        _ = destination.focusWorkspace()
        updateFocusCache(document, now: now.addingTimeInterval(0.1))
        XCTAssertTrue(focus.workspace === destination)
        XCTAssertTrue(focus.windowOrNil === document)
        XCTAssertEqual(runtime.modelInvariantViolations(), [])
    }
}
