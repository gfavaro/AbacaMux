@testable import AppBundle
import XCTest

@MainActor
private final class DockSwipeReceiverSpy: DockSwipeReceiver {
    var mayStart = DockSwipeStart.started
    var start = DockSwipeStart.started
    var began: [Bool] = []
    var progress: [Double] = []
    var ended: [Bool] = []

    func dockSwipeMayStart() -> DockSwipeStart { mayStart }
    func dockSwipeBegan(positive: Bool, progress: Double, timestamp: Double) -> DockSwipeStart {
        began.append(positive)
        return start
    }
    func dockSwipeChanged(_ progress: Double, timestamp: Double) { self.progress.append(progress) }
    func dockSwipeEnded(commit: Bool, progress: Double, velocity: Double, timestamp: Double) { ended.append(commit) }
}

@MainActor
final class DockSwipeTrackerTest: XCTestCase {
    private var tracker = DockSwipeTracker(dockNeedsEnd: true)
    private var receiver = DockSwipeReceiverSpy()

    private func send(_ phase: DockSwipeTracker.Phase, _ progress: Double = 0, velocity: Double = 0,
                      at time: Double) -> DockSwipeTracker.Verdict {
        tracker.receive(phase: phase.rawValue, progress: progress, endVelocity: velocity, timestamp: time, to: receiver)
    }

    func testASwipeAbacaMuxCanTakeIsKeptFromTheDockAndFollowsMacOSProgress() {
        XCTAssertEqual(send(.began, at: 0), .hold)
        XCTAssertEqual(send(.changed, 0.02, at: 0.01), .hold, "Touchdown wobble does not choose a direction")
        XCTAssertEqual(send(.changed, -0.1, at: 0.02), .swallow)
        XCTAssertEqual(receiver.began, [false], "Negative progress is reported as such")
        XCTAssertTrue(tracker.ownsGesture)
        XCTAssertEqual(send(.changed, -0.4, at: 0.1), .swallow)
        XCTAssertEqual(send(.changed, -0.7, at: 0.2), .swallow)
        XCTAssertEqual(receiver.progress, [0.4, 0.7])
        XCTAssertEqual(send(.ended, -0.7, at: 0.21), .passWithoutMotion, "macOS 27's Dock still sees the gesture close")
        XCTAssertEqual(receiver.ended, [true])
        XCTAssertFalse(tracker.ownsGesture)
        XCTAssertEqual(tracker.summary.outcome, "completed")
    }

    func testOlderMacOSNeverSeesTheEnd() {
        tracker = DockSwipeTracker(dockNeedsEnd: false)
        _ = send(.began, at: 0)
        _ = send(.changed, 0.3, at: 0.05)
        XCTAssertEqual(send(.ended, 0.3, at: 0.06), .swallow)
    }

    func testTakingTheSwipeBackCancelsIt() {
        _ = send(.began, at: 0)
        _ = send(.changed, 0.3, at: 0.05)
        _ = send(.changed, 0.6, at: 0.15)
        _ = send(.changed, 0.2, at: 0.3)
        _ = send(.changed, -0.1, at: 0.4)
        XCTAssertEqual(receiver.progress.last, 0, "Crossing back past the start never previews the other way")
        _ = send(.ended, -0.1, at: 0.41)
        XCTAssertEqual(receiver.ended, [false])
    }

    func testAQuickFlickSwitchesAndASlowShortSwipeDoesNot() {
        _ = send(.began, at: 0)
        _ = send(.changed, 0.06, at: 0.01)
        _ = send(.changed, 0.12, at: 0.03)
        _ = send(.changed, 0.2, at: 0.05)
        _ = send(.ended, 0.2, at: 0.06)
        XCTAssertEqual(receiver.ended, [true])

        _ = send(.began, at: 1)
        _ = send(.changed, 0.06, at: 1.1)
        _ = send(.changed, 0.2, at: 1.5)
        _ = send(.ended, 0.2, at: 1.51)
        XCTAssertEqual(receiver.ended, [true, false])

        _ = send(.began, at: 2)
        _ = send(.changed, 0.06, at: 2.01)
        _ = send(.changed, 0.3, at: 2.05)
        _ = send(.ended, 0.3, at: 2.5)
        XCTAssertEqual(receiver.ended, [true, false, false], "Fingers that rested before lifting are not a flick")
    }

