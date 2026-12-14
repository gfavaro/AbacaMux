import AppKit
import Common

/// Labs `dim-inactive-displays`: a subtle dark wash over every display
/// except the focused workspace's, so the display in use reads at a
/// glance. The wash is a click-through panel above ordinary windows but
/// below floating chrome, HUDs, the menu bar and the Dock — macOS already
/// greys an inactive display's menu bar, and the Dock stays usable. It
/// never joins a native fullscreen Space (no `fullScreenAuxiliary`), so a
/// fullscreen video on another display is never dimmed, and transient
/// panels are hidden by Mission Control / Exposé like the borders.
/// Schematic only: no screen capture, no extra permission.
enum InactiveDisplayDim {
    /// Black wash strength. Subtle on purpose: the inactive display stays
    /// readable, it just recedes.
    static let alpha: CGFloat = 0.16
    static let fadeDuration: Double = 0.2

    /// Displays to wash, in top-left global coordinates. Empty unless the
    /// Labs toggle is on, the app is enabled, at least two displays are
    /// connected and the focused display is one of them — never wash
    /// everything because focus resolved somewhere unexpected.
    static func dimmedRects(enabled: Bool, appEnabled: Bool,
                            monitors: [Monitor], focusedMonitor: Monitor?) -> [Rect] {
        guard enabled, appEnabled, monitors.count > 1, let focusedMonitor else { return [] }
        // Same identity the Mapa and viewports use: the display's top-left
        // corner, stable across topology reads.
        func key(_ monitor: Monitor) -> String { "\(monitor.rect.topLeftCorner.x),\(monitor.rect.topLeftCorner.y)" }
        let focusedKey = key(focusedMonitor)
        guard monitors.contains(where: { key($0) == focusedKey }) else { return [] }
        return monitors.filter { key($0) != focusedKey }.map(\.rect)
    }
}

@MainActor
final class InactiveDisplayDimController {
    static let shared = InactiveDisplayDimController()

    private var panels: [String: InactiveDisplayDimPanel] = [:]
    /// Last sync's wash rects, kept for tests, which never put a panel on
    /// screen.
    private(set) var lastDimmedRects: [Rect] = []

    private init() {}

    /// Reconcile the wash with the current config, topology and focused
    /// display. Called at the end of every refresh session (focus and
    /// topology have settled there), on config reload and on enable, so a
    /// toggle, switch, connect or disconnect all land in one place.
    func sync() {
        let rects = InactiveDisplayDim.dimmedRects(
            enabled: config.labs.dimInactiveDisplays,
            appEnabled: TrayMenuModel.shared.isEnabled,
            monitors: sortedMonitors,
            focusedMonitor: focus.workspace.workspaceMonitor,
        )
        lastDimmedRects = rects
        if isUnitTest { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var desired: [String: Rect] = [:]
        for rect in rects {
            desired["\(rect.topLeftCorner.x),\(rect.topLeftCorner.y)"] = rect
        }
        for (key, panel) in panels where desired[key] == nil {
            panels[key] = nil
            fadeOut(panel, reduceMotion: reduceMotion)
        }
        for (key, rect) in desired {
            let panel = panels[key] ?? InactiveDisplayDimPanel()
            panels[key] = panel
            panel.setFrame(rect.toAppKitScreenRect, display: true)
            if panel.isVisible {
                panel.alphaValue = 1
            } else {
                panel.alphaValue = reduceMotion ? 1 : 0
                panel.orderFrontRegardless()
                if !reduceMotion {
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = InactiveDisplayDim.fadeDuration
                        panel.animator().alphaValue = 1
                    }
                }
            }
        }
    }

    func hideAll() {
        lastDimmedRects = []
        panels.values.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }

    private func fadeOut(_ panel: InactiveDisplayDimPanel, reduceMotion: Bool) {
        guard panel.isVisible, !reduceMotion else {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = InactiveDisplayDim.fadeDuration
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                // A newer sync may have reclaimed this panel for a display
                // that went inactive again; only order out a panel nobody
                // wants any more.
                guard let self, !self.panels.values.contains(where: { $0 === panel }) else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
            }
        })
    }
}

@MainActor
private final class InactiveDisplayDimPanel: NSPanelHud {
    override init() {
        super.init()
        applyWinMuxLayer(.inactiveDisplayDim)
        hasShadow = false
        ignoresMouseEvents = true
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        isOpaque = false
        backgroundColor = NSColor.black.withAlphaComponent(InactiveDisplayDim.alpha)
        // All regular Spaces, hidden by Mission Control / Exposé, and
        // never in a native fullscreen Space.
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        identifier = NSUserInterfaceItemIdentifier("AbacaMux.inactiveDisplayDim")
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
