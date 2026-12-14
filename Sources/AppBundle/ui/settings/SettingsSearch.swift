import SwiftUI

struct SettingsSearchDestination: Equatable {
    let id: String
    let request = UUID()
}

/// One selection for every sidebar row. Control results used to be plain buttons beside the
/// page links, so arrow keys and Tab skipped them and Return in the search field did nothing.
enum SettingsSidebarSelection: Hashable {
    case page(SettingsSidebarItem)
    case control(SettingsControl)
}

/// What Return in the search field opens: the first control result, otherwise the first page.
func settingsSearchSubmitSelection(controls: [SettingsControl], pages: [SettingsSidebarItem]) -> SettingsSidebarSelection? {
    if let control = controls.first { return .control(control) }
    return pages.first.map { .page($0) }
}

/// Emitted by the requested field during SwiftUI's layout preference pass.
struct SettingsSearchReadyKey: PreferenceKey {
    static let defaultValue: SettingsSearchDestination? = nil
    static func reduce(value: inout SettingsSearchDestination?, nextValue: () -> SettingsSearchDestination?) {
        if let next = nextValue() { value = next }
    }
}

extension EnvironmentValues {
    @Entry var settingsSearchTarget: SettingsSearchDestination? = nil
}

/// Shared by the page controls and their direct search results.
enum SettingsControl: String, CaseIterable, Identifiable {
    case startWorkspacesOnMain = "start-workspaces-on-main-monitor"
    case startAtLogin = "start-at-login"
    case noopBeep = "noop-beep"
    case autoReloadConfig = "auto-reload-config"
    case appearance = "appearance"
    case chromeStyle = "workspace-sidebar.chrome-style"
    case menuBarIndicator = "menu-bar.indicator"
    case glideEnabled = "animations.enabled"
    case glideDuration = "animations.duration-ms"
    case bordersEnabled = "borders.enabled"
    case borderOrder = "borders.order"
    case automaticallyTileNewWindows = "automatically-tile-new-windows"
    case autoAddNewWindowsToTabGroup = "auto-add-new-windows-to-tab-group"
    case automaticallyUnhideApps = "automatically-unhide-macos-hidden-apps"
    case defaultLayout = "default-root-container-layout"
    case defaultOrientation = "default-root-container-orientation"
    case fullscreenHeight = "fullscreen-height"
    case windowActionsHold = "window-actions-hold"
    case windowActionsDelay = "window-actions-delay-ms"
    case fullscreenWidth = "fullscreen-width"
    case workspaceSwipes = "workspace-swipe.enabled"
    case workspaceSwipeSensitivity = "workspace-swipe.sensitivity"
    case followAppActivation = "follow-app-activation.enabled"
    case tabEnabled = "window-tabs.enabled"
    case shakeToToggleTiling = "labs.shake-to-toggle-tiling"
    case followAppActivationExcluded = "follow-app-activation.exclude-apps"
    case tabHeight = "window-tabs.height"
    case scrollingColumnWidth = "scrolling.column-width"
    case scrollingWidthPresets = "scrolling.width-presets"
    case scrollingEdgePreview = "scrolling.edge-preview"
    case scrollingCenter = "scrolling.center-focused-column"
    case scrollingMinimap = "scrolling.minimap-enabled"
    case masterSize = "master.size"
    case masterSide = "master.side"
    case menuBarIconAppearance = "menu-bar.icon-appearance"
    case menuBarWorkspaceList = "menu-bar.workspace-list"
    case menuBarHints = "menu-bar.hints"
    case inactiveBorderColor = "borders.inactive-color"
    case accentColor = "accent-color"
    case gapInnerHorizontal = "gaps.inner.horizontal"
    case gapInnerVertical = "gaps.inner.vertical"
    case gapOuterLeft = "gaps.outer.left"
    case gapOuterRight = "gaps.outer.right"
    case gapOuterTop = "gaps.outer.top"
    case gapOuterBottom = "gaps.outer.bottom"
    case afterStartupCommand = "after-startup-command"
    case execOnWorkspaceChange = "exec-on-workspace-change"
    case onFocusChanged = "on-focus-changed"
    case onFocusedMonitorChanged = "on-focused-monitor-changed"
    case onDisplayChanged = "on-display-changed"
    case onModeChanged = "on-mode-changed"
    case borderWidth = "borders.width"
    case activeBorderColor = "borders.active-color"
    case borderExclusions = "borders.exclude-apps"
    case flattenContainers = "enable-normalization-flatten-containers"
    case normalizeNestedContainers = "enable-normalization-opposite-orientation-for-nested-containers"
    case persistentWorkspaces = "persistent-workspaces"
    case modifierAlt = "modifiers.alt"
    case modifierCmd = "modifiers.cmd"
    case modifierCtrl = "modifiers.ctrl"
    case modifierShift = "modifiers.shift"
    case scratchpadEnabled = "scratchpad-enabled"
    case labsScrollingMinimap = "labs.scrolling-minimap"
    case labsSwipeScrub = "labs.swipe-scrub"
    case labsCenterFloats = "labs.center-floats"
    case labsDimInactiveDisplays = "labs.dim-inactive-displays"
    case labsFocusFollowsMouse = "labs.focus-follows-mouse"
    case mapaRenameShortcut = "mapa.rename-shortcut"
    case mapaGesture = "mapa.gesture"
    case switchPill = "switch-pill"
    case switchPillPosition = "switch-pill-position"
    case switchPillSize = "switch-pill-size"

