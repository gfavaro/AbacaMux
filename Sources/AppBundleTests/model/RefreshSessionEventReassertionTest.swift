@testable import AppBundle
import AppKit
import Common
import XCTest

/// Startup, wake, unlock and a settled display topology change force AX
/// parking writes even when native geometry agrees, and all but startup
/// also reset parking exemptions. Other events still verify native
/// geometry before trusting a remembered parking flag.
final class RefreshSessionEventReassertionTest: XCTestCase {
    func testWakeUnlockSettledTopologyAndStartupRequireHiddenWindowsReassertion() {
        XCTAssertTrue(RefreshSessionEvent.startup.requiresHiddenWindowsReassertion)
        XCTAssertTrue(
            RefreshSessionEvent.globalObserver(NSWorkspace.didWakeNotification.rawValue)
                .requiresHiddenWindowsReassertion
        )
        XCTAssertTrue(
            RefreshSessionEvent.globalObserver(NSWorkspace.screensDidWakeNotification.rawValue)
                .requiresHiddenWindowsReassertion
        )
        XCTAssertTrue(
            RefreshSessionEvent.globalObserver(screenIsUnlockedNotificationName)
                .requiresHiddenWindowsReassertion,
            "Unlock re-parks windows that drifted behind the lock screen"
        )
        XCTAssertTrue(
            RefreshSessionEvent.globalObserver(settledScreenParametersNotificationName)
                .requiresHiddenWindowsReassertion,
            "A settled topology change re-parks windows the change unparked"
        )
        XCTAssertFalse(
            RefreshSessionEvent.globalObserver(NSApplication.didChangeScreenParametersNotification.rawValue)
                .requiresHiddenWindowsReassertion,
            "The immediate, unsettled screen-parameters pass does not force parking writes"
        )

        XCTAssertFalse(RefreshSessionEvent.ax(kAXMovedNotification as String).requiresHiddenWindowsReassertion)
        XCTAssertFalse(RefreshSessionEvent.ax(kAXResizedNotification as String).requiresHiddenWindowsReassertion)
        XCTAssertFalse(RefreshSessionEvent.ax(kAXWindowCreatedNotification as String).requiresHiddenWindowsReassertion)
        XCTAssertFalse(RefreshSessionEvent.ax(kAXUIElementDestroyedNotification as String).requiresHiddenWindowsReassertion)
        XCTAssertFalse(RefreshSessionEvent.globalObserverLeftMouseUp.requiresHiddenWindowsReassertion)
        XCTAssertFalse(RefreshSessionEvent.resetManipulatedWithMouse.requiresHiddenWindowsReassertion)
        XCTAssertFalse(RefreshSessionEvent.hotkeyBinding.requiresHiddenWindowsReassertion)
        XCTAssertFalse(RefreshSessionEvent.configAutoReload.requiresHiddenWindowsReassertion)
        XCTAssertFalse(
            RefreshSessionEvent.globalObserver(NSWorkspace.didActivateApplicationNotification.rawValue)
                .requiresHiddenWindowsReassertion
        )
    }

    func testOnlyWakeUnlockAndSettledTopologyResetParkingExemptions() {
        XCTAssertEqual(
            RefreshSessionEvent.globalObserver(NSWorkspace.didWakeNotification.rawValue).parkingExemptionResetReason,
            "wake")
        XCTAssertEqual(
            RefreshSessionEvent.globalObserver(NSWorkspace.screensDidWakeNotification.rawValue).parkingExemptionResetReason,
            "screens-wake")
        XCTAssertEqual(
            RefreshSessionEvent.globalObserver(screenIsUnlockedNotificationName).parkingExemptionResetReason,
            "unlock")
        XCTAssertEqual(
            RefreshSessionEvent.globalObserver(settledScreenParametersNotificationName).parkingExemptionResetReason,
            "display-topology-settled")
        // Everything else keeps the exemption: in a stable topology an app
        // that keeps unparking itself must stay exempt, not be re-fought.
        for event in [RefreshSessionEvent.startup, .hotkeyBinding, .onWindowParkingDrift, .configAutoReload,
                      .globalObserver(NSWorkspace.didActivateApplicationNotification.rawValue),
                      .globalObserver(NSWorkspace.activeSpaceDidChangeNotification.rawValue),
                      .globalObserver(NSApplication.didChangeScreenParametersNotification.rawValue),
                      .ax(kAXMovedNotification as String)] {
            XCTAssertNil(event.parkingExemptionResetReason, "\(event) must not reset parking exemptions")
        }
    }

