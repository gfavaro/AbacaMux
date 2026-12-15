import AppKit
import Common
import HotKey
import PrivateApi

/// How long the pointer rests on a tile before Labs focus-follows-mouse
/// focuses it. Short enough to feel like focus follows the pointer,
/// long enough that passing across tiles never fires (the candidate is
/// keyed to the exact resting point, so transit keeps re-arming).
let focusFollowsMouseDwellMs = 150

/// Only real pointer movement arms the dwell. Scrolling does not move
/// the pointer; a click or release is already an intentional focus act
/// (and a menu closing under a stationary pointer must not steal focus
/// 150ms later); drags hold a button, which is an exception anyway.
/// The hover bar is different: a scroll tick is still pointer activity
/// there (see onPointerActivity).
func shouldScheduleFocusFollowsMouse(for eventType: NSEvent.EventType) -> Bool {
    eventType == .mouseMoved
}

func shouldRefreshAfterGlobalMouseUp(hitWindowId: UInt32?, managedWindowIds: Set<UInt32>) -> Bool {
    guard let hitWindowId else { return true }
    return !managedWindowIds.contains(hitWindowId)
}

enum GlobalObserver {
    @MainActor private static var isInitialized = false
    @MainActor private static var notificationObserverTokens: [NSObjectProtocol] = []
    @MainActor private static var eventMonitorTokens: [Any] = []
    @MainActor private static var focusFollowsMouseTask: Task<Void, Never>?
    @MainActor private static var mouseUpTask: Task<Void, Never>?

    @MainActor
    static func desktopWorkspaceToFocus(at point: CGPoint) -> Workspace? {
        let monitor = point.monitorApproximation
        // Exclude menu bar, Dock and points outside the desktop. Their clicks
        // must not select the workspace on another monitor.
        guard monitor.visibleRect.contains(point), monitor.activeWorkspace != focus.workspace else { return nil }
        return monitor.activeWorkspace
    }

    private static func onNotif(_ notification: Notification) {
        // Third line of defence against lock screen window. See: closedWindowsCache
        // Second and third lines of defence are technically needed only to avoid potential flickering
        if isLockScreenApp(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication) {
            return
        }
        let notifName = notification.name.rawValue
        let terminatedPid = notification.name == NSWorkspace.didTerminateApplicationNotification
            ? (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier : nil
        Task { @MainActor in
            if let terminatedPid {
                windowLifecycleChanges.notify()
                MacApp.registrationRetries.cancel(pid: terminatedPid)
                WindowDetectionOperations.shared.cancel(pid: terminatedPid)
                rememberClosedWindowsOfTerminatedApp(pid: terminatedPid)
            }
            if notifName == NSWorkspace.activeSpaceDidChangeNotification.rawValue {
                // A native Space slide lands windows under a pointer that
                // never moved: suppress Labs focus-follows-mouse until it
                // really moves, exactly like a keyboard switch.
                GlobalObserver.cancelFocusFollowsMouse()
                FocusFollowsMouseController.shared.suppress(untilPointerMovesFrom: mouseLocation)
            }
            // Reset at the source, before the enabled check: a wake or unlock
            // while tiling is paused still invalidates drift evidence, and
            // the refresh that follows must re-park, not abandon, windows.
            if let reason = RefreshSessionEvent.globalObserver(notifName).parkingExemptionResetReason {
                MacWindow.resetAllParkingExemptions(reason: reason)
            }
            if !TrayMenuModel.shared.isEnabled { return }
            if notifName == NSWorkspace.didActivateApplicationNotification.rawValue {
                scheduleRefreshSession(.globalObserver(notifName), optimisticallyPreLayoutWorkspaces: true)
            } else {
                scheduleRefreshSession(.globalObserver(notifName))
            }
        }
    }

    private static func onHideApp(_ notification: Notification) {
        let notifName = notification.name.rawValue
        Task { @MainActor in
            guard let token: RunSessionGuard = .isServerEnabled else { return }
            await runUnattendedLightSession(.globalObserver(notifName), token) {
                if config.automaticallyUnhideMacosHiddenApps {
                    if let w = prevFocus?.windowOrNil,
                       w.macAppUnsafe.isHidden,
                       // "Hide others" (cmd-alt-h) -> don't force focus
                       // "Hide app" (cmd-h) -> force focus
                       MacApp.allAppsMap.values.count(where: { $0.nsApp.isHidden }) == 1
                    {
                        // Force focus
                        _ = w.focusWindow()
                        w.nativeFocus()
                    }
                    for app in MacApp.allAppsMap.values {
                        app.nsApp.unhide()
                    }
                }
            }
        }
    }

    // NSEvent monitor callbacks arrive on the main thread. Running their bodies synchronously
    // instead of spawning a Task avoids an allocation + run-loop hop per input event — pointer
    // events fire at 60-120Hz, so the Task-per-event pattern adds constant latency and churn.
    private static func runOnMainActor(_ body: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(body)
        } else {
            Task { @MainActor in body() }
        }
    }