    var id: String { rawValue }

    /// Single source for search title and owning page per control. Adding a
    /// case without a row here fails SettingsSearchCoverageTest.
    static let catalog: [SettingsControl: (title: String, page: SettingsSidebarItem)] = [
        .startWorkspacesOnMain: ("Start workspaces on main display", .general),
        .startAtLogin: ("Start at login", .general),
        .noopBeep: ("Beep for no-op shortcuts", .general),
        .autoReloadConfig: ("Reload config when it changes", .general),
        .appearance: ("Theme", .appearance),
        .chromeStyle: ("Shared appearance", .appearance),
        .menuBarIndicator: ("Menu bar indicator", .appearance),
        .glideEnabled: ("Window Animations", .appearance),
        .glideDuration: ("Animation Duration", .appearance),
        .bordersEnabled: ("Window Borders", .appearance),
        .borderOrder: ("Border placement", .appearance),
        .automaticallyTileNewWindows: ("Automatically Tile New Windows", .windows),
        .autoAddNewWindowsToTabGroup: ("Add new windows to the current tab group", .windows),
        .automaticallyUnhideApps: ("Unhide macOS-hidden apps", .windows),
        .defaultLayout: ("New Workspace Layout", .windows),
        .defaultOrientation: ("Root orientation", .windows),
        .fullscreenHeight: ("Fullscreen height", .windows),
        .windowActionsHold: ("Hold to show window actions", .windows),
        .windowActionsDelay: ("Window actions hover delay", .windows),
        .fullscreenWidth: ("Fullscreen width", .windows),
        .workspaceSwipes: ("Workspace gesture", .gestures),
        .workspaceSwipeSensitivity: ("Workspace swipe sensitivity", .gestures),
        .followAppActivation: ("Follow app activation", .windows),
        .tabEnabled: ("Show tab strips", .windows),
        .shakeToToggleTiling: ("Shake to toggle tiling (Labs, experimental)", .labs),
        .followAppActivationExcluded: ("Apps not followed", .configuration),
        .tabHeight: ("Tab strip height", .windows),
        .scrollingColumnWidth: ("New column width", .labs),
        .scrollingWidthPresets: ("Width presets", .configuration),
        .scrollingEdgePreview: ("Edge preview", .labs),
        .scrollingCenter: ("Scroll to focus", .labs),
        .scrollingMinimap: ("Show the strip map", .labs),
        .masterSize: ("Main window size", .windows),
        .masterSide: ("Main window side", .windows),
        .menuBarIconAppearance: ("Icon appearance", .appearance),
        .menuBarWorkspaceList: ("Tray workspace list", .appearance),
        .menuBarHints: ("Tray keybinding hints", .appearance),
        .inactiveBorderColor: ("Other window color", .appearance),
        .accentColor: ("Accent color", .appearance),
        .gapInnerHorizontal: ("Inner horizontal gap", .windows),
        .gapInnerVertical: ("Inner vertical gap", .windows),
        .gapOuterLeft: ("Outer left gap", .windows),
        .gapOuterRight: ("Outer right gap", .windows),
        .gapOuterTop: ("Outer top gap", .windows),
        .gapOuterBottom: ("Outer bottom gap", .windows),
        .afterStartupCommand: ("After startup", .automation),
        .execOnWorkspaceChange: ("On workspace change", .automation),
        .onFocusChanged: ("On focus change", .automation),
        .onFocusedMonitorChanged: ("On focused monitor change", .automation),
        .onDisplayChanged: ("On display change", .automation),
        .onModeChanged: ("On mode change", .automation),
        .borderWidth: ("Border width", .appearance),
        .activeBorderColor: ("Focused Window Color", .appearance),
        .borderExclusions: ("Border-excluded apps", .configuration),
        .flattenContainers: ("Flatten matching containers", .windows),
        .normalizeNestedContainers: ("Normalize nested orientations", .windows),
        .persistentWorkspaces: ("Persistent workspaces", .workspaces),
        .modifierAlt: ("Alt modifier side", .shortcuts),
        .modifierCmd: ("Command modifier side", .shortcuts),
        .modifierCtrl: ("Control modifier side", .shortcuts),
        .modifierShift: ("Shift modifier side", .shortcuts),
        .scratchpadEnabled: ("Enable Scratchpad", .windows),
        .labsScrollingMinimap: ("Scrolling + minimap (Labs, experimental)", .labs),
        .labsSwipeScrub: ("Swipe scrub pill preview (Labs, experimental)", .labs),
        .labsCenterFloats: ("Center floating windows (Labs, experimental)", .labs),
        .labsDimInactiveDisplays: ("Dim inactive displays (Labs, experimental)", .labs),
        .labsFocusFollowsMouse: ("Focus follows mouse (Labs, experimental)", .labs),
        .mapaRenameShortcut: ("Mapa rename shortcut", .mapa),
        .mapaGesture: ("Mapa gesture", .mapa),
        .switchPill: ("Workspace switch pill", .general),
        .switchPillPosition: ("Switch pill position", .general),
        .switchPillSize: ("Switch pill size", .general),
    ]

