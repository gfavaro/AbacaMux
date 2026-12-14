import Common
import Foundation

/// One window's observed native fullscreen/minimized state, with the
/// generation token captured before the read. The token is what makes a
/// prefetched observation safe to consume late: if an AX event invalidated
/// the window's native state after the token was captured, the observation
/// is stale and the consumer re-reads instead of mutating from it.
private struct NativeStateObservation: Sendable {
    let token: Generation
    let full: Bool
    let mini: Bool
}

@MainActor
func normalizeLayoutReason() async throws {
    try await measuredRuntimeStage(.normalizeLayoutReason) {
        try await performNormalizeLayoutReason()
    }
}

/// Native-state reads for every workspace start together, so one slow app
/// cannot delay the reads behind it; the mutations that consume them still
/// run workspace by workspace, window by window, in the order they always
/// have. See `OrderedConcurrentPrefetch` and ADR-019.
@MainActor
private func performNormalizeLayoutReason() async throws {
    let groups: [(workspace: Workspace, windows: [Window])] =
        Workspace.all.map { (workspace: $0, windows: $0.allLeafWindowsRecursive) } +
        [(workspace: focus.workspace,
          windows: macosMinimizedWindowsContainer.children.filterIsInstance(of: Window.self))]

    let prefetch = OrderedConcurrentPrefetch<ObjectIdentifier, NativeStateObservation?>()
    defer { prefetch.cancelAll() }
    var cached: [ObjectIdentifier: NativeStateObservation] = [:]
    for window in groups.flatMap(\.windows) {
        let key = ObjectIdentifier(window)
        if let full = window.lastKnownNativeFullscreen, let mini = window.lastKnownNativeMinimized {
            // First sighting wins, matching the one-read-per-window rule for
            // a window that appears in two groups of the same pass.
            if cached[key] == nil, !prefetch.hasPrefetched(key) {
                cached[key] = NativeStateObservation(token: window.nativeStateObservationToken(), full: full, mini: mini)
            }
        } else {
            prefetch.prefetch(key) {
                let token = window.nativeStateObservationToken()
                guard let state = try await window.readNativeState(),
                      token == window.nativeStateObservationToken() else { return nil }
                window.recordObservedNativeState(fullscreen: state.fullscreen, minimized: state.minimized, token: token)
                return NativeStateObservation(token: token, full: state.fullscreen, mini: state.minimized)
            }
        }
    }

    for group in groups {
        try checkCancellation()
        var states: [NativeStateObservation?] = []
        states.reserveCapacity(group.windows.count)
        for window in group.windows {
            let key = ObjectIdentifier(window)
            if let observation = cached[key] {
                states.append(observation)
            } else {
                states.append(try await prefetch.value(for: key) ?? nil)
            }
        }
        try await normalizeLayoutReason(workspace: group.workspace, windows: group.windows, states: states)
    }
    try await validateStillPopups()
}

@MainActor
private func validateStillPopups() async throws {
    try await measuredRuntimeStage(.popupValidation) {
        let popups = macosPopupWindowsContainer.children.compactMap { $0 as? MacWindow }.filter { !$0.isIgnoredByRule }
        // Heuristic reads overlap across apps; the relayout/detection
        // mutations below still run one popup at a time, in container order.
        let prefetch = OrderedConcurrentPrefetch<ObjectIdentifier, Bool>()
        defer { prefetch.cancelAll() }
        for popup in popups {
            prefetch.prefetch(ObjectIdentifier(popup)) {
                try await popup.isWindowHeuristic(getWindowLevel(for: popup.windowId))
            }
        }
        for popup in popups {
            try await skippingUnansweredApp {
                let isWindow = try await prefetch.value(for: ObjectIdentifier(popup)) ?? false
                if isWindow, popup.parent is MacosPopupWindowsContainer {
                    try await WindowDetectionOperations.shared.run(popup) {
                        guard popup.parent is MacosPopupWindowsContainer else { return }
                        try await popup.relayoutWindow(on: focus.workspace)
                        WindowDetectionOperations.shared.resolvedPopup(popup)
                        try await tryOnWindowDetected(popup)
                    }
                }
            }
        }
    }
}

