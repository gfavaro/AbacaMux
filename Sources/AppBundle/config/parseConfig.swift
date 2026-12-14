import AppKit
import Common
import HotKey
import TOMLKit
import OrderedCollections

@MainActor
func readConfig(forceConfigUrl: URL? = nil) -> Result<(Config, URL), String> {
    let configUrl: URL
    if let forceConfigUrl {
        configUrl = forceConfigUrl
    } else {
        switch findCustomConfigUrl() {
            case .file(let url): configUrl = url
            case .noCustomConfigExists: configUrl = defaultConfigUrl
            case .ambiguousConfigError(let candidates):
                let msg = """
                    Ambiguous config error. Several configs found:
                    \(candidates.map(\.path).joined(separator: "\n"))
                    """
                return .failure(msg)
        }
    }
    let text: String
    do { text = try String(contentsOf: configUrl, encoding: .utf8) }
    catch { return .failure("Failed to read \(configUrl.path): \(error.localizedDescription)") }
    let (parsedConfig, errors) = parseConfig(text)

    if errors.isEmpty {
        return .success((parsedConfig, configUrl))
    } else {
        let msg = """
            Failed to parse \(configUrl.absoluteURL.path)

            \(errors.map(\.description).joined(separator: "\n\n"))
            """
        return .failure(msg)
    }
}

private let keyMappingConfigRootKey = "key-mapping"
private let modeConfigRootKey = "mode"
private let persistentWorkspacesKey = "persistent-workspaces"

// For every new config option you add, think:
// 1. Does it make sense to have different value
// 2. Prefer commands and commands flags over toml options if possible
/// Every root key the configuration accepts; the editor schema must list the same ones.
var configRootKeys: Set<String> { Set(configParser.keys) }