    var title: String { Self.catalog[self]?.title ?? id }

    var page: SettingsSidebarItem { Self.catalog[self]?.page ?? .configuration }

    /// Real TOML keys behind combined controls, so searching the key a user
    /// wrote in their config finds the control that edits it. The
    /// `display-mode`/`clock-detail` ids are internal draft names, not
    /// TOML keys; the keys below are what the config actually contains.
    var searchAliases: [String] {
        switch self {
            case .chromeStyle:
                ["workspace-sidebar.solid-chrome-color", "workspace-sidebar.solid-chrome-custom-color",
                 "solid-chrome-color", "solid-chrome-custom-color", "workspace-sidebar.frosted-tint", "frosted-tint"]
            case .scratchpadEnabled:
                ["scratchpad", "stash", "scratchpad toggle"]
            case .labsScrollingMinimap:
                ["labs", "experimental", "scrolling", "minimap", "strip map", "windows", "layout"]
            case .labsSwipeScrub:
                ["labs", "experimental", "swipe", "scrub", "pill", "preview", "gesture"]
            case .labsCenterFloats:
                ["labs", "experimental", "center", "centre", "float", "floating"]
            case .labsDimInactiveDisplays:
                ["labs", "experimental", "dim", "inactive", "display", "monitor", "darken", "wash"]
            case .labsFocusFollowsMouse:
                ["labs", "experimental", "focus", "follows", "mouse", "pointer", "hover", "focus-follows-mouse"]
            case .shakeToToggleTiling:
                ["labs", "experimental", "shake", "gesture", "toggle", "tiling", "floating", "enable-shake-to-toggle-tiling"]
            case .workspaceSwipeSensitivity:
                ["swipe", "sensitivity", "gesture", "trackpad", "flick", "workspaces"]
            case .workspaceSwipes:
                ["swipe", "gesture", "trackpad", "workspaces", "workspace-swipe"]
            case .mapaGesture, .mapaRenameShortcut:
                ["mapa", "overview", "workspaces", "gesture", "rename"]
            case .scrollingColumnWidth, .scrollingEdgePreview, .scrollingCenter, .scrollingMinimap:
                ["labs", "experimental", "scrolling", "windows", "layout"]
            default:
                []
        }
    }

