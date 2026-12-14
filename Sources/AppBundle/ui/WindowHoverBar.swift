import AppKit
import Common
import os

private let hoverBarLog = Logger(subsystem: winMuxAppId, category: "hover-bar")

enum WindowActionsHold: String, Sendable {
    case off
    case optionShift = "option-shift"
    case controlShift = "control-shift"
    case commandShift = "command-shift"

    func matches(_ flags: NSEvent.ModifierFlags) -> Bool {
        let modifiers = flags.intersection([.command, .option, .control, .shift, .function])
        return switch self {
            case .off: false
            case .optionShift: modifiers == [.option, .shift]
            case .controlShift: modifiers == [.control, .shift]
            case .commandShift: modifiers == [.command, .shift]
        }
    }
}

/// Rest the pointer on a tiled window's top edge and a bar offers Main (in Master), Focus
/// and Float for that window where the pointer is, so they need no shortcut.
/// After the pointer rests, one WindowServer snapshot identifies the front window
/// and its actual frame. Each button runs the ordinary command for that window.
@MainActor
final class WindowHoverBar {
    static let shared = WindowHoverBar()
    /// Keep the trigger to a few points along the top border, inside the window so native hit testing can confirm it.
    static let zoneHeight: CGFloat = 8
    static var dwell: Duration { .milliseconds(max(0, runtime.configuration.value.windowActionsDelayMs)) }
    /// One reusable deadline task for both the hover dwell and the hold chord.
    /// Pointer events only move the deadline/point (plain field writes); the
    /// task is spawned once and loops until it fires or is cancelled, instead
    /// of a cancel+spawn (allocation + run-loop hop) per mouse event.
    private var pending: Task<Void, Never>?
    private var pendingDeadline: ContinuousClock.Instant?
    private var pendingPoint: CGPoint = .zero
    /// Non-nil while the pending fire belongs to a hold chord, with the
    /// instant that chord went down; nil for a plain hover dwell.
    private var pendingHoldStarted: ContinuousClock.Instant?
    private var pendingGeneration = 0
    private var holdStarted: ContinuousClock.Instant?
    private var hideAfterMenu = false
    private var chordWasDown = false
    private var shown: UInt32?
    private var escapeMonitor: Any?
    /// Trigger zones of the visible windows, refreshed at the end of every
    /// refresh session (`updateWindowTabModel`), so arming the dwell is a
    /// few rect checks instead of a wakeup plus a full on-screen window
    /// list (`PointerFocusNativeHitTester`) for every pointer pause anywhere
    /// on screen. Nil means some eligible window's frame is unknown, so the
    /// gate is off and every pause arms exactly as before.
    private var cachedTriggerZones: [Rect]? = nil
    // Built on first show, not on the first pointer event: reading
    // `panel.isMenuOpen` through a lazy var used to create the panel (and its
    // view hierarchy) for every user who merely moved the mouse.
    private var panelStorage: HoverBarPanel?
    private var panel: HoverBarPanel {
        if let panelStorage { return panelStorage }
        let panel = HoverBarPanel()
        panel.menuDidClose = { [weak self] in
            guard let self, self.hideAfterMenu else { return }
            self.hideAfterMenu = false
            self.hide()
        }
        panelStorage = panel
        return panel
    }
    private var isMenuOpen: Bool { panelStorage?.isMenuOpen == true }
    /// For Labs focus-follows-mouse: an open HoverBar menu is an
    /// exception, like any open menu.
    var isMenuOpenForPointerFocus: Bool { isMenuOpen }

    /// The narrow band along a window's top border that summons the bar, excluding the corners
    /// that hold window buttons and resize handles (80 pt each, a quarter on narrow windows).
    static func triggerZone(for frame: Rect) -> Rect {
        let corner = min(80, frame.width / 4)
        return Rect(topLeftX: frame.minX + corner, topLeftY: frame.minY, width: frame.width - 2 * corner, height: min(zoneHeight, frame.height))
    }

    /// How far outside the exact trigger zone a pause still arms the dwell.
    /// The cached frame can lag the native one (an app clamping its tile);
    /// the fire still hit-tests natively and shows only on the exact zone,
    /// so tolerance only decides whether the hit test runs at all.
    static let triggerZoneArmTolerance: CGFloat = 24

    static func armZone(for frame: Rect) -> Rect {
        let zone = triggerZone(for: frame)
        let t = triggerZoneArmTolerance
        return Rect(topLeftX: zone.minX - t, topLeftY: zone.minY - t,
                    width: zone.width + 2 * t, height: zone.height + 2 * t)
    }

