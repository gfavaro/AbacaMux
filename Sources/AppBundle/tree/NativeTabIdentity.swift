import AppKit
import Common

/// Stable logical identity across a macOS native-tab switch.
///
/// Audit (2026-12-14): a native tab group is several NSWindows; only the
/// selected tab is AX-visible. Switching tabs can therefore look like one
/// window vanishing and another appearing. Before this, the vanished tab
/// was garbage-collected (focus replaced by a neighbour) and the appearing
/// tab was bound as a brand-new window (splitting the MRU tile, running
/// on-window-detected again) — the logical tile did not survive the switch.
/// If both tab ids stay AX-alive, no transition is detected and nothing
/// changes: each tab keeps its own tile, which is already stable.
///
/// The transition is recognised only when it is unambiguous — exactly one
/// disappeared and one appeared window in the whole refresh, same process,
/// the old one a focused tiling/floating window in a visible workspace,
/// and both frames known and matching (a tab switch keeps the frame).
/// Anything else is deferred to the normal close/open paths, never guessed:
/// a wrong guess would teleport a genuinely new window into a dead tile.
struct NativeTabWindowObservation: Equatable, Sendable {
    let windowId: UInt32
    let pid: Int32
    let frame: Rect?
    /// Old side only: focused, in a visible workspace, tiling or floating
    /// (not popup/minimized/fullscreen/hidden-app containers).
    let isEligibleLogicalTile: Bool
}

func nativeTabTransition(
    disappeared: [NativeTabWindowObservation],
    appeared: [NativeTabWindowObservation],
) -> (old: NativeTabWindowObservation, new: NativeTabWindowObservation)? {
    guard disappeared.count == 1, appeared.count == 1,
          let old = disappeared.first, let new = appeared.first,
          old.windowId != new.windowId,
          old.pid == new.pid,
          old.isEligibleLogicalTile,
          let oldFrame = old.frame, let newFrame = new.frame,
          nativeTabFramesMatch(oldFrame, newFrame)
    else { return nil }
    return (old, new)
}

/// Same frame within a few points: tab chrome or a rounding resize must not
/// defeat the match, but a genuinely different window placement must.
func nativeTabFramesMatch(_ lhs: Rect, _ rhs: Rect, tolerance: CGFloat = 4) -> Bool {
    abs(lhs.topLeftX - rhs.topLeftX) <= tolerance
        && abs(lhs.topLeftY - rhs.topLeftY) <= tolerance
        && abs(lhs.width - rhs.width) <= tolerance
        && abs(lhs.height - rhs.height) <= tolerance
}

/// Refresh-barrier integration: detect the transition before the normal
/// garbage-collect/register pass, register the appearing tab in the exact
/// binding the vanished tab occupied (same parent, index and weight, so no
/// new tile), move focus to it, then retire the old identity without focus
/// replacement or closed-window caching — it did not close, it switched.
/// Returns true when the transition was handled.
@MainActor
func handleNativeTabTransitionIfNeeded(
    mapping: [MacApp: [UInt32]],
    aliveWindowIds: Set<UInt32>,
) async throws -> Bool {
    let disappeared = MacWindow.allWindows.filter { !aliveWindowIds.contains($0.windowId) }
    var appeared: [(app: MacApp, windowId: UInt32)] = []
    for (app, windowIds) in mapping {
        for windowId in windowIds where MacWindow.allWindowsMap[windowId] == nil {
            appeared.append((app, windowId))
        }
    }
    guard disappeared.count == 1, appeared.count == 1,
          let old = disappeared.first, let (app, newWindowId) = appeared.first,
          old.macApp.pid == app.pid
    else { return false }

    let oldObservation = NativeTabWindowObservation(
        windowId: old.windowId,
        pid: old.macApp.pid,
        frame: old.lastKnownActualRect ?? old.lastAppliedLayoutPhysicalRect,
        isEligibleLogicalTile: isEligibleNativeTabTile(old),
    )
    let newFrame = try await app.getAxRect(newWindowId)
    try checkCancellation()
    // The world may have moved during the AX read; only proceed if the pair
    // is still exactly the disappeared/appeared set we started with.
    guard MacWindow.allWindowsMap[old.windowId] === old,
          MacWindow.allWindowsMap[newWindowId] == nil,
          nativeTabTransition(
              disappeared: [oldObservation],
              appeared: [NativeTabWindowObservation(
                  windowId: newWindowId, pid: app.pid, frame: newFrame,
                  isEligibleLogicalTile: false)],
          ) != nil,
          let binding = old.currentBindingData
    else { return false }

    // A dialog or popup appearing as the old tab vanishes is not a switch.
    guard try await app.getAxUiElementWindowType(newWindowId, getWindowLevel(for: newWindowId)) == .window,
          MacWindow.allWindowsMap[old.windowId] === old,
          MacWindow.allWindowsMap[newWindowId] == nil
    else { return false }
    let wasFocused = focus.windowOrNil === old
    guard let new = try await MacWindow.getOrRegister(
        windowId: newWindowId, macApp: app, inheritedBinding: binding),
        new.parent === binding.parent
    else { return false }
    if wasFocused { _ = new.focusWindow() }
    old.garbageCollect(skipClosedWindowsCache: true, replacesFocus: false)
    debugLog(.focus, "nativeTabTransition old=\(old.windowId) new=\(newWindowId) pid=\(app.pid)")
    return true
}

@MainActor
private func isEligibleNativeTabTile(_ window: MacWindow) -> Bool {
    guard focus.windowOrNil === window,
          let workspace = window.nodeWorkspace, workspace.isVisible,
          !window.isHiddenInCorner
    else { return false }
    guard let parent = window.parent else { return false }
    return switch parent.cases {
        case .tilingContainer, .workspace: true
        default: false
    }
}