    func testMacOSReleaseVelocityDecidesFlicksBothWays() {
        _ = send(.began, at: 0)
        _ = send(.changed, -0.1, at: 0.02)
        _ = send(.changed, -0.23, at: 0.4)
        _ = send(.ended, -0.23, velocity: -1.8, at: 0.41)
        XCTAssertEqual(receiver.ended, [true], "A short flick switches by macOS's own speed, whichever way")

        _ = send(.began, at: 1)
        _ = send(.changed, 0.1, at: 1.02)
        _ = send(.changed, 0.65, at: 1.3)
        _ = send(.ended, 0.65, velocity: -2, at: 1.31)
        XCTAssertEqual(receiver.ended, [true, false], "Flicking back cancels even past halfway")

        _ = send(.began, at: 2)
        _ = send(.changed, 0.1, at: 2.02)
        _ = send(.changed, 0.3, at: 2.05)
        _ = send(.ended, 0.3, velocity: 0.2, at: 2.06)
        XCTAssertEqual(receiver.ended, [true, false, false], "macOS reads fingers that rested as slow")
    }

    func testAFlickThatEndsBeforeAnyTravelUsesTheEndVelocity() {
        _ = send(.began, at: 0)
        XCTAssertEqual(send(.ended, velocity: 3, at: 0.02), .passWithoutMotion)
        XCTAssertEqual(receiver.began, [true])
        XCTAssertEqual(receiver.ended, [true])
    }

    func testWithNoWorkspaceThatWayMacOSGetsTheWholeSwipe() {
        receiver.start = .unavailable
        XCTAssertEqual(send(.began, at: 0), .hold)
        XCTAssertEqual(send(.changed, 0.01, at: 0.01), .hold)
        XCTAssertEqual(send(.changed, 0.08, at: 0.02), .replayHeldThenPass)
        XCTAssertFalse(tracker.ownsGesture)
        XCTAssertEqual(send(.changed, 0.5, at: 0.1), .pass)
        XCTAssertEqual(send(.ended, 0.5, at: 0.2), .pass, "macOS ends its own swipe with its motion")
        XCTAssertEqual(receiver.progress, [])
        XCTAssertEqual(receiver.ended, [])
        XCTAssertEqual(tracker.summary.outcome, "left to macOS")
    }

    func testWhenAbacaMuxIsNotTakingSwipesNothingIsHeld() {
        receiver.mayStart = .unavailable
        XCTAssertEqual(send(.began, at: 0), .pass)
        XCTAssertEqual(send(.changed, 0.3, at: 0.1), .pass)
        XCTAssertEqual(send(.ended, 0.3, at: 0.2), .pass)
        XCTAssertEqual(receiver.began, [])
    }

    func testAnIgnoredSwipeNeverReachesTheDockOrSwitches() {
        receiver.mayStart = .ignored
        XCTAssertEqual(send(.began, at: 0), .swallow)
        XCTAssertTrue(tracker.ownsGesture)
        XCTAssertEqual(send(.changed, 0.6, at: 0.1), .swallow)
        XCTAssertEqual(send(.ended, 0.6, at: 0.2), .passWithoutMotion)
        XCTAssertEqual(receiver.began, [])
        XCTAssertEqual(receiver.ended, [])
    }

    func testASwipeWithoutDirectionGoesBackToMacOS() {
        _ = send(.began, at: 0)
        _ = send(.changed, 0.01, at: 0.01)
        XCTAssertEqual(send(.ended, at: 0.02), .replayHeldThenPass)
        XCTAssertEqual(receiver.began, [])
    }