    /// The layout snapshot is logical, so a flap that only moved native
    /// frames leaves it unchanged; reassertion events must not take the
    /// unchanged-snapshot shortcut or their re-parking pass never runs.
    func testReassertionEventsNeverSkipRelayoutOnUnchangedSnapshot() {
        for event in [RefreshSessionEvent.startup,
                      .globalObserver(NSWorkspace.didWakeNotification.rawValue),
                      .globalObserver(screenIsUnlockedNotificationName),
                      .globalObserver(settledScreenParametersNotificationName)] {
            XCTAssertFalse(shouldSkipWorkspaceRelayout(event: event, layoutStateChanged: false), "\(event)")
            XCTAssertFalse(shouldSkipWorkspaceRelayout(event: event, layoutStateChanged: true), "\(event)")
        }
        XCTAssertTrue(shouldSkipWorkspaceRelayout(event: .hotkeyBinding, layoutStateChanged: false))
        XCTAssertFalse(shouldSkipWorkspaceRelayout(event: .hotkeyBinding, layoutStateChanged: true))
    }

    /// A wake event that is waiting behind an in-flight session must survive coalescing with the
    /// activeSpaceDidChange / leftMouseUp events that routinely follow a wake, otherwise the only
    /// pass that re-parks drifted hidden windows is silently dropped.
    @MainActor
    func testCoalescingKeepsWakeOverEqualWeightEvents() async throws {
        let wake = RefreshSessionEvent.globalObserver(NSWorkspace.didWakeNotification.rawValue)
        let spaceChanged = RefreshSessionEvent.globalObserver(NSWorkspace.activeSpaceDidChangeNotification.rawValue)

        var delivered: [String] = []
        setScheduledRefreshOverrideForTests { event, _ in delivered.append(event.description) }
        defer { setScheduledRefreshOverrideForTests(nil) }

        // scheduleRefreshSession assigns activeRefreshTask synchronously, so the two events that
        // follow land in pendingRefreshRequest and merge there.
        scheduleRefreshSession(.hotkeyBinding)
        scheduleRefreshSession(wake)
        scheduleRefreshSession(spaceChanged)
        try await waitForScheduledRefreshForTests()

        XCTAssertEqual(delivered, [RefreshSessionEvent.hotkeyBinding.description, wake.description])
    }

    /// A wake session that is already running, rather than pending, is cancelled outright by the
    /// next light session. Its reassertion requirement must be re-queued: nothing else will ever
    /// ask for hidden windows to be re-parked, so dropping it strands them until the next sleep.
    @MainActor
    func testLightSessionPreemptionKeepsWakeReassertion() async throws {
        let wake = RefreshSessionEvent.globalObserver(NSWorkspace.didWakeNotification.rawValue)

        var delivered: [String] = []
        let gate = AwaitableOneTimeBroadcastLatch()
        setScheduledRefreshOverrideForTests { event, _ in
            delivered.append(event.description)
            if delivered.count == 1 { try await gate.await() } // keep the wake session in flight
        }
        defer { setScheduledRefreshOverrideForTests(nil) }

        scheduleRefreshSession(wake)
        await Task.yield() // let the wake session start and park on the gate
        _ = try await runLightSession(.hotkeyBinding, .forceRun) {} // cancels it mid-flight
        await gate.signalToAll()
        try await waitForScheduledRefreshForTests()

        // The wake is delivered once when its session starts and must be delivered a second time
        // after the light session re-queues it. Exactly one delivery means it was dropped.
        let wakeDeliveries = delivered.filter { $0 == wake.description }.count
        XCTAssertEqual(wakeDeliveries, 2, "wake reassertion was not re-queued after pre-emption: \(delivered)")
    }
}