import AppKit
import os
import PrivateApi

enum OptimalHideCorner { case bottomLeftCorner, bottomRightCorner }

func workspaceParkingPoint(corner: OptimalHideCorner, visibleRect: CGRect, windowSize: CGSize, zeroOffset: Bool) -> CGPoint {
    let offset: CGFloat = zeroOffset ? 0 : 1
    switch corner {
    case .bottomLeftCorner: return CGPoint(x: visibleRect.minX - windowSize.width + offset, y: visibleRect.maxY - offset)
    case .bottomRightCorner: return CGPoint(x: visibleRect.maxX - offset, y: visibleRect.maxY - offset)
    }
}

/// macOS can clamp a bottom-corner request upward to keep native chrome reachable.
/// Accept only a bounded correction with at most the existing one-point parking
/// strip visible on every display. Meaningful drift onscreen must still be repaired.
func workspaceParkingFrameIsAcceptable(_ observed: CGRect, requested: CGPoint, displays: [CGRect]) -> Bool {
    guard [observed.minX, observed.minY, observed.width, observed.height, requested.x, requested.y].allSatisfy(\.isFinite),
          observed.width > 0, observed.height > 0, !displays.isEmpty,
          abs(observed.minX - requested.x) <= 64, abs(observed.minY - requested.y) <= 64 else { return false }
    return displays.allSatisfy { display in
        guard [display.minX, display.minY, display.width, display.height].allSatisfy(\.isFinite),
              display.width > 0, display.height > 0 else { return false }
        let visible = observed.intersection(display)
        return visible.isNull || visible.width <= 1 || visible.height <= 1
    }
}

func isKnownWorkspaceParkingFrame(_ observed: CGRect, visibleRects: [CGRect], displays: [CGRect], zeroOffset: Bool) -> Bool {
    guard observed.width > 0, observed.height > 0, !visibleRects.isEmpty else { return false }
    return visibleRects.contains { visibleRect in
        for corner in [OptimalHideCorner.bottomLeftCorner, .bottomRightCorner] {
            let point = workspaceParkingPoint(corner: corner, visibleRect: visibleRect,
                                              windowSize: observed.size, zeroOffset: zeroOffset)
            if workspaceParkingFrameIsAcceptable(observed, requested: point, displays: displays) { return true }
        }
        return false
    }
}

/// Parking exemption for a window whose app keeps pulling it back from the
/// parking corner. The repark budget alone only bounds each burst: its
/// tries renew, so a determined app (iPhone Mirroring keeping part of
/// itself on screen) is fought again on a later refresh, forever. Two
/// self-unparks within five minutes prove the app will not stay parked, so
/// the window becomes exempt from re-parking: the initial park on each
/// hide is still attempted once, but if the app pulls it back again it is
/// left where the app put it instead of starting another fight. A single
/// self-unpark, or two more than five minutes apart, never exempts.
///
/// The exemption is evidence about one stable topology, not a session
/// sentence: a settled display topology change, wake or unlock resets it
/// (see RefreshSessionEvent.parkingExemptionResetReason), because a
/// flapping display unparks windows physically and that drift must not be
/// mistaken for the app fighting parking.
struct ParkingExemption {
    static let limit = 2
    static let window: Duration = .seconds(300)
    private var selfUnparks: [ContinuousClock.Instant] = []
    private(set) var isExempt = false

    /// Record one observed self-unpark; returns whether the window is now exempt.
    mutating func recordSelfUnpark(now: ContinuousClock.Instant = .now) -> Bool {
        if isExempt { return true }
        selfUnparks.removeAll { now - $0 >= Self.window }
        selfUnparks.append(now)
        if selfUnparks.count >= Self.limit { isExempt = true }
        return isExempt
    }

    /// Forget the exemption and any half-proven case for it. Returns whether
    /// anything was actually cleared, so callers log only real resets.
    mutating func reset() -> Bool {
        let hadState = isExempt || !selfUnparks.isEmpty
        selfUnparks = []
        isExempt = false
        return hadState
    }
}

/// Title-free diagnostic for parking exemptions: window ID and bundle ID
/// only, never a window title. Always on (notice level), unlike the opt-in
/// workspace-transition trace, so an overnight display flap leaves evidence
/// of which windows were exempted and when the exemption was reset:
/// `log show --predicate 'subsystem == "com.gfavaro.winmuxx" AND category == "parking-exemption"'`.
enum ParkingExemptionDiagnostics {
    private static let logger = Logger(subsystem: "com.gfavaro.winmuxx", category: "parking-exemption")

    static func granted(windowId: UInt32, bundleId: String?) {
        let message = message(action: "granted", windowId: windowId, bundleId: bundleId, reason: nil)
        logger.notice("\(message, privacy: .public)")
    }

    static func reset(windowId: UInt32, bundleId: String?, reason: String) {
        let message = message(action: "reset", windowId: windowId, bundleId: bundleId, reason: reason)
        logger.notice("\(message, privacy: .public)")
    }

    static func message(action: String, windowId: UInt32, bundleId: String?, reason: String?) -> String {
        "parking-exemption \(action) window=\(windowId) bundle=\(bundleId ?? "unknown")" +
            (reason.map { " reason=\($0)" } ?? "")
    }
}

/// Whether a parked window must be parked again. The first park is not
/// counted and is always attempted, even for an exempt window: exemption
/// stops the re-parking fight, it does not strand a window visible across
/// workspaces without trying. A drifted parked frame is a self-unpark: the
/// first gets a repark within the same bounded budget a tiled window its
/// app keeps moving gets; the second within five minutes exempts the
/// window until the next topology/wake/unlock reset and it is left alone.
func workspaceShouldRepark(
    parked: CGRect?, requested: CGPoint, displays: [CGRect],
    budget: inout FrameRecoveryBudget, exemption: inout ParkingExemption,
    now: ContinuousClock.Instant = .now,
) -> Bool {
    guard let parked else { return true }
    if workspaceParkingFrameIsAcceptable(parked, requested: requested, displays: displays) { return false }
    if exemption.recordSelfUnpark(now: now) { return false }
    let target = Rect(topLeftX: requested.x, topLeftY: requested.y, width: parked.width, height: parked.height)
    return budget.shouldReapply(tile: target, resting: false, now: now)
}