@MainActor
private func normalizeLayoutReason(workspace: Workspace, windows: [Window],
                                   states: [NativeStateObservation?]) async throws {
    for (index, window) in windows.enumerated() {
        try checkCancellation()
        guard window.parent != nil,
              window.nodeWorkspace === workspace || window.parent is MacosMinimizedWindowsContainer else { continue }
        var observation = states[index]
        var hidden = !config.automaticallyUnhideMacosHiddenApps && (window.app as? any WindowApplication)?.isHidden == true
        let willMutate = observation.map { value in
            let unconventional = value.full || value.mini || hidden
            if case .standard = window.layoutReason { return unconventional }
            return !unconventional
        } ?? false
        if willMutate || observation?.token != window.nativeStateObservationToken() {
            let token = window.nativeStateObservationToken()
            let parent = window.parent
            guard let fresh = try await window.readNativeState(), token == window.nativeStateObservationToken(),
                  window.parent === parent else { continue }
            try checkCancellation()
            hidden = !config.automaticallyUnhideMacosHiddenApps && (window.app as? any WindowApplication)?.isHidden == true
            observation = NativeStateObservation(token: token, full: fresh.fullscreen, mini: fresh.minimized)
            window.recordObservedNativeState(fullscreen: fresh.fullscreen, minimized: fresh.minimized, token: token)
        }
        guard let observation else { continue }
        let isMacosFullscreen = observation.full, isMacosMinimized = observation.mini
        let isMacosWindowOfHiddenApp = !isMacosFullscreen && !isMacosMinimized && hidden
        let mru = window.nodeWorkspace?.mostRecentWindowRecursive
        let requestedFocus = captureRequestedFocus()
        defer {
            if captureRequestedFocus() == requestedFocus, let mru, mru !== window, mru.parent != nil {
                mru.markAsMostRecentChild()
            }
        }
        switch window.layoutReason {
            case .standard:
                guard window.parent != nil else { continue }
                switch true {
                    case isMacosFullscreen:
                        window.rememberMacOsLayoutOrigin()
                        window.bind(to: workspace.macOsNativeFullscreenWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
                    case isMacosMinimized:
                        window.rememberNativeMinimizeOrigin()
                        window.bind(to: macosMinimizedWindowsContainer, adaptiveWeight: 1, index: INDEX_BIND_LAST)
                    case isMacosWindowOfHiddenApp:
                        window.rememberMacOsLayoutOrigin()
                        window.bind(to: workspace.macOsNativeHiddenAppsWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
                    default: break
                }
            case .macos(let prevParentKind, let prevWorkspaceName):
                if !isMacosFullscreen && !isMacosMinimized && !isMacosWindowOfHiddenApp {
                    try await exitMacOsNativeUnconventionalState(
                        window: window,
                        prevParentKind: prevParentKind,
                        prevWorkspaceName: prevWorkspaceName,
                        workspace: workspace,
                    )
                }
        }
    }
}

@MainActor
func exitMacOsNativeUnconventionalState(
    window: Window,
    prevParentKind: NonLeafTreeNodeKind,
    prevWorkspaceName: String?,
    workspace fallbackWorkspace: Workspace,
) async throws {
    let paletteDestination = window.isRestoringMinimizedWindow ? window.minimizedOriginWorkspace : nil
    window.layoutReason = .standard
    let workspace = paletteDestination ?? prevWorkspaceName
        .flatMap { Workspace.existing(byName: $0) }
        ?? fallbackWorkspace
    workspace.seedMonitorIfNeeded(fallbackWorkspace.workspaceMonitor)
    switch prevParentKind {
        case .workspace:
            window.bindAsFloatingWindow(to: workspace)
        case .tilingContainer:
            try await window.relayoutWindow(on: workspace, forceTile: true)
        case .macosPopupWindowsContainer: // Since the window was minimized/fullscreened it was mistakenly detected as popup. Relayout the window
            try await window.relayoutWindow(on: workspace)
        case .macosMinimizedWindowsContainer, .macosFullscreenWindowsContainer, .macosHiddenAppsWindowsContainer: // wtf case, should never be possible. But If encounter it, let's just re-layout window
            try await window.relayoutWindow(on: workspace)
    }
}


/// Restore a managed minimized window using the same placement as a native
/// deminiaturize event. The window can close or be reconciled during the AX call.
@MainActor
func restoreMinimizedWindow(_ window: MacWindow) async throws -> Bool {
    guard window.parent is MacosMinimizedWindowsContainer, !window.isRestoringMinimizedWindow else { return false }
    window.isRestoringMinimizedWindow = true
    defer { window.isRestoringMinimizedWindow = false }
    window.invalidateLastKnownNativeState()
    let confirmed = try await window.macApp.restoreNativeMinimizedWindow(window.windowId)
    guard Window.get(byId: window.windowId) === window else { return false }
    // A native deminiaturize event can already have reattached the window.
    guard confirmed || window.toLiveFocusOrNil() != nil else { return false }
    window.invalidateLastKnownNativeState()
    if window.parent is MacosMinimizedWindowsContainer,
       case .macos(let parentKind, let workspaceName) = window.layoutReason {
        try await exitMacOsNativeUnconventionalState(
            window: window, prevParentKind: parentKind, prevWorkspaceName: workspaceName, workspace: focus.workspace,
        )
    }
    return window.toLiveFocusOrNil() != nil
}


extension MacApp {
    func restoreNativeMinimizedWindow(_ windowId: UInt32) async throws -> Bool {
        setNativeMinimized(windowId, false)
        // AX accepts the request before some apps finish the Dock animation.
        // Let AppKit process events between reads and never repeat the write.
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(50))
            do {
                if try await isMacosNativeMinimized(windowId) == false { return true }
            } catch let failure as AXReadFailure where failure.code == .cannotComplete {
                continue
            }
        }
        return false
    }
}