    /// Whether a pause at `point` may arm the dwell. Unknown geometry
    /// (`zones == nil`) always arms, preserving the ungated behavior.
    static func shouldArmHoverDwell(point: CGPoint, zones: [Rect]?) -> Bool {
        guard let zones else { return true }
        return zones.contains { $0.contains(point) }
    }

    /// Recompute the cached arm zones from model geometry. Called once per
    /// refresh session, never per pointer event.
    func refreshTriggerZones() {
        var zones: [Rect] = []
        for workspace in Workspace.all where workspace.isVisible {
            for window in workspace.allLeafWindowsRecursive where Self.isEligible(window) {
                guard let frame = window.lastKnownActualRect ?? window.lastAppliedLayoutPhysicalRect else {
                    cachedTriggerZones = nil
                    return
                }
                zones.append(Self.armZone(for: frame))
            }
        }
        cachedTriggerZones = zones
    }

    /// A repeat event at the pending point needs no re-arm only while a
    /// deadline is actually armed. While a fire is in flight the deadline is
    /// already cleared, so the same event must re-arm or the dwell is lost
    /// until the pointer moves again.
    static func shouldSkipStationaryRepeat(hasPendingTask: Bool, hasPendingDeadline: Bool,
                                           isHoldPending: Bool, pendingPoint: CGPoint,
                                           point: CGPoint) -> Bool {
        hasPendingTask && hasPendingDeadline && !isHoldPending && pendingPoint == point
    }

    /// The mouse moved while the hit test was in flight, so its result is
    /// stale. Retry with a fresh dwell unless a newer event already armed
    /// one (generation moved on), which would make the retry a clobber.
    static func shouldRetryHoverAfterHitTest(generationMatches: Bool, mouseAtHitTestStart: CGPoint,
                                             mouseNow: CGPoint) -> Bool {
        generationMatches && mouseNow != mouseAtHitTestStart
    }

    /// The bar's place: centred on the pointer along the window's top edge, just inside the
    /// window, and kept within it.
    static func barFrame(for frame: Rect, size: CGSize, pointerX: CGFloat) -> Rect {
        let inset: CGFloat = 4
        let lowest = frame.minX + inset, highest = max(lowest, frame.maxX - inset - size.width)
        let x = min(max(pointerX - size.width / 2, lowest), highest)
        return Rect(topLeftX: x, topLeftY: frame.minY + inset, width: size.width, height: size.height)
    }

    /// The actions offered for a window. `shortcut` is the plain command a binding would run,
    /// so the bar can print its configured keys.
    static func actions(for window: Window) -> [HoverBarAction] {
        let id = window.windowId
        if window.isFullscreen {
            return [HoverBarAction(title: "Exit Fullscreen", symbol: "arrow.down.right.and.arrow.up.left", command: "fullscreen off --window-id \(id)", shortcut: "fullscreen")]
        }
        if runtime.scratchpad.presentedWorkspace(for: window) != nil {
            // `stash --window-id` on the shown window tiles that exact window
            // here (multi-display safe); the hint shows the tile-here binding,
            // which does the same on the focused workspace.
            return [
                HoverBarAction(title: "Tile Here", symbol: "rectangle.split.2x1",
                               command: "scratchpad stash --window-id \(id)", shortcut: "scratchpad tile-here"),
                HoverBarAction(title: "Hide Scratchpad", symbol: "archivebox",
                               command: "scratchpad toggle", shortcut: "scratchpad toggle"),
            ]
        }
        if window.parent is Workspace {
            var actions = [HoverBarAction(title: "Tile", symbol: "rectangle.split.2x1", command: "layout tiling --window-id \(id)", shortcut: "layout floating tiling")]
            if let stash = stashAction(for: window) { actions.append(stash) }
            actions.append(sendToAction(for: window))
            return actions
        }
        var actions: [HoverBarAction] = []
        if window.nodeWorkspace?.arrangement == .master {
            actions.append(HoverBarAction(title: "Swap with Master", symbol: "rectangle.lefthalf.inset.filled", command: "swap-with-master --window-id \(id)", shortcut: "swap-with-master"))
        }
        actions.append(HoverBarAction(title: "Fullscreen", symbol: "arrow.up.left.and.arrow.down.right", command: "fullscreen --window-id \(id)", shortcut: "fullscreen"))
        actions.append(HoverBarAction(title: "Float", symbol: "macwindow.on.rectangle", command: "layout floating tiling --window-id \(id)", shortcut: "layout floating tiling"))
        actions.append(swapAction(for: window))
        if let stash = stashAction(for: window) { actions.append(stash) }
        actions.append(sendToAction(for: window))
        return actions
    }

