import Common
import Foundation

/// Doctor warnings for configuration that parses but is likely to surprise:
/// placement rules fighting restart restoration, mode references that do not
/// exist, modes with no way out, and labels the sidebar ignores. These are warnings, not errors: the config
/// still loads and the rules still run.
func configWarnings(_ config: Config) -> [String] {
    placementRuleWarnings(config)
        + unknownModeWarnings(config)
        + modeExitWarnings(config)
        + numericWorkspaceLabelWarnings(config)
        + legacyProjectCommandWarnings(config)
        + labsWarnings(config)
        + scratchpadWarnings(config)
        + execOnWorkspaceChangeWarnings(config)
        + mapaWarnings(config)
}

/// Bindings/scripts still invoking the removed project commands: they parse
/// and fail with a clear message at press time; doctor names them up front.
private func legacyProjectCommandWarnings(_ config: Config) -> [String] {
    var warnings: [String] = []
    for (context, commands) in allCommandLists(config) {
        for command in commands {
            if command is ProjectCommand {
                warnings.append("\(context) runs 'project', which was removed; there is one flat workspace list — remove the binding")
            } else if command is MoveNodeToProjectCommand {
                warnings.append("\(context) runs 'move-node-to-project', which was removed; use 'move-node-to-workspace' instead")
            }
        }
    }
    return warnings
}

/// Placement rules are only stable when their target workspace is fixed.
/// A numeric target is always a display position (ADR-017): it resolves
/// positionally first, so listing that number in `persistent-workspaces`
/// does not pin the rule to one workspace — positions shift on reorder.
/// An unlisted named workspace can be collected when empty. Such rules
/// fight restart restoration, which already remembers where each window
/// lives. Other relocation commands in a rule have the same problem:
/// restoration places the window, then the rule moves it again.
func placementRuleWarnings(_ config: Config) -> [String] {
    var warnings: [String] = []
    for callback in config.onWindowDetected {
        if let route = callback.routeWorkspace {
            let app = callback.matcher.appId.map { " for app '\($0)'" } ?? ""
            if parsePositiveWorkspaceDisplayIndex(route) != nil {
                warnings.append(
                    "on-window-detected rule\(app) routes windows to workspace '\(route)', a numeric display position that shifts on reorder even when listed in persistent-workspaces; use a named persistent workspace or remove the rule",
                )
            } else if !config.persistentWorkspaces.contains(route) {
                warnings.append(
                    "on-window-detected rule\(app) routes windows to workspace '\(route)', which is not listed in persistent-workspaces; routing targets must be fixed/persistent — pin it in persistent-workspaces or remove the rule",
                )
            }
        }
        for command in callback.rawRun ?? [] {
            let app = callback.matcher.appId.map { " for app '\($0)'" } ?? ""
            if let move = command as? MoveNodeToWorkspaceCommand {
                switch move.args.target.val {
                    case .relative(let nextPrev):
                        warnings.append(
                            "on-window-detected rule\(app) moves windows to the \(nextPrev) workspace, which is not a fixed workspace; add the target to persistent-workspaces or remove the rule",
                        )
                    case .direct(let name) where parsePositiveWorkspaceDisplayIndex(name.raw) != nil:
                        warnings.append(
                            "on-window-detected rule\(app) moves windows to workspace '\(name.raw)', a numeric display position that shifts on reorder even when listed in persistent-workspaces; use a named persistent workspace or remove the rule",
                        )
                    case .direct(let name) where !config.persistentWorkspaces.contains(name.raw):
                        warnings.append(
                            "on-window-detected rule\(app) moves windows to workspace '\(name.raw)', which is not listed in persistent-workspaces; the target is dynamic and can shift or be collected — pin it in persistent-workspaces or remove the rule",
                        )
                    case .direct:
                        break
                }
            } else if let relocation = relocationCommandName(command) {
                warnings.append(
                    "on-window-detected rule\(app) runs '\(relocation)', which relocates windows or switches workspaces on detection and fights restart restoration; remove it from the rule or accept that restored windows will move again",
                )
            }
        }
    }
    return warnings
}

