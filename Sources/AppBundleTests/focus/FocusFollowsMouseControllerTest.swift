@testable import AppBundle
import AppKit
import Common
import XCTest

@MainActor
final class FocusFollowsMouseControllerTest: XCTestCase {
    func testPointerTargetIsTilesOnlyFloatsOccludeAndNeverFocus() {
        setUpWorkspacesForTests()
        defer { setMonitorsForTests(nil); setUpWorkspacesForTests() }
        let leftRect = Rect(topLeftX: 0, topLeftY: 0, width: 1000, height: 800)
        let rightRect = Rect(topLeftX: 1000, topLeftY: 0, width: 1000, height: 800)
        let left = TestMonitor(monitorAppKitNsScreenScreensId: 1, name: "Left", rect: leftRect, visibleRect: leftRect, isMain: true)
        let right = TestMonitor(monitorAppKitNsScreenScreensId: 2, name: "Right", rect: rightRect, visibleRect: rightRect, isMain: false)
        setMonitorsForTests([left, right])
        let workspace = focus.workspace
        _ = left.setActiveWorkspace(workspace)
        let other = Workspace.get(byName: "right")
        _ = right.setActiveWorkspace(other)
        workspace.rootTilingContainer.layout = .tabGroup
        workspace.rootTilingContainer.lastAppliedLayoutPhysicalRect = leftRect
        let tiled = TestWindow.new(id: 400, parent: workspace.rootTilingContainer)
        tiled.lastAppliedLayoutPhysicalRect = leftRect
        let floating = TestWindow.new(id: 401, parent: workspace)
        floating.recordAuthoritativeActualRect(Rect(topLeftX: 100, topLeftY: 100, width: 300, height: 200))
        let rightWindow = TestWindow.new(id: 402, parent: other.rootTilingContainer)
        other.rootTilingContainer.lastAppliedLayoutPhysicalRect = rightRect
        rightWindow.lastAppliedLayoutPhysicalRect = rightRect
        XCTAssertNil(CGPoint(x: 1100, y: 100).findIn(tree: workspace.rootTilingContainer, virtual: false))
        // A float is an exception, never a target, and it occludes the
        // tile beneath it (ScratchPad and sticky windows are floats).
        XCTAssertNil(pointerFocusCandidate(at: CGPoint(x: 150, y: 150)))
        XCTAssertNil(pointerFocusTarget(at: CGPoint(x: 150, y: 150), frontmostWindowId: floating.windowId))
        // The tile beside the float, and the other display's tile, focus.
        XCTAssertTrue(pointerFocusCandidate(at: CGPoint(x: 600, y: 150)) === tiled)
        XCTAssertTrue(pointerFocusTarget(at: CGPoint(x: 600, y: 150), frontmostWindowId: tiled.windowId) === tiled)
        XCTAssertTrue(pointerFocusCandidate(at: CGPoint(x: 1100, y: 100)) === rightWindow)
        // Unmanaged frontmost (open menu, Dock, another app's float) and
        // a tile from the other display's workspace both block.
        XCTAssertNil(pointerFocusTarget(at: CGPoint(x: 600, y: 150), frontmostWindowId: 999))
        XCTAssertNil(pointerFocusTarget(at: CGPoint(x: 600, y: 150), frontmostWindowId: nil))
        XCTAssertNil(pointerFocusTarget(at: CGPoint(x: 150, y: 150), frontmostWindowId: rightWindow.windowId))
        // Menu bar / Dock territory is outside the visible rect.
        XCTAssertNil(pointerFocusCandidate(at: CGPoint(x: 600, y: 900)))
    }

    func testRepeatedStationaryEventsPreserveTheDwellCandidate() {
        let controller = FocusFollowsMouseController()
        _ = controller.notePointer(windowId: 1, point: .zero, timestamp: 1)
        let original = controller.candidate
        for tick in 1...1_000 {
            _ = controller.notePointer(windowId: 1, point: .zero, timestamp: 1 + Double(tick) / 1_000)
            XCTAssertEqual(controller.candidate, original)
        }
        XCTAssertEqual(controller.isReady(dwell: 0.25, timestamp: 2), 1)
    }

