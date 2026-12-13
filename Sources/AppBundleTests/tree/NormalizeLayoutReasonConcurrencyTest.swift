@testable import AppBundle
import XCTest

/// normalizeLayoutReason reads native state for every workspace up front, so
/// a slow app in an early workspace cannot delay reads for later workspaces,
/// while mutations still run in workspace/window order (ADR-019).
@MainActor
final class NormalizeLayoutReasonConcurrencyTest: WorkspaceTestCase {
    func testSlowWindowInFirstWorkspaceDoesNotDelayReadsForLaterWorkspaces() async throws {
        let slow = TestWindow.new(id: 8201, parent: focus.workspace.rootTilingContainer)
        let laterWorkspace = Workspace.get(byName: "concurrent-normalize-later")
        let fast = TestWindow.new(id: 8202, parent: laterWorkspace.rootTilingContainer)

        // The slow read only finishes once the fast read has run. Under the
        // old per-workspace barrier this deadlocked until the bounded wait
        // below expired, because the later workspace's reads never started.
        var released = false
        var fastReadRan = false
        slow.nativeStateReader = {
            for _ in 0..<500 where !released {
                try await Task.sleep(for: .milliseconds(10))
            }
            return (fullscreen: false, minimized: false)
        }
        fast.nativeStateReader = {
            fastReadRan = true
            released = true
            return (fullscreen: true, minimized: false)
        }

        try await normalizeLayoutReason()

        XCTAssertTrue(fastReadRan)
        XCTAssertTrue(released, "the later workspace's read must run while the first workspace's read is pending")
        XCTAssertTrue(slow.parent is TilingContainer, "the slow window stays tiled")
        XCTAssertTrue(fast.parent is MacosFullscreenWindowsContainer,
                      "the fast window's fullscreen transition is still applied")
        // No window is duplicated or lost by the concurrent pass.
        let tiledIds = Workspace.all.flatMap { $0.allLeafWindowsRecursive }.map(\.windowId)
        XCTAssertEqual(tiledIds.filter { $0 == slow.windowId }.count, 1)
        XCTAssertEqual(Set(tiledIds).count, tiledIds.count, "no duplicate window nodes")
    }

    func testUnansweredWindowDoesNotBlockOtherWorkspaces() async throws {
        let unanswered = TestWindow.new(id: 8203, parent: focus.workspace.rootTilingContainer)
        let laterWorkspace = Workspace.get(byName: "concurrent-normalize-unanswered")
        let healthy = TestWindow.new(id: 8204, parent: laterWorkspace.rootTilingContainer)
        // nil is how an app that does not answer reports: unknown, not a
        // state change. Its window must be left exactly where it was.
        unanswered.nativeStateReader = { nil }
        healthy.nativeIsMacosMinimized = true

        try await normalizeLayoutReason()

        XCTAssertTrue(unanswered.parent is TilingContainer)
        XCTAssertTrue(healthy.parent is MacosMinimizedWindowsContainer,
                      "the healthy app's minimized transition is applied in the same pass")
    }
}