/// Commands that move a window/workspace or switch the visible workspace.
/// In a detection rule they re-run against restored windows, undoing the
/// placement restoration just applied.
private func relocationCommandName(_ command: any Command) -> String? {
    switch command {
        case is MoveNodeToProjectCommand: "move-node-to-project"
        case is MoveNodeToMonitorCommand: "move-node-to-monitor"
        case is MoveWorkspaceToMonitorCommand: "move-workspace-to-monitor"
        case is WorkspaceCommand: "workspace"
        case is SummonWorkspaceCommand: "summon-workspace"
        case is ProjectCommand: "project"
        default: nil
    }
}

/// Every command list in the config, with a human context for warnings.
private func allCommandLists(_ config: Config) -> [(context: String, commands: [any Command])] {
    var lists: [(String, [any Command])] = []
    for (name, mode) in config.modes.sorted(by: { $0.key < $1.key }) {
        for binding in mode.bindings.values.sorted(by: { $0.descriptionWithKeyNotation < $1.descriptionWithKeyNotation }) {
            lists.append(("mode '\(name)' binding '\(binding.descriptionWithKeyNotation)'", binding.commands))
        }
        for binding in mode.tapBindings.values.sorted(by: { $0.descriptionWithKeyNotation < $1.descriptionWithKeyNotation }) {
            lists.append(("mode '\(name)' tap binding '\(binding.descriptionWithKeyNotation)'", binding.commands))
        }
        for binding in mode.sequenceBindings.values.sorted(by: { $0.descriptionWithKeyNotation < $1.descriptionWithKeyNotation }) {
            lists.append(("mode '\(name)' sequence binding '\(binding.descriptionWithKeyNotation)'", binding.commands))
        }
    }
    lists.append(("after-startup-command", config.afterStartupCommand))
    lists.append(("on-focus-changed", config.onFocusChanged))
    lists.append(("on-focused-monitor-changed", config.onFocusedMonitorChanged))
    lists.append(("on-display-changed", config.onDisplayChanged))
    lists.append(("on-mode-changed", config.onModeChanged))
    for callback in config.onWindowDetected {
        let app = callback.matcher.appId.map { " for app '\($0)'" } ?? ""
        lists.append(("on-window-detected rule\(app)", callback.rawRun ?? []))
    }
    return lists
}

private func unknownModeWarnings(_ config: Config) -> [String] {
    var warnings: [String] = []
    for (context, commands) in allCommandLists(config) {
        for command in commands {
            guard let modeCommand = command as? ModeCommand else { continue }
            let target = modeCommand.args.targetMode.val
            // A modeless config keeps its legacy empty `main` (see activateMode).
            if config.modes[target] == nil, !(target == mainModeId && config.modes.isEmpty) {
                warnings.append("\(context) switches to mode '\(target)', which does not exist in the configuration")
            }
        }
    }
    return warnings
}

private func modeExitWarnings(_ config: Config) -> [String] {
    config.modes.sorted(by: { $0.key < $1.key }).compactMap { name, mode in
        guard name != mainModeId, mode.timeoutMs == 0, !mode.exitOnUnboundKey else { return nil }
        let commands = mode.bindings.values.flatMap(\.commands)
            + mode.tapBindings.values.flatMap(\.commands)
            + mode.sequenceBindings.values.flatMap(\.commands)
        let hasExit = commands.contains {
            ($0 as? ModeCommand)?.args.targetMode.val == mainModeId
        }
        return hasExit ? nil
            : "mode '\(name)' has no exit: no 'mode \(mainModeId)' binding, no timeout-ms and exit-on-unbound-key is off"
    }
}

private func numericWorkspaceLabelWarnings(_ config: Config) -> [String] {
    config.legacySidebar.workspaceLabels.sorted(by: { $0.key < $1.key }).compactMap { name, label in
        parsePositiveWorkspaceDisplayIndex(label.trimmingCharacters(in: .whitespacesAndNewlines)) == nil ? nil
            : "workspace-sidebar.workspace-labels.\(name) = '\(label)' is a number alone and is ignored; slot numbers are positional, so the workspace shows its position instead"
    }
}