    /// For TOML-only controls (Tier C in docs/SETTINGS_TIERING.md): the
    /// Config & Reference section that documents the key. Search for these
    /// controls lands there instead of on a GUI control.
    var referenceSectionID: String? {
        switch self {
            case .followAppActivationExcluded, .scrollingWidthPresets: "windows"
            case .borderExclusions: "appearance"
            default: nil
        }
    }
}

func settingsControlSearchResults(_ query: String) -> [SettingsControl] {
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !terms.isEmpty else { return [] }
    return SettingsControl.allCases.filter { result in
        let text = "\(result.title) \(result.id) \(result.page.label) \(result.searchAliases.joined(separator: " "))"
        return terms.allSatisfy { text.localizedStandardContains($0) }
    }
}

/// A match against the user's own bindings (Settings › Shortcuts › Your
/// shortcuts), which are dynamic and so have no SettingsControl case.
struct SettingsCustomShortcutHit: Identifiable, Hashable {
    let notation: String
    let command: String
    let isTap: Bool
    let modeName: String?

    var id: String { "\(modeName ?? "main"):\(isTap ? "tap" : "binding"):\(notation)" }
}

@MainActor
func settingsCustomShortcutSearchResults(_ query: String, model: ShortcutSettingsModel) -> [SettingsCustomShortcutHit] {
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !terms.isEmpty else { return [] }
    let hits = (model.customBindings(kind: .chord).map { SettingsCustomShortcutHit(notation: $0.notation, command: $0.command, isTap: false, modeName: nil) }
        + model.customBindings(kind: .tap).map { SettingsCustomShortcutHit(notation: $0.notation, command: $0.command, isTap: true, modeName: nil) }
        + model.modeInfos().flatMap { info in
            info.chords.map { SettingsCustomShortcutHit(notation: $0.notation, command: $0.command, isTap: false, modeName: info.name) }
                + info.taps.map { SettingsCustomShortcutHit(notation: $0.notation, command: $0.command, isTap: true, modeName: info.name) }
        })
    return hits.filter { hit in
        let text = "\(displayBindingNotation(hit.notation)) \(hit.notation) \(hit.command)"
        return terms.allSatisfy { text.localizedStandardContains($0) }
    }
    .prefix(8)
    .map { $0 }
}


/// Build the reference inventory once for all destinations in this query.
@MainActor
func settingsPageSearchResults(_ query: String, pages: [SettingsSidebarItem]) -> [SettingsSidebarItem] {
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !terms.isEmpty else { return pages }
    let references = Dictionary(grouping: configurationReferenceSections) { $0.pane ?? .configuration }
    return pages.filter { page in
        let referenceText = (references[page] ?? []).map {
            "\($0.title) \($0.description) \($0.defaults ?? "") \($0.example ?? "")"
        }
        let text = ([page.label] + referenceText + page.searchAliases).joined(separator: " ")
        return terms.allSatisfy { text.localizedStandardContains($0) }
    }
}