    func testDisablingWinMuxClearsPendingPointerFocusBeforeReenable() async throws {
        setUpWorkspacesForTests()
        let previousEnabled = TrayMenuModel.shared.isEnabled
        defer {
            TrayMenuModel.shared.isEnabled = previousEnabled
            GlobalObserver.cancelFocusFollowsMouse()
        }
        TrayMenuModel.shared.isEnabled = true
        config.labsFocusFollowsMouseEnabled = true
        _ = FocusFollowsMouseController.shared.notePointer(windowId: 1, point: .zero, timestamp: 1)

        let result = try await EnableCommand(args: EnableCmdArgs(rawArgs: ["off"], targetState: .off))
            .run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertFalse(TrayMenuModel.shared.isEnabled)
        XCTAssertNil(FocusFollowsMouseController.shared.candidate)
        TrayMenuModel.shared.isEnabled = true
        XCTAssertNil(FocusFollowsMouseController.shared.isReady(dwell: 0, timestamp: 2))
    }

    func testRequiresPointerToRemainOnTheSameWindowForDwell() {
        let controller = FocusFollowsMouseController()
        XCTAssertNil(controller.notePointer(windowId: 1, point: CGPoint(x: 10, y: 10), timestamp: 1))
        XCTAssertNil(controller.isReady(dwell: 0.5, timestamp: 1.4))
        XCTAssertNil(controller.notePointer(windowId: 1, point: CGPoint(x: 11, y: 10), timestamp: 1.5))
        XCTAssertNil(controller.isReady(dwell: 0.5, timestamp: 1.9))
        XCTAssertEqual(controller.isReady(dwell: 0.5, timestamp: 2.0), 1)
    }

    func testChangingWindowCancelsPreviousCandidate() {
        let controller = FocusFollowsMouseController()
        _ = controller.notePointer(windowId: 1, point: .zero, timestamp: 1)
        _ = controller.notePointer(windowId: 2, point: .zero, timestamp: 1.2)
        XCTAssertNil(controller.isReady(dwell: 0.5, timestamp: 1.6))
        XCTAssertEqual(controller.isReady(dwell: 0.5, timestamp: 1.7), 2)
    }

    func testExplicitCancellationClearsCandidate() {
        let controller = FocusFollowsMouseController()
        _ = controller.notePointer(windowId: 1, point: .zero, timestamp: 1)
        controller.cancel()
        XCTAssertNil(controller.isReady(dwell: 0, timestamp: 2))
    }

    func testDwellIs150msAndOnlyRealMovementArmsIt() {
        XCTAssertEqual(focusFollowsMouseDwellMs, 150)
        XCTAssertTrue(shouldScheduleFocusFollowsMouse(for: .mouseMoved))
        // Scroll, clicks, releases and drags never arm: a menu closing
        // under a stationary pointer must not steal focus.
        for type: NSEvent.EventType in [.scrollWheel, .leftMouseDown, .leftMouseUp,
                                        .rightMouseDown, .leftMouseDragged, .otherMouseDown] {
            XCTAssertFalse(shouldScheduleFocusFollowsMouse(for: type), "\(type)")
        }
    }

    func testStationaryPointerAfterKeyboardSwitchOrWarpNeverSteals() {
        let controller = FocusFollowsMouseController()
        controller.suppress(untilPointerMovesFrom: CGPoint(x: 100, y: 100))
        // Resting, and jitter inside the radius, arm nothing.
        _ = controller.notePointer(windowId: 1, point: CGPoint(x: 100, y: 100), timestamp: 1)
        _ = controller.notePointer(windowId: 1, point: CGPoint(x: 102, y: 101), timestamp: 2)
        XCTAssertNil(controller.candidate)
        XCTAssertNil(controller.isReady(dwell: 0, timestamp: 10))
        // A real move clears suppression and arms normally.
        _ = controller.notePointer(windowId: 1, point: CGPoint(x: 120, y: 100), timestamp: 3)
        XCTAssertFalse(controller.isSuppressed)
        XCTAssertEqual(controller.isReady(dwell: 0.15, timestamp: 3.2), 1)
        // Cancelling a dwell does not clear suppression.
        controller.suppress(untilPointerMovesFrom: CGPoint(x: 120, y: 100))
        controller.cancel()
        XCTAssertTrue(controller.isSuppressed)
    }