    func testCancellingOrLosingTheEventsEndsWithoutSwitching() {
        _ = send(.began, at: 0)
        _ = send(.changed, 0.7, at: 0.1)
        XCTAssertEqual(send(.cancelled, at: 0.2), .swallow)
        XCTAssertEqual(receiver.ended, [false])

        _ = send(.began, at: 1)
        _ = send(.changed, 0.7, at: 1.1)
        _ = send(.began, at: 2)
        XCTAssertEqual(receiver.ended, [false, false], "A new swipe closes one whose end never arrived")

        _ = send(.changed, 0.7, at: 2.1)
        tracker.abandon(receiver)
        XCTAssertEqual(receiver.ended, [false, false, false])
        XCTAssertFalse(tracker.ownsGesture)
    }
}

final class DockWorkspaceSwipeDirectionTest: XCTestCase {
    func testTheContentFollowsTheFingersWithEitherScrollingSetting() {
        // With Natural scrolling, fingers moving up report negative progress and push the
        // content up; without it, fingers moving down do. Either way the workspace below comes in.
        XCTAssertTrue(DockWorkspaceSwipeReceiver.incomingFromBelow(positive: false))
        XCTAssertFalse(DockWorkspaceSwipeReceiver.incomingFromBelow(positive: true))
    }
}

@MainActor
final class DockSwipeSensitivityTest: XCTestCase {
    func testDefaultSensitivityKeepsCalibratedThresholds() {
        // The pre-sensitivity rule, exactly: past halfway unless flicked
        // back faster than 1.5, or 0.16 of travel with a 1.5 flick.
        XCTAssertTrue(DockSwipeTracker.shouldCommit(progress: 0.5, velocity: 0))
        XCTAssertFalse(DockSwipeTracker.shouldCommit(progress: 0.49, velocity: 0))
        XCTAssertFalse(DockSwipeTracker.shouldCommit(progress: 0.65, velocity: -1.5))
        XCTAssertTrue(DockSwipeTracker.shouldCommit(progress: 0.65, velocity: -1.49))
        XCTAssertTrue(DockSwipeTracker.shouldCommit(progress: 0.16, velocity: 1.5))
        XCTAssertFalse(DockSwipeTracker.shouldCommit(progress: 0.15, velocity: 3))
        XCTAssertFalse(DockSwipeTracker.shouldCommit(progress: 0.3, velocity: 1.49))
        for progress in [0.0, 0.16, 0.3, 0.5, 0.9] {
            for velocity in [-2.0, -1.5, 0.0, 1.5, 2.0] {
                XCTAssertEqual(
                    DockSwipeTracker.shouldCommit(progress: progress, velocity: velocity, sensitivity: 1.0),
                    DockSwipeTracker.shouldCommit(progress: progress, velocity: velocity),
                    "progress \(progress) velocity \(velocity)")
            }
        }
    }

    func testHigherSensitivityCommitsEasierAndLowerNeedsMore() {
        // 2.0 halves every threshold.
        XCTAssertTrue(DockSwipeTracker.shouldCommit(progress: 0.25, velocity: 0, sensitivity: 2.0))
        XCTAssertTrue(DockSwipeTracker.shouldCommit(progress: 0.08, velocity: 0.75, sensitivity: 2.0))
        XCTAssertFalse(DockSwipeTracker.shouldCommit(progress: 0.3, velocity: -0.8, sensitivity: 2.0),
                       "Flicking back cancels sooner too")
        // 0.5 doubles them: even 0.6 of slow travel is not halfway.
        XCTAssertFalse(DockSwipeTracker.shouldCommit(progress: 0.6, velocity: 0, sensitivity: 0.5))
        XCTAssertTrue(DockSwipeTracker.shouldCommit(progress: 0.6, velocity: 3.0, sensitivity: 0.5))
        XCTAssertTrue(DockSwipeTracker.shouldCommit(progress: 1.0, velocity: -2.0, sensitivity: 0.5))
        XCTAssertFalse(DockSwipeTracker.shouldCommit(progress: 1.0, velocity: -3.0, sensitivity: 0.5))
    }