    private static func swapAction(for window: Window) -> HoverBarAction {
        let choices = ["left", "down", "up", "right"].map { direction in
            HoverBarChoice(title: direction.capitalized,
                           commands: ["swap --window-id \(window.windowId) \(direction)"])
        }
        return HoverBarAction(title: "Swap", symbol: "arrow.left.arrow.right", command: "",
                              shortcut: "swap", choices: choices)
    }

    private static func stashAction(for window: Window) -> HoverBarAction? {
        guard runtime.scratchpad.canStash(window) else { return nil }
        return HoverBarAction(title: "Stash Window", symbol: "archivebox",
                              command: "scratchpad stash --window-id \(window.windowId)", shortcut: "scratchpad stash")
    }

    /// A menu of the workspaces, and the other displays, to send the window to. A floating
    /// window is tiled where it lands, so it joins the layout there.
    static func sendToAction(for window: Window) -> HoverBarAction {
        let id = window.windowId
        let tile = window.parent is Workspace ? ["layout tiling --window-id \(id)"] : []
        var choices = menuWorkspaceTargets().map { workspace, target in
            HoverBarChoice(title: menuWorkspaceTitle(workspace),
                           commands: ["move-node-to-workspace --window-id \(id) \(settingsQuotedString(target))"] + tile,
                           isCurrent: workspace == window.nodeWorkspace)
        }
        let here = window.nodeWorkspace?.workspaceMonitor
        let others = sortedMonitors.enumerated().filter { $0.element.rect.topLeftCorner != here?.rect.topLeftCorner }
        if !others.isEmpty {
            choices.append(.separator)
            choices += others.map { index, monitor in
                HoverBarChoice(title: monitor.name, commands: ["move-node-to-monitor --window-id \(id) \(index + 1)"] + tile)
            }
        }
        return HoverBarAction(title: "Send Window To", symbol: "arrow.right.square", command: "", shortcut: "move-node-to-workspace", choices: choices)
    }

    /// Hint cache: building `ActionMenuBindings` snapshots and sorts every
    /// binding in the mode, and the Tabbed workspace bar asks for three
    /// hints on every refresh session. Keyed by mode + config revision, so
    /// a reload or mode switch recomputes; nothing else can change a hint.
    @MainActor private static var shortcutHintCache: [String: String?] = [:]
    @MainActor private static var shortcutHintCacheKey: String = ""

    /// The configured keys for an action in the current mode, as macOS menus print them.
    static func shortcutHint(for action: HoverBarAction) -> String? {
        let cacheKey = "\(activeMode ?? "")|\(runtime.publicState.configRevision)"
        if cacheKey != shortcutHintCacheKey {
            shortcutHintCacheKey = cacheKey
            shortcutHintCache = [:]
        }
        if let cached = shortcutHintCache[action.shortcut] { return cached }
        let hint: String? = {
            guard case .cmd(let command) = parseCommand(action.shortcut) else { return nil }
            var bindings = ActionMenuBindings(mode: activeMode.flatMap { config.modes[$0] })
            return bindings.bindings(for: command).first.map(shortcutHintText)
        }()
        shortcutHintCache[action.shortcut] = .some(hint)
        return hint
    }

    static func target(_ window: Window, at point: CGPoint, nativeFrame: CGRect) -> Rect? {
        guard isEligible(window) else { return nil }
        let frame = Rect(topLeftX: nativeFrame.minX, topLeftY: nativeFrame.minY,
                         width: nativeFrame.width, height: nativeFrame.height)
        return triggerZone(for: frame).contains(point) ? frame : nil
    }

    private static func isEligible(_ window: Window) -> Bool {
        (window.parent is TilingContainer || window.parent is Workspace) &&
            WindowPresentation(window).workspace?.isVisible == true &&
            !window.isHiddenInCorner && !window.isInactiveWindowTab &&
            !window.isConcealedByScrolling
    }

    func modifiersChanged(_ flags: NSEvent.ModifierFlags) {
        // `off` only disables the hold chord; the hover dwell below is a
        // separate feature and must keep working with the default config.
        let hold = runtime.configuration.value.windowActionsHold
        if hold == .off, holdStarted == nil { chordWasDown = false; return }
        let down = hold.matches(flags)
        defer { chordWasDown = down }
        guard down else { endHold(); return }
        guard !chordWasDown else { return }
        holdStarted = .now
        pointerMoved(normalizeAppKitScreenPoint(NSEvent.mouseLocation))
    }