private let configParser: [String: any ParserProtocol<Config>] = [
    "appearance": Parser(\.appearance) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            AppAppearance(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: system, light, dark"))
        }
    },
    "accent-color": Parser(\.accentColor) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            normalizedChromeColorHex($0).map { .success($0) } ?? .failure(.semantic(backtrace, "Use #RRGGBB"))
        }
    },
    "config-version": Parser(\.configVersion, parseConfigVersion),

    "after-startup-command": Parser(\.afterStartupCommand) { parseCommandOrCommands($0).toParsedToml($1) },

    "on-display-changed": Parser(\.onDisplayChanged) { parseCommandOrCommands($0).toParsedToml($1) },
    "on-focus-changed": Parser(\.onFocusChanged) { parseCommandOrCommands($0).toParsedToml($1) },
    "on-mode-changed": Parser(\.onModeChanged) { parseCommandOrCommands($0).toParsedToml($1) },
    "on-focused-monitor-changed": Parser(\.onFocusedMonitorChanged) { parseCommandOrCommands($0).toParsedToml($1) },

    "enable-normalization-flatten-containers": Parser(\.enableNormalizationFlattenContainers, parseBool),
    "enable-normalization-opposite-orientation-for-nested-containers": Parser(\.enableNormalizationOppositeOrientationForNestedContainers, parseBool),

    "default-root-container-layout": Parser(\.defaultRootLayoutChoice, parseDefaultRootLayout),
    "default-root-container-orientation": Parser(\.defaultRootContainerOrientation, parseDefaultContainerOrientation),

    "start-workspaces-on-main-monitor": Parser(\.startWorkspacesOnMainMonitor, parseBool),
    "start-at-login": Parser(\.startAtLogin, parseBool),
    "noop-beep": Parser(\.noopBeep, parseBool),
    "auto-reload-config": Parser(\.autoReloadConfig, parseBool),
    "automatically-unhide-macos-hidden-apps": Parser(\.automaticallyUnhideMacosHiddenApps, parseBool),
    "automatically-tile-new-windows": Parser(\.automaticallyTileNewWindows, parseBool),
    "enable-shake-to-toggle-tiling": Parser(\.enableShakeToToggleTiling, parseBool),
    "window-actions-hold": Parser(\.windowActionsHold) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            WindowActionsHold(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: off, option-shift, control-shift, command-shift"))
        }
    },
    "window-actions-delay-ms": Parser(\.windowActionsDelayMs) { raw, backtrace in
        parseInt(raw, backtrace).filter(.semantic(backtrace, "Must be between 0 and 5000")) { (0 ... 5000).contains($0) }
    },
    "scratchpad-enabled": Parser(\.scratchpadEnabled, parseBool),
    "switch-pill": Parser(\.switchPill) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            SwitchPillMode(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: icons, off"))
        }
    },
    "switch-pill-position": Parser(\.switchPillPosition) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            SwitchPillPosition(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: bottom, top"))
        }
    },
    "switch-pill-size": Parser(\.switchPillSize) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            SwitchPillSize(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: small, medium, large"))
        }
    },
    "focus-follows-mouse": Parser(\.focusFollowsMouse, parseBool),
    "master": Parser(\.master, parseMaster),
    "follow-app-activation": Parser(\.followAppActivation, parseFollowAppActivation),
    persistentWorkspacesKey: Parser(\.persistentWorkspaces, parsePersistentWorkspaces),
    "exec-on-workspace-change": Parser(\.execOnWorkspaceChange, parseArrayOfStrings),
    "exec": Parser(\.execConfig, parseExecConfig),

    keyMappingConfigRootKey: Parser(\.keyMapping, skipParsing(Config().keyMapping)), // Parsed manually
    modeConfigRootKey: Parser(\.modes, skipParsing(Config().modes)), // Parsed manually

    "auto-add-new-windows-to-tab-group": Parser(\.autoAddNewWindowsToTabGroup, parseBool),
    "fullscreen-height": Parser(\.fullscreenHeight, parseFullscreenWidth),
    "fullscreen-width": Parser(\.fullscreenWidth, parseFullscreenWidth),
    "display": Parser(\.displayWindowSettings, parseDisplayWindowSettings),
    "single-window-aspect-ratio": Parser(\.singleWindowAspectRatio, parseSingleWindowAspectRatio),
    "gaps": Parser(\.gaps, parseGaps),
    "workspace-swipe": Parser(\.workspaceSwipe, parseWorkspaceSwipe),
    "scrolling": Parser(\.scrolling, parseScrolling),
    "labs": Parser(\.labs, parseLabs),
    "workspace-sidebar": Parser(\.legacySidebar, parseLegacySidebar),
    "mapa": Parser(\.mapa, parseMapa),
    "menu-bar": Parser(\.menuBar, parseMenuBar),
    "window-tabs": Parser(\.windowTabs, parseWindowTabs),
    "borders": Parser(\.windowBorders, parseWindowBorders),
    "modifiers": Parser(\.modifierSides, parseModifierSides),
    "animations": Parser(\.animations, parseAnimations),
    "workspace": Parser(\.workspaceLayouts, parseWorkspaceLayouts),
    "workspace-to-monitor-force-assignment": Parser(\.workspaceToMonitorForceAssignment, parseWorkspaceToMonitorAssignment),
    "on-window-detected": Parser(\.onWindowDetected, parseOnWindowDetectedArray),

    // Deprecated
]

extension ParsedCmd where T == any Command {
    fileprivate func toEither() -> Parsed<T> {
        return switch self {
            case .cmd(let a):
                a.info.allowInConfig
                    ? .success(a)
                    : .failure("Command '\(a.info.kind.rawValue)' cannot be used in config")
            case .help(let a): .failure(a)
            case .failure(let a): .failure(a)
        }
    }
}

extension Command {
    fileprivate var isMacOsNativeCommand: Bool { // Problem ID-B6E178F2
        self is MacosNativeMinimizeCommand || self is MacosNativeFullscreenCommand
    }
}