    func testSensitivityClampsToConfigRange() {
        var tracker = DockSwipeTracker(dockNeedsEnd: true, sensitivity: 10)
        XCTAssertEqual(tracker.sensitivity, 2.0)
        tracker.sensitivity = 0.1
        XCTAssertEqual(tracker.sensitivity, 0.5)
        tracker.sensitivity = .nan
        XCTAssertEqual(tracker.sensitivity, 1.0)
    }

    func testDirectionThresholdScalesWithSensitivity() {
        let receiver = DockSwipeReceiverSpy()
        var eager = DockSwipeTracker(dockNeedsEnd: true, sensitivity: 2.0)
        _ = eager.receive(phase: DockSwipeTracker.Phase.began.rawValue, progress: 0,
                          endVelocity: 0, timestamp: 0, to: receiver)
        XCTAssertEqual(eager.receive(phase: DockSwipeTracker.Phase.changed.rawValue, progress: 0.03,
                                     endVelocity: 0, timestamp: 0.01, to: receiver), .swallow,
                       "Half the usual travel already names a direction at 2.0")

        var reluctant = DockSwipeTracker(dockNeedsEnd: true, sensitivity: 0.5)
        _ = reluctant.receive(phase: DockSwipeTracker.Phase.began.rawValue, progress: 0,
                              endVelocity: 0, timestamp: 0, to: receiver)
        XCTAssertEqual(reluctant.receive(phase: DockSwipeTracker.Phase.changed.rawValue, progress: 0.08,
                                         endVelocity: 0, timestamp: 0.01, to: receiver), .hold,
                       "Twice the usual travel is still wobble at 0.5")
        XCTAssertEqual(reluctant.receive(phase: DockSwipeTracker.Phase.changed.rawValue, progress: 0.11,
                                         endVelocity: 0, timestamp: 0.02, to: receiver), .swallow)
    }

    func testSensitivityConfigParsesAndRejectsOutOfRange() {
        let (defaults, defaultErrors) = parseConfig("")
        XCTAssertEqual(defaultErrors, [])
        XCTAssertEqual(defaults.workspaceSwipe.sensitivity, 1.0)
        let (parsed, errors) = parseConfig("[workspace-swipe]\nsensitivity = 1.5\n")
        XCTAssertEqual(errors, [])
        XCTAssertEqual(parsed.workspaceSwipe.sensitivity, 1.5)
        XCTAssertEqual(parseConfig("[workspace-swipe]\nsensitivity = 2\n").config.workspaceSwipe.sensitivity, 2.0)
        XCTAssertFalse(parseConfig("[workspace-swipe]\nsensitivity = 0.4\n").errors.isEmpty)
        XCTAssertFalse(parseConfig("[workspace-swipe]\nsensitivity = 2.1\n").errors.isEmpty)
        XCTAssertFalse(parseConfig("[workspace-swipe]\nsensitivity = 'high'\n").errors.isEmpty)
    }
}


/// The Mapa swipe opens where the cursor is, not where focus is —
/// the same display rule workspace swipes already follow.
@MainActor
final class MapaDockSwipeReceiverTest: XCTestCase {
    func testOpeningSwipeOpensOnCursorDisplayCapturedAtGestureStart() {
        var openedOn: [String?] = []
        var cursorKey: String? = "1920,0"
        let receiver = MapaDockSwipeReceiver(
            axis: .vertical,
            isMapaOpen: { false },
            openMapa: { openedOn.append($0) },
            closeMapa: {},
            cursorMonitorKey: { cursorKey })
        // Vertical opening swipe is negative progress (bottom-to-top).
        XCTAssertEqual(receiver.dockSwipeBegan(positive: false, progress: -0.1, timestamp: 0), .started)
        // The pointer drifts to the other display before commit; the
        // Mapa still belongs to the display the gesture began on.
        cursorKey = "0,0"
        receiver.dockSwipeEnded(commit: true, progress: -0.7, velocity: 0, timestamp: 0.2)
        XCTAssertEqual(openedOn, ["1920,0"])
    }