    func endHold() {
        guard holdStarted != nil else { return }
        holdStarted = nil
        if isMenuOpen {
            hideAfterMenu = true
        } else { hide() }
    }

    private var canShow: Bool {
        TrayMenuModel.shared.isEnabled && !isLeftMouseButtonDown && !isMouseManipulationActive &&
            !WindowBorderController.shared.isMissionControlActive
    }

    private func updateHeldTarget(_ point: CGPoint, started: ContinuousClock.Instant) {
        schedulePending(deadline: started + .milliseconds(150), point: point, holdStarted: started)
    }

    /// Moves the shared deadline; spawns the task only when none is running.
    private func schedulePending(deadline: ContinuousClock.Instant, point: CGPoint,
                                 holdStarted: ContinuousClock.Instant?) {
        pendingDeadline = deadline
        pendingPoint = point
        pendingHoldStarted = holdStarted
        pendingGeneration &+= 1
        guard pending == nil else { return }
        hoverBarLog.debug("schedule \(holdStarted == nil ? "dwell" : "hold", privacy: .public)")
        pending = Task { @MainActor [weak self] in
            await self?.runPending()
        }
    }

    private func runPending() async {
        while let deadline = pendingDeadline {
            try? await Task.sleep(until: deadline, clock: .continuous)
            if Task.isCancelled { return }
            // A newer event pushed the deadline out while we slept: keep
            // waiting on the same task instead of firing early.
            if let current = pendingDeadline, current > .now { continue }
            let generation = pendingGeneration
            let point = pendingPoint
            let hold = pendingHoldStarted
            pendingDeadline = nil
            if let hold {
                await fireHeldTarget(point: point, started: hold, generation: generation)
            } else {
                await fireHover(point: point, generation: generation)
            }
            if Task.isCancelled { return }
            // Events that arrived during the hit test armed a new deadline;
            // loop around and wait for it on this same task.
            if pendingDeadline == nil { break }
        }
        pending = nil
    }

    private func fireHeldTarget(point: CGPoint, started: ContinuousClock.Instant, generation: Int) async {
        guard canShow, holdStarted == started else {
            hoverBarLog.debug("fire hold dropped: cannot show or hold ended")
            return
        }
        let hit = await PointerFocusNativeHitTester.shared.window(at: point)
        guard generation == pendingGeneration, canShow, holdStarted == started else {
            hoverBarLog.debug("fire hold dropped: superseded during hit test")
            return
        }
        let hovered = hit.flatMap { Window.get(byId: $0.id) }.flatMap { Self.isEligible($0) ? $0 : nil }
        guard let window = hovered ?? focus.windowOrNil, Self.isEligible(window) else { hide(); return }
        let frame: Rect
        if hovered != nil, let native = hit?.frame {
            frame = Rect(topLeftX: native.minX, topLeftY: native.minY, width: native.width, height: native.height)
        } else if let actual = runtime.windowServer.frame(window.windowId) {
            frame = Rect(topLeftX: actual.minX, topLeftY: actual.minY, width: actual.width, height: actual.height)
        } else { hide(); return }
        guard shown != window.windowId else { return }
        show(for: window, frame: frame, pointerX: point.x)
    }

    private func fireHover(point: CGPoint, generation: Int) async {
        let now = normalizeAppKitScreenPoint(NSEvent.mouseLocation)
        let hit = await PointerFocusNativeHitTester.shared.window(at: now)
        let current = normalizeAppKitScreenPoint(NSEvent.mouseLocation)
        if Self.shouldRetryHoverAfterHitTest(generationMatches: generation == pendingGeneration,
                                             mouseAtHitTestStart: now, mouseNow: current) {
            // The pointer drifted during the hit test and no event re-armed
            // the dwell (e.g. the move was a stationary repeat against the
            // in-flight fire). Arm a fresh dwell at the current point
            // instead of dropping the hover until the next movement.
            hoverBarLog.debug("fire dwell retry: mouse moved during hit test")
            schedulePending(deadline: .now + Self.dwell, point: current, holdStarted: nil)
            return
        }
        guard generation == pendingGeneration else {
            hoverBarLog.debug("fire dwell dropped: superseded during hit test")
            return
        }
        guard TrayMenuModel.shared.isEnabled, !isLeftMouseButtonDown, !isMouseManipulationActive,
              let hit, let window = Window.get(byId: hit.id),
              let frame = Self.target(window, at: now, nativeFrame: hit.frame) else {
            hoverBarLog.debug("fire dwell dropped: cannot show or not on a top edge")
            return
        }
        show(for: window, frame: frame, pointerX: now.x)
    }