func parseCommandOrCommands(_ raw: TOMLValueConvertible) -> Parsed<[any Command]> {
    if let rawString = raw.string {
        return parseCommand(rawString).toEither().map { [$0] }
    } else if let rawArray = raw.array {
        let commands: Parsed<[any Command]> = (0 ..< rawArray.count).mapAllOrFailure { index in
            let rawString: String = rawArray[index].string ?? expectedActualTypeError(expected: .string, actual: rawArray[index].type)
            return parseCommand(rawString).toEither()
        }
        return commands.filter("macos-native-* commands are only allowed to be the last commands in the list") {
            !$0.dropLast().contains(where: { $0.isMacOsNativeCommand })
        }
    } else {
        return .failure(expectedActualTypeError(expected: [.string, .array], actual: raw.type))
    }
}

/// Last parsed text and its result. The file watcher and a manual reload
/// routinely re-read byte-identical config; parsing is pure (same text,
/// same Config/errors), so an identical reload reuses the result instead
/// of re-running the full TOML + binding parse. Config is a value type, so
/// callers mutating their copy cannot disturb the cached one.
@MainActor private var lastParsedConfig: (text: String, config: Config, errors: [TomlParseError])?

@MainActor func parseConfig(_ rawToml: String) -> (config: Config, errors: [TomlParseError]) { // todo change return value to Result
    if let last = lastParsedConfig, last.text == rawToml {
        return (last.config, last.errors)
    }
    let result = parseConfigUncached(rawToml)
    lastParsedConfig = (rawToml, result.config, result.errors)
    return result
}

@MainActor private func parseConfigUncached(_ rawToml: String) -> (config: Config, errors: [TomlParseError]) {
    let rawTable: TOMLTable
    do {
        rawTable = try TOMLTable(string: migratingLegacyMinimumWorkspaceCount(in: rawToml))
    } catch let e as TOMLParseError {
        return (defaultConfig, [.syntax(e.debugDescription)])
    } catch let e {
        return (defaultConfig, [.syntax(e.localizedDescription)])
    }

    var errors: [TomlParseError] = []

    var config = rawTable.parseTable(Config(), configParser, .emptyRoot, &errors)
    // Omitted width uses Dinky's full-width default. Only an explicit legacy key
    // retains the old aspect-ratio behavior until a width is configured.
    if config.fullscreenWidth == nil && !rawTable.contains(key: "single-window-aspect-ratio") {
        config.fullscreenWidth = 1.0
    }

    if let mapping = rawTable[keyMappingConfigRootKey].flatMap({ parseKeyMapping($0, .rootKey(keyMappingConfigRootKey), &errors) }) {
        config.keyMapping = mapping
    }

    // Parse modeConfigRootKey after keyMappingConfigRootKey. Resolving the
    // key mapping walks the whole mapping table, so resolve it once.
    let resolvedKeyMapping = config.keyMapping.resolve()
    if let modes = rawTable[modeConfigRootKey].flatMap({ parseModes($0, .rootKey(modeConfigRootKey), &errors, resolvedKeyMapping) }) {
        config.modes = modes
    }
    let shouldValidateMainMode = rawTable.contains(key: modeConfigRootKey)
    if shouldValidateMainMode && !config.modes.keys.contains(mainModeId) {
        errors += [.semantic(.rootKey(modeConfigRootKey), "Please specify '\(mainModeId)' mode")]
    }

    if config.configVersion <= 1 {
        if rawTable.contains(key: persistentWorkspacesKey) {
            errors += [.semantic(.rootKey(persistentWorkspacesKey), "This config option is only available since 'config-version = 2'")]
        }
        config.persistentWorkspaces = (config.modes.values.lazy
            .flatMap { (mode: Mode) -> [HotkeyBinding] in Array(mode.bindings.values) }
            .flatMap { (binding: HotkeyBinding) -> [String] in
                binding.commands.filterIsInstance(of: WorkspaceCommand.self).compactMap { $0.args.target.val.workspaceNameOrNil()?.raw } +
                    binding.commands.filterIsInstance(of: MoveNodeToWorkspaceCommand.self).compactMap { $0.args.target.val.workspaceNameOrNil()?.raw }
            }
            + (config.workspaceToMonitorForceAssignment).keys)
            .toOrderedSet()
    }

    injectDefaultScratchpadBinding(&config, resolvedKeyMapping)

    config.labsScrollingMinimapEnabled = config.labs.scrollingMinimap
        ?? configIndicatesScrollingUse(config, hasScrollingTable: rawTable.contains(key: "scrolling"))
    config.labsFocusFollowsMouseEnabled = config.labs.focusFollowsMouse ?? config.focusFollowsMouse
    config.labsShakeToToggleTilingEnabled = config.labs.shakeToToggleTiling ?? config.enableShakeToToggleTiling

    if config.enableNormalizationFlattenContainers {
        let containsSplitCommand = config.modes.values.lazy.flatMap { $0.bindings.values }
            .flatMap { $0.commands }
            .contains { $0 is SplitCommand }
        if containsSplitCommand {
            errors += [.semantic(
                .emptyRoot, // todo Make 'split' + flatten normalization prettier
                """
                The config contains:
                1. usage of 'split' command
                2. enable-normalization-flatten-containers = true
                These two settings don't play nicely together. 'split' command has no effect when enable-normalization-flatten-containers is enabled.

                My recommendation: keep the normalizations enabled, and prefer 'join-with' over 'split'.
                """,
            )]
        }
    }
    return (config, errors)
}

