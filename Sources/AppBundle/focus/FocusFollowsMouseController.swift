import AppKit

/// State machine for Labs focus-follows-mouse. It is intentionally
/// independent from NSEvent and workspace objects so dwell, cancellation
/// and suppression behavior can be tested without Accessibility.
///
/// The dwell is a rest, not a hover: the candidate is keyed to the exact
/// point, so passing across tiles — toward the menu bar, say — keeps
/// re-arming and never fires; only a pointer that actually stops on a
/// tile for the dwell focuses it.
@MainActor
final class FocusFollowsMouseController {
    static let shared = FocusFollowsMouseController()

    /// How far the pointer must really move after a keyboard switch, a
    /// Space slide or a mouse warp before focus may follow it again. A
    /// stationary pointer (or one jittering in place) never steals focus
    /// from the window the user just chose by keyboard.
    static let suppressionRadius: CGFloat = 4

    struct Candidate: Equatable {
        let windowId: UInt32
        let point: CGPoint
        let startedAt: TimeInterval
    }

    private(set) var candidate: Candidate?
    private(set) var lastFocusedWindowId: UInt32?
    private(set) var suppressedPoint: CGPoint?

    init() {}

    /// Suppress pointer focus around `point` until the pointer moves
    /// beyond `suppressionRadius` from it. Called on every explicit
    /// focus change (keyboard switch, Mapa, click), on native Space
    /// changes and after a mouse warp (`move-mouse` / `ctl warp`), so
    /// the pointer merely resting where it was — or where a warp put
    /// it — cannot undo that choice.
    func suppress(untilPointerMovesFrom point: CGPoint) {
        suppressedPoint = point
        candidate = nil
    }

    var isSuppressed: Bool { suppressedPoint != nil }

    func notePointer(windowId: UInt32?, point: CGPoint, timestamp: TimeInterval) -> UInt32? {
        if let suppressedPoint {
            let dx = point.x - suppressedPoint.x, dy = point.y - suppressedPoint.y
            guard dx * dx + dy * dy > Self.suppressionRadius * Self.suppressionRadius else {
                candidate = nil
                return nil
            }
            self.suppressedPoint = nil
        }
        guard let windowId else {
            candidate = nil
            return nil
        }
        if candidate?.windowId != windowId || candidate?.point != point {
            candidate = Candidate(windowId: windowId, point: point, startedAt: timestamp)
            return nil
        }
        return candidate.flatMap { timestamp - $0.startedAt >= 0 ? $0.windowId : nil }
    }

    func isReady(dwell: TimeInterval, timestamp: TimeInterval) -> UInt32? {
        guard dwell >= 0, suppressedPoint == nil, let candidate,
              timestamp - candidate.startedAt >= dwell else { return nil }
        return candidate.windowId
    }

    func markFocused(_ windowId: UInt32) {
        lastFocusedWindowId = windowId
        candidate = nil
    }

    /// Drop the pending candidate. Suppression survives: cancelling a
    /// dwell (button held, menu opened, app disabled) must not re-arm a
    /// stationary pointer.
    func cancel() {
        candidate = nil
    }
}