    func pointerMoved(_ point: CGPoint) {
        // The pointer is on a menu this bar opened: leave the bar until the menu closes.
        if isMenuOpen { return }
        if let started = holdStarted {
            guard canShow else { endHold(); return }
            if shown != nil, panelRect.contains(point) { return }
            updateHeldTarget(point, started: started)
            return
        }
        // Over the bar, a press is a click on it.
        if shown != nil, panelRect.insetBy(dx: -12, dy: -12).contains(point) { return }
        guard TrayMenuModel.shared.isEnabled, !isLeftMouseButtonDown, !isMouseManipulationActive else { return hide() }
        if shown != nil { hide() }
        // Re-arming the dwell is now just a deadline write on the shared
        // task; a stationary repeat event needs not even that, as long as a
        // deadline is still armed. During an in-flight fire it is not, and
        // skipping would lose the dwell entirely.
        // A pause nowhere near a top edge cannot show the bar: do not arm
        // the dwell (and its wakeup + native hit test) for it. A dwell armed
        // inside a zone is dropped when the pointer leaves every zone.
        guard Self.shouldArmHoverDwell(point: point, zones: cachedTriggerZones) else {
            if pending != nil, pendingHoldStarted == nil { cancelPending() }
            return
        }
        if Self.shouldSkipStationaryRepeat(hasPendingTask: pending != nil,
                                           hasPendingDeadline: pendingDeadline != nil,
                                           isHoldPending: pendingHoldStarted != nil,
                                           pendingPoint: pendingPoint, point: point) { return }
        schedulePending(deadline: .now + Self.dwell, point: point, holdStarted: nil)
    }

    private var panelRect: CGRect {
        let frame = panel.frame
        return CGRect(x: frame.minX, y: mainMonitor.height - frame.maxY, width: frame.width, height: frame.height)
    }

    private func show(for window: Window, frame: Rect, pointerX: CGFloat) {
        hoverBarLog.debug("show window \(window.windowId, privacy: .public)")
        let id = window.windowId
        let actions = Self.actions(for: window)
        let size = panel.configure(actions, hints: actions.map(Self.shortcutHint)) { [weak self] commands in
            self?.hide()
            // Act as a click on the window would: focus (and raise) it first, so a window
            // floated from the bar is not left behind the tiles it came from.
            guard let token: RunSessionGuard = .isServerEnabled,
                  case .cmd(let raise) = parseCommand(["focus", "--window-id", String(id)]) else { return }
            let parsed = commands.compactMap { command -> (any Command)? in
                if case .cmd(let parsed) = parseCommand(command) { parsed } else { nil }
            }
            guard parsed.count == commands.count else { return }
            let actionSequence = parsed.first is ScratchpadCommand ? parsed : [raise] + parsed
            Task { @MainActor in
                await runUnattendedLightSession(.menuBarButton, token, shouldSchedulePostRefresh: true) {
                    let result = try await actionSequence.runCmdSeq(.defaultEnv, .emptyStdin)
                    showShortcutFailure("Hover bar", result)
                }
            }
        }
        var bar = Self.barFrame(for: frame, size: size, pointerX: pointerX)
        if holdStarted != nil {
            let area = frame.center.monitorApproximation.visibleRect
            bar = Rect(topLeftX: max(area.minX, min(bar.minX, area.maxX - size.width)),
                       topLeftY: max(area.minY, min(bar.minY, area.maxY - size.height)),
                       width: size.width, height: size.height)
        }
        panel.setFrame(CGRect(x: bar.minX, y: mainMonitor.height - bar.maxY, width: bar.width, height: bar.height), display: true)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        shown = window.windowId
        if escapeMonitor == nil {
            escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53 else { return }
                Task { @MainActor in self?.hide() }
            }
        }
    }

    private func cancelPending() {
        pendingGeneration &+= 1
        pendingDeadline = nil
        pending?.cancel()
        pending = nil
    }

    func hide() {
        cancelPending()
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
        guard shown != nil else { return }
        hoverBarLog.debug("hide")
        shown = nil
        panel.orderOut(nil)
    }
}