    private static func onKeyDown(_ event: NSEvent) {
        runOnMainActor {
            WorkspaceSwipeController.shared.cancelGesture()
            noteTapBindingKeyDown()
            WindowHoverBar.shared.endHold()
        }
    }


    private static func onFlagsChanged(_ event: NSEvent) {
        let keyCode = event.keyCode
        let modifierFlags = event.modifierFlags
        runOnMainActor {
            noteTapBindingFlagsChanged(keyCode: keyCode, modifierFlags: modifierFlags)
            WindowHoverBar.shared.modifiersChanged(modifierFlags)
        }
    }

    private static func onPointerActivity(_ event: NSEvent) {
        let eventType = event.type
        let isLeftMouseDownEvent = eventType == .leftMouseDown
        let isClick = event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown
        let timestamp = event.timestamp
        let screenPoint = NSEvent.mouseLocation
        let point = normalizeAppKitScreenPoint(screenPoint)
        runOnMainActor {
            if isClick {
                WorkspaceSwipeController.shared.cancelGesture()
                }
            MousePointerTracker.shared.note(point: point, timestamp: timestamp)
            // Scrolling does not move the pointer, so it must not re-arm the
            // focus-follows-mouse dwell. The hover bar must still see it:
            // resting on the top edge while scrolling is exactly how the bar
            // is summoned, and if the previous dwell already fired (or was
            // dropped) a scroll tick is the only activity left to re-arm it.
            // Its stationary-repeat guard keeps this to a field write at most.
            // Tap-cancellation below keeps seeing scroll events, as before.
            WindowHoverBar.shared.pointerMoved(point)
            if shouldScheduleFocusFollowsMouse(for: eventType) {
                scheduleFocusFollowsMouse(point: point, timestamp: timestamp)
            }
            if isLeftMouseDownEvent {
                Task { @MainActor in
                    await WindowMouseInteractionDriver.shared.capturePendingResizeCandidate()
                }
            }
            noteTapBindingKeyDown()
        }
    }

    @MainActor
    static func cancelFocusFollowsMouse() {
        FocusFollowsMouseController.shared.cancel()
        focusFollowsMouseTask?.cancel()
        focusFollowsMouseTask = nil
    }

    /// The exception list, read live: Labs off, app disabled, any held
    /// mouse button, window manipulation, Mission Control / App Exposé /
    /// Show Desktop (the WindowManager overlay detection borders use),
    /// the Mapa, an open menu (tray or HoverBar; other apps' menus block
    /// at fire time through the native hit test), and AbacaMux's own
    /// surfaces under the pointer (Settings, HUD/pill, HoverBar, strip
    /// map). Menu bar and Dock are excluded by the visible rect, floats
    /// and ScratchPad by candidate/target eligibility.
    @MainActor
    private static func focusFollowsMouseGuards(at point: CGPoint) -> FocusFollowsMouseGuards {
        FocusFollowsMouseGuards(
            labsEnabled: runtime.configuration.value.labsFocusFollowsMouseEnabled,
            appEnabled: TrayMenuModel.shared.isEnabled,
            anyMouseButtonDown: isAnyMouseButtonDown,
            mouseManipulationActive: isMouseManipulationActive,
            missionControlActive: WindowBorderController.shared.isMissionControlActive,
            mapaActive: MapaPanel.shared.isMapaActive,
            menuOpen: NativeActionMenu.shared.isMenuOpen
                || WindowHoverBar.shared.isMenuOpenForPointerFocus,
            ownSurfaceUnderPointer: ownSurfaceBlocksPointerFocus(at: point),
        )
    }

