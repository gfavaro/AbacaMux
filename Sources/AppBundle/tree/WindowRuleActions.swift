import Common

/// Declarative window-rule actions and the manual sticky/ignore toggles.
/// Float reuses the layout command, routing reuses move-node-to-workspace,
/// so declarative and legacy `run` rules share semantics exactly.
@MainActor
func applyDeclarativeWindowRule(_ callback: WindowDetectedCallback, to window: Window, isDialog: Bool) async throws -> Bool {
    // Returns true when the window became ignored: no further rule
    // commands run against an unmanaged window. Dialogs/modals are
    // never ignored or routed — their app blocks on them (issue #23).
    if callback.ignore == true {
        guard !isDialog else { return false }
        window.isIgnoredByRule = true
        window.isSticky = false
        window.bind(to: macosPopupWindowsContainer, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
        return true
    }
    let env = CmdEnv.defaultEnv.copy(\.windowId, window.windowId)
    if let route = callback.routeWorkspace, !isDialog {
        if case .cmd(let command) = parseCommand(["move-node-to-workspace", route]) {
            _ = try await [command].runCmdSeq(env, .emptyStdin)
        }
    }
    if callback.sticky == true {
        window.isSticky = true
        if let workspace = window.nodeWorkspace {
            window.bindAsFloatingWindow(to: workspace)
        }
    } else if let float = callback.float {
        if callback.sticky == false { window.isSticky = false }
        if case .cmd(let command) = parseCommand(float ? "layout floating" : "layout tiling") {
            _ = try await [command].runCmdSeq(env, .emptyStdin)
        }
    } else if callback.sticky == false {
        window.isSticky = false
    }
    return false
}

/// Sticky windows follow a workspace switch on their display: rebind
/// each sticky floating window of the outgoing workspace to the incoming
/// one. Called from the single setActiveWorkspace funnel, so keyboard,
/// Mapa, tray, gesture and CLI switches all carry them.
@MainActor
func carryStickyWindows(from outgoing: Workspace?, to incoming: Workspace) {
    guard let outgoing, outgoing !== incoming else { return }
    for window in outgoing.floatingWindows where window.isSticky {
        window.bindAsFloatingWindow(to: incoming)
    }
}

/// `ctl sticky`: toggle the focused window between sticky-floating and
/// ordinary floating (it stays floating; tile it with layout tiling).
@MainActor
func toggleSticky(_ window: Window) -> Bool {
    guard let workspace = window.nodeWorkspace else { return false }
    window.isSticky.toggle()
    if window.isSticky {
        window.isIgnoredByRule = false
        window.bindAsFloatingWindow(to: workspace)
    }
    return true
}

/// `ctl ignore`: toggle unmanaged. Un-ignoring relayouts the window
/// into the focused workspace through the normal detection path.
@MainActor
func toggleIgnored(_ window: Window) async throws -> Bool {
    if window.isIgnoredByRule {
        window.isIgnoredByRule = false
        try await window.relayoutWindow(on: focus.workspace)
        try await tryOnWindowDetected(window)
        return true
    }
    guard window.nodeWorkspace != nil else { return false }
    window.isIgnoredByRule = true
    window.isSticky = false
    window.bind(to: macosPopupWindowsContainer, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
    return true
}