/// Scratchpad discoverability: when the scratchpad is enabled but no
/// binding anywhere runs a scratchpad command, bind the starter's
/// alt-shift-s to `scratchpad toggle` in the main mode — in memory only,
/// the config file is never rewritten. Never overrides an existing
/// alt-shift-s (chord, tap or sequence), never injects into a modeless
/// config, and binding any scratchpad command (or disabling the
/// scratchpad) opts out entirely.
@MainActor
private func injectDefaultScratchpadBinding(_ config: inout Config, _ resolvedKeyMapping: [String: Key]) {
    guard config.scratchpadEnabled, var mainMode = config.modes[mainModeId] else { return }
    let alreadyBound = config.modes.values.contains { mode in
        mode.bindings.values.contains { $0.commands.contains { $0 is ScratchpadCommand } }
            || mode.tapBindings.values.contains { $0.commands.contains { $0 is ScratchpadCommand } }
            || mode.sequenceBindings.values.contains { $0.commands.contains { $0 is ScratchpadCommand } }
    }
    guard !alreadyBound else { return }
    let notation = "alt-shift-s"
    guard case .success(let (modifiers, key)) = parseBinding(notation, .emptyRoot, resolvedKeyMapping) else { return }
    let collides = mainMode.bindings.values.contains { $0.modifiers == modifiers && $0.keyCode == key }
        || mainMode.tapBindings[notation] != nil
        || mainMode.sequenceBindings[notation] != nil
    guard !collides, let command = parseCommand("scratchpad toggle").cmdOrNil else { return }
    let binding = HotkeyBinding(modifiers, key, [command], descriptionWithKeyNotation: notation)
    mainMode.bindings[binding.descriptionWithKeyCode] = binding
    config.modes[mainModeId] = mainMode
}