    @MainActor
    private static func scheduleFocusFollowsMouse(point: CGPoint, timestamp: TimeInterval) {
        // Cheap guards first, reading the stored config field in place
        // instead of copying the whole Config struct per pointer event.
        // With Labs off (the default) this is the entire per-event cost:
        // no candidate lookup, no cancel churn once nothing is pending.
        guard TrayMenuModel.shared.isEnabled,
              runtime.configuration.value.labsFocusFollowsMouseEnabled else {
            if focusFollowsMouseTask != nil || FocusFollowsMouseController.shared.candidate != nil {
                cancelFocusFollowsMouse()
            }
            return
        }
        guard focusFollowsMouseGuards(at: point).allowsPointerFocus,
              let window = pointerFocusCandidate(at: point) else {
            cancelFocusFollowsMouse()
            return
        }
        let controller = FocusFollowsMouseController.shared
        let previous = controller.candidate
        _ = controller.notePointer(windowId: window.windowId, point: point, timestamp: timestamp)
        // Suppressed (stationary after a keyboard switch / warp): no
        // candidate, no timer, until the pointer really moves.
        guard controller.candidate != nil else {
            focusFollowsMouseTask?.cancel()
            focusFollowsMouseTask = nil
            return
        }
        if previous == controller.candidate, focusFollowsMouseTask != nil { return }
        focusFollowsMouseTask?.cancel()
        let dwell = focusFollowsMouseDwellMs
        focusFollowsMouseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(dwell))
            guard !Task.isCancelled,
                  focusFollowsMouseGuards(at: point).allowsPointerFocus,
                  let ready = FocusFollowsMouseController.shared.isReady(dwell: Double(dwell) / 1000, timestamp: ProcessInfo.processInfo.systemUptime),
                  ready == window.windowId else { return }
            let id = await PointerFocusNativeHitTester.shared.windowId(at: point)
            guard !Task.isCancelled,
                  focusFollowsMouseGuards(at: point).allowsPointerFocus,
                  let target = pointerFocusTarget(at: point, frontmostWindowId: id),
                  target != focus.windowOrNil else { return }
            _ = target.focusWindow()
            target.nativeFocus()
            FocusFollowsMouseController.shared.markFocused(target.windowId)
        }
    }

    @MainActor
    static func initObserver() {
        guard !isInitialized else { return }
        isInitialized = true
        WindowBorderController.shared.startMissionControlMonitoring()
        WindowBorderController.shared.startColorMonitoring()
        if !winmux_watch_window_closures({ windowId in
            Task { @MainActor in
                guard let window = MacWindow.allWindowsMap[windowId] else {
                    invalidateClosedWindowsCacheForNativeClosure(windowId)
                    return
                }
                let app = window.macApp
                window.garbageCollect(skipClosedWindowsCache: false)
                invalidateClosedWindowsCacheForNativeClosure(windowId)
                try? await app.unregisterDestroyedWindow(windowId)
                scheduleRefreshSession(.globalObserver("nativeWindowClosed"))
            }
        }) {
            print("AbacaMux: WindowServer close notifications unavailable; using AX fallback")
        }
        WorkspaceGestureCoordinator.shared.syncConfiguration()

        let nc = NSWorkspace.shared.notificationCenter
        notificationObserverTokens.append(nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main, using: onNotif))
        notificationObserverTokens.append(nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main, using: onNotif))
        notificationObserverTokens.append(nc.addObserver(forName: NSWorkspace.didHideApplicationNotification, object: nil, queue: .main, using: onHideApp))
        notificationObserverTokens.append(nc.addObserver(forName: NSWorkspace.didUnhideApplicationNotification, object: nil, queue: .main, using: onNotif))
        notificationObserverTokens.append(nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main, using: onNotif))
        notificationObserverTokens.append(nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: onNotif))
        notificationObserverTokens.append(nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: onNotif))
        notificationObserverTokens.append(nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main, using: onNotif))
        // Behind the lock screen apps report no windows, and screens wake before the unlock, so a
        // AbacaMux launched while locked would leave every other app's windows unmanaged and parked.
        notificationObserverTokens.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(screenIsUnlockedNotificationName), object: nil, queue: .main, using: onNotif))
        notificationObserverTokens.append(nc.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { _ in
            runOnMainActor { persistFrozenWorldBeforePowerOff() }
        })
        for name in [NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            notificationObserverTokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == "com.apple.systempreferences" else { return }
                runOnMainActor { WorkspaceGestureCoordinator.shared.systemSettingsDeactivated() }
            })
        }

        retainEventMonitor(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in
            // todo reduce number of refreshSession in the callback
            //  resetManipulatedWithMouseIfPossible might call its own refreshSession
            //  The end of the callback calls refreshSession
            runOnMainActor {
                // One in-flight mouse-up at a time: a rapid second click cancels
                // the first instead of completing out of order against fresh
                // mouse locations read after awaits below.
                mouseUpTask?.cancel()
                mouseUpTask = runtime.task {
                guard let token: RunSessionGuard = .isServerEnabled else { return }
                await resetManipulatedWithMouseIfPossible()
                let mouseLocation = mouseLocation
                if let workspace = desktopWorkspaceToFocus(at: mouseLocation) {
                    await runUnattendedLightSession(.globalObserverLeftMouseUp, token) {
                        workspace.focusWorkspace()
                    }
                } else {
                    // A click in a managed app window is already covered by that app's AX
                    // lifecycle notifications. Avoid a workspace-wide reconciliation for
                    // ordinary content clicks (which can dismiss native menus and popovers).
                    // Keep the fallback when the hit target is unknown or unmanaged so
                    // delayed window creation and other desktop changes are still discovered.
                    let point = normalizeAppKitScreenPoint(NSEvent.mouseLocation)
                    let hitWindowId = await PointerFocusNativeHitTester.shared.windowId(at: point)
                    let managedWindowIds = Set(MacWindow.allWindowsMap.keys)
                    if shouldRefreshAfterGlobalMouseUp(hitWindowId: hitWindowId,
                                                       managedWindowIds: managedWindowIds) {
                        scheduleRefreshSession(.globalObserverLeftMouseUp)
                    }
                }
                }
            }
        })

        retainEventMonitor(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { event in
            let timestamp = event.timestamp
            let point = normalizeAppKitScreenPoint(NSEvent.mouseLocation)
            runOnMainActor {
                MousePointerTracker.shared.note(point: point, timestamp: timestamp)
                refreshPendingWindowDragIntentFromGlobalMouseDrag()
            }
        })

        let pointerActivityMask: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .scrollWheel,
        ]
        retainEventMonitor(NSEvent.addGlobalMonitorForEvents(matching: pointerActivityMask, handler: onPointerActivity))
        retainEventMonitor(NSEvent.addLocalMonitorForEvents(matching: pointerActivityMask) { event in
            onPointerActivity(event)
            return event
        })

        installKeyboardMonitors()
    }

    @MainActor
    private static func installKeyboardMonitors() {
        retainEventMonitor(NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: onFlagsChanged))
        retainEventMonitor(NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            onFlagsChanged(event)
            return event
        })

        // Sequence bindings are matched in the consuming event tap
        // (SideFilteredHotkeys), not here: a global monitor cannot consume,
        // so sequence keys typed into the focused app, and matching in both
        // places would advance a sequence twice for one keypress.
        retainEventMonitor(NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: onKeyDown))
        retainEventMonitor(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            onKeyDown(event)
            if event.modifierFlags.contains(.control), event.keyCode == 34 {
                return nil // consume the event
            }
            return event
        })
    }

    @MainActor private static func retainEventMonitor(_ monitor: Any?) {
        guard let monitor else { return }
        eventMonitorTokens.append(monitor)
    }
}