    func testUncommittedOpeningSwipeOpensNothing() {
        var opened = 0
        let receiver = MapaDockSwipeReceiver(
            axis: .vertical, isMapaOpen: { false },
            openMapa: { _ in opened += 1 }, closeMapa: {},
            cursorMonitorKey: { "0,0" })
        _ = receiver.dockSwipeBegan(positive: false, progress: -0.1, timestamp: 0)
        receiver.dockSwipeEnded(commit: false, progress: -0.2, velocity: 0, timestamp: 0.2)
        XCTAssertEqual(opened, 0)
    }

    func testClosingSwipeClosesRegardlessOfCursorDisplay() {
        var closed = 0
        let receiver = MapaDockSwipeReceiver(
            axis: .vertical, isMapaOpen: { true },
            openMapa: { _ in XCTFail("closing swipe must not open") },
            closeMapa: { closed += 1 },
            cursorMonitorKey: { "1920,0" })
        XCTAssertEqual(receiver.dockSwipeBegan(positive: true, progress: 0.1, timestamp: 0), .started)
        receiver.dockSwipeEnded(commit: true, progress: 0.7, velocity: 0, timestamp: 0.2)
        XCTAssertEqual(closed, 1)
    }

    func testHorizontalOpeningSwipeAlsoFollowsCursor() {
        var openedOn: [String?] = []
        let receiver = MapaDockSwipeReceiver(
            axis: .horizontal, isMapaOpen: { false },
            openMapa: { openedOn.append($0) }, closeMapa: {},
            cursorMonitorKey: { "-908,-1440" })
        XCTAssertEqual(receiver.dockSwipeBegan(positive: true, progress: 0.1, timestamp: 0), .started)
        receiver.dockSwipeEnded(commit: true, progress: 0.7, velocity: 0, timestamp: 0.2)
        XCTAssertEqual(openedOn, ["-908,-1440"])
    }
}

/// Gesture opens select the cursor display's visible workspace;
/// keyboard opens keep selecting the focused workspace.
@MainActor
final class MapaInitialSelectionTest: XCTestCase {
    private func card(_ id: String, monitor: String, focused: Bool = false,
                      visible: Bool = false) -> MapaWorkspaceCard {
        MapaWorkspaceCard(id: id, displayName: id, monitorName: monitor, monitorKey: monitor,
                          isFocused: focused, isVisible: visible, tiles: [])
    }

    func testPreferredDisplaySelectsItsVisibleWorkspaceOverFocus() {
        let cards = [
            card("1", monitor: "0,0", focused: true, visible: true),
            card("2", monitor: "1920,0"),
            card("3", monitor: "1920,0", visible: true),
        ]
        XCTAssertEqual(mapaInitialSelection(cards: cards, preferredMonitorKey: "1920,0"), 2)
    }

    func testNoPreferenceSelectsFocusedWorkspace() {
        let cards = [card("1", monitor: "0,0", visible: true),
                     card("2", monitor: "1920,0", focused: true, visible: true)]
        XCTAssertEqual(mapaInitialSelection(cards: cards, preferredMonitorKey: nil), 1)
    }

    func testUnknownDisplayFallsBackToFocusedWorkspace() {
        let cards = [card("1", monitor: "0,0", focused: true, visible: true),
                     card("2", monitor: "1920,0", visible: true)]
        XCTAssertEqual(mapaInitialSelection(cards: cards, preferredMonitorKey: "9999,9999"), 0)
    }
}
