import AppKit

/// Labs focus-follows-mouse only ever focuses a tile. Floating windows
/// (sticky and ScratchPad windows included), ignored/unmanaged windows
/// and inactive tabs are exceptions, never targets — and a float
/// covering a tile blocks the tile under it, as an open menu, the Dock,
/// the menu bar or any other unmanaged window does at fire time through
/// the native hit test.
@MainActor
func isPointerFocusEligible(_ window: Window) -> Bool {
    window.parent is TilingContainer
        && window.participatesInWorkspaceFocus
        && !window.isHiddenInCorner
        && !window.isInactiveWindowTab
        && !window.isSticky
        && !window.isIgnoredByRule
        && !runtime.scratchpad.contains(window)
}

@MainActor
func pointerFocusCandidate(at point: CGPoint) -> Window? {
    let monitor = point.monitorApproximation
    // visibleRect already excludes the menu bar and the Dock.
    guard monitor.visibleRect.contains(point) else { return nil }
    let workspace = monitor.activeWorkspace
    // A float (or the presented ScratchPad window, whose home workspace
    // may be another one) over the point occludes the tile beneath it.
    let occludedByFloat = workspace.floatingWindows.contains {
        !$0.isHiddenInCorner && $0.lastKnownActualRect?.contains(point) == true
    } || runtime.scratchpad.presentedWindow(on: workspace).map {
        !$0.isHiddenInCorner && $0.lastKnownActualRect?.contains(point) == true
    } == true
    guard !occludedByFloat else { return nil }
    guard let window = point.findIn(tree: workspace.rootTilingContainer, virtual: false),
          isPointerFocusEligible(window) else { return nil }
    return window
}

@MainActor
func pointerFocusTarget(at point: CGPoint, frontmostWindowId: UInt32?) -> Window? {
    let monitor = point.monitorApproximation
    // The frontmost native window must be the tile itself: a float, a
    // ScratchPad window, an unmanaged window, an open menu or the Dock
    // in front resolves to a different (or unknown) id and blocks.
    guard monitor.visibleRect.contains(point), let id = frontmostWindowId,
          let window = Window.get(byId: id), window.nodeWorkspace === monitor.activeWorkspace,
          isPointerFocusEligible(window) else { return nil }
    return window
}

/// Everything that must be quiet for pointer focus to arm or fire,
/// gathered so each exception is one testable field. Checked both when
/// the dwell arms and again when it fires: a menu opening, a button
/// going down or Mission Control starting mid-dwell cancels the steal.
struct FocusFollowsMouseGuards: Equatable {
    var labsEnabled = false
    var appEnabled = false
    var anyMouseButtonDown = false
    var mouseManipulationActive = false
    var missionControlActive = false
    var mapaActive = false
    var menuOpen = false
    var ownSurfaceUnderPointer = false

    var allowsPointerFocus: Bool {
        labsEnabled && appEnabled
            && !anyMouseButtonDown && !mouseManipulationActive
            && !missionControlActive && !mapaActive
            && !menuOpen && !ownSurfaceUnderPointer
    }
}

/// One of AbacaMux's own windows, reduced to what pointer focus needs.
struct OwnSurface: Equatable {
    var frame: CGRect // AppKit coordinates
    var levelRawValue: Int
    var ignoresMouseEvents: Bool
    var isVisible: Bool
}

/// Whether an AbacaMux surface under the pointer blocks pointer focus:
/// Settings and other interactive windows, the Mapa, the HoverBar, the
/// strip map, and click-through HUDs (switch pill, ModeHint, notices)
/// all do. The inactive-display wash, borders and tab-group visuals —
/// click-through and below floating level — do not.
func ownSurfaceBlocksPointerFocus(atAppKitPoint point: CGPoint, surfaces: [OwnSurface]) -> Bool {
    surfaces.contains { surface in
        surface.isVisible && surface.frame.contains(point)
            && (!surface.ignoresMouseEvents
                || surface.levelRawValue >= NSWindow.Level.floating.rawValue)
    }
}

@MainActor
func ownSurfaceBlocksPointerFocus(at point: CGPoint) -> Bool {
    // `point` is top-left global; NSWindow frames are AppKit.
    let appKitPoint = CGPoint(x: point.x, y: mainMonitor.height - point.y)
    let surfaces = NSApplication.shared.windows.map {
        OwnSurface(frame: $0.frame, levelRawValue: $0.level.rawValue,
                   ignoresMouseEvents: $0.ignoresMouseEvents, isVisible: $0.isVisible)
    }
    return ownSurfaceBlocksPointerFocus(atAppKitPoint: appKitPoint, surfaces: surfaces)
}

/// Resolve native occlusion only for settled focus or click classification, off
/// MainActor. Pointer movement uses cached model geometry and never enumerates
/// native windows per movement event.
actor PointerFocusNativeHitTester {
    static let shared = PointerFocusNativeHitTester()

    struct Hit: Sendable {
        let id: UInt32
        let frame: CGRect
    }

    func windowId(at point: CGPoint) -> UInt32? {
        window(at: point)?.id
    }

    func window(at point: CGPoint) -> Hit? {
        guard !Task.isCancelled,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        let ownPid = Int(ProcessInfo.processInfo.processIdentifier)
        for info in windows {
            // AbacaMux's own panels (borders, the pin line) sit over other
            // windows. Pointer focus checks own surfaces separately
            // (ownSurfaceBlocksPointerFocus), so Settings/HUD blocking
            // does not change click classification here.
            if (info[kCGWindowOwnerPID as String] as? NSNumber)?.intValue == ownPid { continue }
            guard let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.contains(point),
                  ((info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0 else { continue }
            guard let id = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return nil }
            return Hit(id: id, frame: frame)
        }
        return nil
    }
}