func parseConfigVersion(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<Int> {
    let min = 1
    let max = 2
    return parseInt(raw, backtrace)
        .filter(.semantic(backtrace, "Must be in [\(min), \(max)] range")) { (min ... max).contains($0) }
}

func parseInt(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<Int> {
    raw.int.orFailure(expectedActualTypeError(expected: .int, actual: raw.type, backtrace))
}

func parseString(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<String> {
    raw.string.orFailure(expectedActualTypeError(expected: .string, actual: raw.type, backtrace))
}

func parseSimpleType<T>(_ raw: TOMLValueConvertible) -> T? {
    if T.self == Double.self { return (raw.double ?? raw.int.map(Double.init)) as? T }
    return (raw.int as? T) ?? (raw.string as? T) ?? (raw.bool as? T)
}

func parseTomlArray(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<TOMLArray> {
    raw.array.orFailure(expectedActualTypeError(expected: .array, actual: raw.type, backtrace))
}

func parseTable<T: ConvenienceCopyable>(
    _ raw: TOMLValueConvertible,
    _ initial: T,
    _ fieldsParser: [String: any ParserProtocol<T>],
    _ backtrace: TomlBacktrace,
    _ errors: inout [TomlParseError],
) -> T {
    guard let table = raw.table else {
        errors.append(expectedActualTypeError(expected: .table, actual: raw.type, backtrace))
        return initial
    }
    return table.parseTable(initial, fieldsParser, backtrace, &errors)
}

private func parseDefaultRootLayout(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<DefaultRootLayoutChoice> {
    parseString(raw, backtrace).flatMap { value in
        if value == "scrolling" { return .success(.scrolling) }
        return value.parseLayout().map(DefaultRootLayoutChoice.container)
            .orFailure(.semantic(backtrace, "Can't parse layout '\(value)'"))
    }
}

private func skipParsing<T: Sendable>(_ value: T) -> @Sendable (_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<T> {
    { _, _ in .success(value) }
}

private func parsePersistentWorkspaces(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<OrderedSet<String>> {
    parseArrayOfStrings(raw, backtrace)
        .flatMap { arr in
            for (index, name) in arr.enumerated() {
                if let failure = WorkspaceName.parse(name).failureOrNil {
                    return .failure(.semantic(backtrace + .index(index), "Invalid workspace name '\(name)': \(failure)"))
                }
            }
            let set = arr.toOrderedSet()
            return set.count == arr.count ? .success(set) : .failure(.semantic(backtrace, "Contains duplicated workspace names"))
        }
}

func parseArrayOfStrings(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<[String]> {
    parseTomlArray(raw, backtrace)
        .flatMap { arr in
            arr.enumerated().mapAllOrFailure { (index, elem) in
                parseString(elem, backtrace + .index(index))
            }
        }
}

private func parseDefaultContainerOrientation(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<DefaultContainerOrientation> {
    parseString(raw, backtrace).flatMap {
        DefaultContainerOrientation(rawValue: $0)
            .orFailure(.semantic(backtrace, "Can't parse default container orientation '\($0)'"))
    }
}

extension Parsed where Failure == String {
    func toParsedToml(_ backtrace: TomlBacktrace) -> ParsedToml<Success> {
        mapError { .semantic(backtrace, $0) }
    }
}

func parseBool(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<Bool> {
    raw.bool.orFailure(expectedActualTypeError(expected: .bool, actual: raw.type, backtrace))
}

/// Existing Scrolling use keeps the Labs feature on when `[labs]` is
/// absent, so an upgrade never silently breaks bindings or layouts.
/// The starter's `[workspace-swipe] enabled = true` alone does not count:
/// it ships on by default, so counting it would enable Labs for everyone.
private func configIndicatesScrollingUse(_ config: Config, hasScrollingTable: Bool) -> Bool {
    if hasScrollingTable || config.defaultWorkspaceScrolling { return true }
    if config.workspaceLayouts.values.contains(where: { layout in
        layout.defaults.layout == .scrolling
            || layout.displays.contains { $0.settings.layout == .scrolling }
    }) { return true }
    let bindingCommands = config.modes.values.flatMap { mode in
        mode.bindings.values.flatMap(\.commands)
            + mode.tapBindings.values.flatMap(\.commands)
            + mode.sequenceBindings.values.flatMap(\.commands)
    }
    let hookCommands = config.afterStartupCommand + config.onFocusChanged
        + config.onFocusedMonitorChanged + config.onDisplayChanged + config.onModeChanged
        + config.onWindowDetected.flatMap { $0.rawRun ?? [] }
    return (bindingCommands + hookCommands).contains(where: isScrollingLabsCommand)
}