    func testEveryGuardExceptionBlocksPointerFocus() {
        var guards = FocusFollowsMouseGuards(labsEnabled: true, appEnabled: true)
        XCTAssertTrue(guards.allowsPointerFocus)
        guards.labsEnabled = false
        XCTAssertFalse(guards.allowsPointerFocus)
        guards.labsEnabled = true
        guards.appEnabled = false
        XCTAssertFalse(guards.allowsPointerFocus)
        guards.appEnabled = true
        // Held buttons, manipulation, Mission Control / Exposé, Mapa,
        // open menus and own surfaces each block on their own.
        for keyPath in [\FocusFollowsMouseGuards.anyMouseButtonDown,
                        \.mouseManipulationActive, \.missionControlActive,
                        \.mapaActive, \.menuOpen, \.ownSurfaceUnderPointer] {
            var blocked = guards
            blocked[keyPath: keyPath] = true
            XCTAssertFalse(blocked.allowsPointerFocus, "\(keyPath)")
        }
    }

    func testOwnSurfacesBlockExceptWashBordersAndVisuals() {
        let frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        let point = CGPoint(x: 100, y: 100)
        func surface(level: Int, ignores: Bool, visible: Bool = true) -> OwnSurface {
            OwnSurface(frame: frame, levelRawValue: level, ignoresMouseEvents: ignores, isVisible: visible)
        }
        // Settings (interactive, normal level), Mapa/HUD/pill (floating,
        // click-through or not) block.
        XCTAssertTrue(ownSurfaceBlocksPointerFocus(atAppKitPoint: point,
                      surfaces: [surface(level: NSWindow.Level.normal.rawValue, ignores: false)]))
        XCTAssertTrue(ownSurfaceBlocksPointerFocus(atAppKitPoint: point,
                      surfaces: [surface(level: NSWindow.Level.floating.rawValue, ignores: true)]))
        XCTAssertTrue(ownSurfaceBlocksPointerFocus(atAppKitPoint: point,
                      surfaces: [surface(level: NSWindow.Level.statusBar.rawValue, ignores: false)]))
        // The inactive-display wash, borders and tab visuals are
        // click-through below floating level and never block.
        XCTAssertFalse(ownSurfaceBlocksPointerFocus(atAppKitPoint: point,
                       surfaces: [surface(level: WinMuxPanelLayer.inactiveDisplayDim.level.rawValue, ignores: true)]))
        XCTAssertFalse(ownSurfaceBlocksPointerFocus(atAppKitPoint: point,
                       surfaces: [surface(level: NSWindow.Level.normal.rawValue, ignores: true)]))
        // Hidden or elsewhere: no block.
        XCTAssertFalse(ownSurfaceBlocksPointerFocus(atAppKitPoint: point,
                       surfaces: [surface(level: NSWindow.Level.floating.rawValue, ignores: true, visible: false)]))
        XCTAssertFalse(ownSurfaceBlocksPointerFocus(atAppKitPoint: CGPoint(x: 900, y: 900),
                       surfaces: [surface(level: NSWindow.Level.floating.rawValue, ignores: true)]))
    }

    func testLabsKeyDefaultsOffLegacyRootInfersExplicitLabsWins() {
        XCTAssertFalse(parseConfig("").config.labsFocusFollowsMouseEnabled)
        XCTAssertTrue(parseConfig("[labs]\nfocus-follows-mouse = true\n").config.labsFocusFollowsMouseEnabled)
        // Existing opt-in via the legacy root key keeps working.
        XCTAssertTrue(parseConfig("focus-follows-mouse = true\n").config.labsFocusFollowsMouseEnabled)
        // Explicit Labs wins both ways over the legacy key.
        XCTAssertFalse(parseConfig("focus-follows-mouse = true\n[labs]\nfocus-follows-mouse = false\n")
            .config.labsFocusFollowsMouseEnabled)
        XCTAssertTrue(parseConfig("focus-follows-mouse = false\n[labs]\nfocus-follows-mouse = true\n")
            .config.labsFocusFollowsMouseEnabled)
        XCTAssertFalse(parseConfig("[labs]\nfocus-follows-mouse = 'yes'\n").errors.isEmpty)
    }
}