/// A failed or superseded reveal must not publish the window as visible.
struct WorkspaceWindowRevealState {
    enum Phase { case visible, parked, restoring }
    private(set) var phase: Phase = .visible
    private(set) var generation: UInt64 = 0

    mutating func park() {
        generation &+= 1
        phase = .parked
    }

    mutating func resumeVisible() {
        // Recovery invalidates in-flight work without reusing earlier tokens.
        generation &+= 1
        phase = .visible
    }

    mutating func begin() -> UInt64 {
        generation &+= 1
        phase = .restoring
        return generation
    }

    mutating func finish(_ token: UInt64, succeeded: Bool) -> Bool {
        guard token == generation, phase == .restoring else { return false }
        phase = succeeded ? .visible : .parked
        return succeeded
    }
}

@MainActor
enum WorkspaceTransitionDiagnostics {
    static let enabled = ProcessInfo.processInfo.environment["WINMUXX_TRACE_WORKSPACE_TRANSITIONS"] == "1"
    private static let logger = Logger(subsystem: "com.gfavaro.winmuxx", category: "workspace-transition")

    static func recordNativeEvent(_ event: UInt32, windowId: UInt32) {
        guard enabled, let window = MacWindow.allWindowsMap[windowId] else { return }
        let candidate = HiddenWorkspaceWindowRecoveryDependencies.live.isHiddenInactive(windowId)
        let state = "event=\(event) candidate=\(candidate) parked=\(window.isHiddenInCorner) completed=\(window.hasCompletedNativeParking) fullscreen=\(String(describing: window.lastKnownNativeFullscreen)) minimized=\(String(describing: window.lastKnownNativeMinimized)) focused=\(focus.windowOrNil?.windowId ?? 0) missionControl=\(WindowBorderController.shared.isMissionControlActive)"
        record("native-geometry \(state)", window: window, generation: 0)
    }

    static func record(_ stage: String, window: MacWindow, generation: UInt64, requested: CGRect? = nil) {
        guard enabled else { return }
        var actual = CGRect.zero
        let observed = winmuxFrame(window.windowId, &actual)
        let monitor = window.nodeMonitor.map { String(describing: $0.rect.topLeftCorner) } ?? "none"
        let requestedFrame = requested.map { String(describing: $0) } ?? "none"
        let message = "t=\(ProcessInfo.processInfo.systemUptime) stage=\(stage) window=\(window.windowId) generation=\(generation) workspace=\(window.nodeWorkspace?.name ?? "none") monitor=\(monitor) requested=\(requestedFrame) actual=\(observed ? String(describing: actual) : "unavailable")"
        logger.notice("\(message, privacy: .public)")
    }
}

private func winmuxFrame(_ id: UInt32, _ frame: inout CGRect) -> Bool {
    winmux_window_frame(id, &frame)
}

/// Runs on the app's AX thread. Extra observations are diagnostic-only.
enum WorkspaceFrameWriteDiagnostics {
    static let enabled = ProcessInfo.processInfo.environment["WINMUXX_TRACE_WORKSPACE_TRANSITIONS"] == "1"
    private static let logger = Logger(subsystem: "com.gfavaro.winmuxx", category: "workspace-frame-write")

    static func record(_ stage: String, id: UInt32, window: AXUIElement, positionFirst: Bool,
                       requestedPosition: CGPoint?, requestedSize: CGSize?, accepted: Bool? = nil) {
        guard enabled else { return }
        let position = window.get(Ax.topLeftCornerAttr)
        let size = window.get(Ax.sizeAttr)
        var native = CGRect.zero
        let observed = winmuxFrame(id, &native)
        let message = "t=\(ProcessInfo.processInfo.systemUptime) stage=\(stage) window=\(id) positionFirst=\(positionFirst) requestedPosition=\(String(describing: requestedPosition)) requestedSize=\(String(describing: requestedSize)) accepted=\(String(describing: accepted)) axPosition=\(String(describing: position)) axSize=\(String(describing: size)) native=\(observed ? String(describing: native) : "unavailable")"
        logger.notice("\(message, privacy: .public)")
    }
}

/// Prefer the corner whose parking probes overlap fewer neighboring displays.
func optimalWorkspaceHideCorner(for display: Rect, displays: [Rect]) -> OptimalHideCorner {
    let horizontalProbeOffset = display.width * 0.1
    let verticalProbeOffset = display.height * 0.1
    let exactCornerProbeWeight = 10
    func score(_ corner: CGPoint, outward: CGFloat) -> Int {
        let horizontalProbe = corner + CGPoint(x: outward * 2, y: -verticalProbeOffset)
        let verticalProbe = corner + CGPoint(x: -outward * horizontalProbeOffset, y: 2)
        let exactCornerProbe = corner + CGPoint(x: outward * 2, y: 2)
        return displays.sumOfInt { rect in
            (rect.contains(horizontalProbe) ? 1 : 0) + (rect.contains(verticalProbe) ? 1 : 0) +
                exactCornerProbeWeight * (rect.contains(exactCornerProbe) ? 1 : 0)
        }
    }
    return score(display.bottomLeftCorner, outward: -1) < score(display.bottomRightCorner, outward: 1)
        ? .bottomLeftCorner : .bottomRightCorner
}