/// Explicitly disabling Labs while the config still reaches for Scrolling:
/// those bindings/layouts will fail or be ignored, so name it up front.
private func labsWarnings(_ config: Config) -> [String] {
    var warnings: [String] = []
    if config.labs.legacyDisableNativeFullscreen != nil
        || config.labs.legacyNativeFullscreenAllowApps != nil {
        warnings.append("[labs] disable-native-fullscreen / native-fullscreen-allow-apps were removed and are ignored; native fullscreen is shown as its own card in the Mapa (click/Enter goes to its Space, Exit fullscreen on the card undoes it) — remove the keys to silence this")
    }
    guard config.labs.scrollingMinimap == false else { return warnings }
    var uses: [String] = []
    if config.defaultWorkspaceScrolling { uses.append("default-root-container-layout = 'scrolling'") }
    if config.workspaceLayouts.values.contains(where: { $0.defaults.layout == .scrolling }) {
        uses.append("a per-workspace layout = 'scrolling'")
    }
    for (context, commands) in allCommandLists(config) where commands.contains(where: isScrollingLabsCommand) {
        uses.append(context)
    }
    guard !uses.isEmpty else { return warnings }
    return warnings + ["[labs] scrolling-minimap is off but the config uses Scrolling (\(uses.joined(separator: ", "))); those bindings and layouts are inactive until Labs is enabled"]
}

/// Scratchpad wiring: enabled with no binding normally gets the default
/// alt-shift-s injected at parse time, so this warning means that chord
/// was taken (or there is no main mode) and the scratchpad is only
/// reachable from the menu bar / hover bar; bound but disabled fails at
/// press time. Name both up front.
private func scratchpadWarnings(_ config: Config) -> [String] {
    let bound = allCommandLists(config).contains { _, commands in
        commands.contains { $0 is ScratchpadCommand }
    }
    if config.scratchpadEnabled, !bound {
        return ["scratchpad-enabled is on but no binding runs a scratchpad command and alt-shift-s is already taken (or there is no main mode), so the default binding was not added; bind 'scratchpad toggle' or use the menu bar Scratchpad submenu / hover bar Stash"]
    }
    if !config.scratchpadEnabled, bound {
        return ["a binding runs a scratchpad command but scratchpad-enabled is off; the binding will fail until it is enabled in Settings or the menu bar"]
    }
    return []
}

/// `exec-on-workspace-change` is an argv array (AeroSpace style), not a
/// shell line: the first element is executed directly, so a relative name
/// or a missing file fails silently at workspace-change time.
private func execOnWorkspaceChangeWarnings(_ config: Config) -> [String] {
    guard let exec = config.execOnWorkspaceChange.first, !exec.isEmpty else { return [] }
    if !exec.hasPrefix("/") {
        return ["exec-on-workspace-change starts with '\(exec)', which is not an absolute executable path; use e.g. ['/bin/sh', '-c', '...'] (first element is the executable, the rest are its arguments)"]
    }
    if !FileManager.default.isExecutableFile(atPath: exec) {
        return ["exec-on-workspace-change executable '\(exec)' does not exist or is not executable; it will fail silently on workspace change"]
    }
    return []
}


/// Mapa-first migration: the sidebar and the separate palette surface are
/// retired. Legacy `[workspace-sidebar]` keys still parse (labels keep
/// naming workspaces; chrome keys feed the shared theme), and `palette` /
/// `open-sidebar` bindings open the Mapa — doctor says so once, and flags
/// gesture axes that would collide with workspace swipe / Labs scrolling.
func mapaWarnings(_ config: Config) -> [String] {
    var warnings: [String] = []
    if config.legacySidebar.enabled {
        warnings.append("[workspace-sidebar] is legacy: the sidebar surface was retired for the Mapa (mapa-first); its keys are tolerated, workspace-labels still name workspaces, and 'open-sidebar'/'palette' bindings open the Mapa — remove the table or set enabled = false to silence this")
    }
    if config.mapa.gesture != .off {
        let axis = config.mapa.gesture.rawValue
        if config.workspaceSwipe.enabled, config.workspaceSwipe.axis.rawValue == axis {
            warnings.append("[mapa] gesture = '\(axis)' collides with [workspace-swipe] axis = '\(axis)'; workspace swipes keep that axis and the Mapa gesture is inactive — move workspace swipes to the other axis (horizontal workspaces, vertical Mapa, like macOS) or set [mapa] gesture = 'off'")
        }
    }
    if config.mapa.hoverTrigger {
        warnings.append("[mapa] hover-trigger is on but hover wiring is not active yet; open the Mapa with the palette shortcut for now")
    }
    return warnings
}
