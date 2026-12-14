import SwiftUI

/// One scalar setting compared against its canonical default: the value an
/// absent TOML key parses to (`Config()` initial values; see Config.swift).
/// `resetEdits` return the setting to that default. For most settings that
/// is removing the key, which preserves surrounding comments through
/// `applyingSettingsConfigEdits`. The exceptions are settings whose absent
/// key does not mean the default: Labs Scrolling is inferred from existing
/// Scrolling use, so resetting writes an explicit `false`; Labs
/// focus-follows-mouse and shake-to-toggle-tiling infer from a legacy root
/// key, so resetting removes both keys; fullscreen-width's absent key can
/// resurrect the legacy aspect ratio, so resetting writes `1.0`.
struct SettingsDefaultEntry: Identifiable {
    let section: String?
    let key: String
    let title: String
    let currentLabel: String
    let defaultLabel: String
    let isDefault: Bool
    let resetEdits: [SettingsConfigEdit]
    /// Normalized rendered values that mean "the default", so a Settings
    /// save returning a key to its default removes the key instead of
    /// writing the default explicitly. Empty when the save path already
    /// removes the key itself (accent-color).
    let defaultRenderedValues: Set<String>

    var id: String { [section, key].compactMap { $0 }.joined(separator: ".") }
    var keyLabel: String { id }
}

/// Every scalar setting the diff/reset surface knows, in Settings order.
/// Bindings, window rules and per-workspace/per-display tables are not
/// scalar defaults and are deliberately not listed.
@MainActor
func settingsDefaultCatalog(current: Config, defaults: Config = Config()) -> [SettingsDefaultEntry] {
    var entries: [SettingsDefaultEntry] = []
    func add(_ section: String?, _ key: String, _ title: String, currentLabel: String,
             defaultLabel: String, isDefault: Bool, resetEdits: [SettingsConfigEdit]? = nil,
             defaultRenderedValues: Set<String>? = nil) {
        entries.append(SettingsDefaultEntry(
            section: section, key: key, title: title, currentLabel: currentLabel,
            defaultLabel: defaultLabel, isDefault: isDefault,
            resetEdits: resetEdits ?? [SettingsConfigEdit(section: section, key: key, renderedValue: nil)],
            defaultRenderedValues: defaultRenderedValues ?? [settingsNormalizedRenderedValue(defaultLabel)]))
    }
    func bool(_ section: String?, _ key: String, _ title: String, _ current: Bool, _ `default`: Bool,
              resetEdits: [SettingsConfigEdit]? = nil) {
        add(section, key, title, currentLabel: "\(current)", defaultLabel: "\(`default`)",
            isDefault: current == `default`, resetEdits: resetEdits)
    }
    func string(_ section: String?, _ key: String, _ title: String, _ current: String, _ `default`: String) {
        add(section, key, title, currentLabel: current, defaultLabel: `default`, isDefault: current == `default`)
    }
    func int(_ section: String?, _ key: String, _ title: String, _ current: Int, _ `default`: Int) {
        add(section, key, title, currentLabel: "\(current)", defaultLabel: "\(`default`)",
            isDefault: current == `default`)
    }
    func double(_ section: String?, _ key: String, _ title: String, _ current: Double, _ `default`: Double) {
        add(section, key, title, currentLabel: settingsNumberLabel(current),
            defaultLabel: settingsNumberLabel(`default`), isDefault: current == `default`)
    }
    func list(_ section: String?, _ key: String, _ title: String, _ current: [String], _ `default`: [String]) {
        add(section, key, title,
            currentLabel: current.isEmpty ? "[]" : current.joined(separator: ", "),
            defaultLabel: `default`.isEmpty ? "[]" : `default`.joined(separator: ", "),
            isDefault: current == `default`,
            defaultRenderedValues: `default`.isEmpty ? ["[]"] : nil)
    }
    func gap(_ key: String, _ title: String, _ current: DynamicConfigValue<Int>, _ `default`: DynamicConfigValue<Int>) {
        let defaultValue: Int = switch `default` {
            case .constant(let value): value
            case .perMonitor(_, let fallback): fallback
        }
        let currentLabel: String = switch current {
            case .constant(let value): "\(value)"
            case .perMonitor(_, let fallback): "per-display (default \(fallback))"
        }
        add("gaps", key, title, currentLabel: currentLabel, defaultLabel: "\(defaultValue)",
            isDefault: current == `default`)
    }

    // General
    string(nil, "appearance", SettingsControl.appearance.title, current.appearance.rawValue, defaults.appearance.rawValue)
    add(nil, "accent-color", SettingsControl.accentColor.title,
        currentLabel: current.accentColor ?? "system accent", defaultLabel: "system accent",
        isDefault: current.accentColor == nil, defaultRenderedValues: [])
    bool(nil, "start-workspaces-on-main-monitor", SettingsControl.startWorkspacesOnMain.title,
         current.startWorkspacesOnMainMonitor, defaults.startWorkspacesOnMainMonitor)
    bool(nil, "start-at-login", SettingsControl.startAtLogin.title, current.startAtLogin, defaults.startAtLogin)
    bool(nil, "noop-beep", SettingsControl.noopBeep.title, current.noopBeep, defaults.noopBeep)
    bool(nil, "auto-reload-config", SettingsControl.autoReloadConfig.title, current.autoReloadConfig, defaults.autoReloadConfig)
    string(nil, "switch-pill", SettingsControl.switchPill.title, current.switchPill.rawValue, defaults.switchPill.rawValue)
    string(nil, "switch-pill-position", SettingsControl.switchPillPosition.title,
           current.switchPillPosition.rawValue, defaults.switchPillPosition.rawValue)
    string(nil, "switch-pill-size", SettingsControl.switchPillSize.title,
           current.switchPillSize.rawValue, defaults.switchPillSize.rawValue)
    list(nil, "persistent-workspaces", SettingsControl.persistentWorkspaces.title,
         Array(current.persistentWorkspaces), Array(defaults.persistentWorkspaces))

    // Windows & Layout
    bool(nil, "automatically-tile-new-windows", SettingsControl.automaticallyTileNewWindows.title,
         current.automaticallyTileNewWindows, defaults.automaticallyTileNewWindows)
    bool(nil, "auto-add-new-windows-to-tab-group", SettingsControl.autoAddNewWindowsToTabGroup.title,
         current.autoAddNewWindowsToTabGroup, defaults.autoAddNewWindowsToTabGroup)
    bool(nil, "automatically-unhide-macos-hidden-apps", SettingsControl.automaticallyUnhideApps.title,
         current.automaticallyUnhideMacosHiddenApps, defaults.automaticallyUnhideMacosHiddenApps)
    string(nil, "default-root-container-layout", SettingsControl.defaultLayout.title,
           current.defaultRootLayoutChoice.rawValue, defaults.defaultRootLayoutChoice.rawValue)
    string(nil, "default-root-container-orientation", SettingsControl.defaultOrientation.title,
           current.defaultRootContainerOrientation.rawValue, defaults.defaultRootContainerOrientation.rawValue)
    string(nil, "window-actions-hold", SettingsControl.windowActionsHold.title,
           current.windowActionsHold.rawValue, defaults.windowActionsHold.rawValue)
    int(nil, "window-actions-delay-ms", SettingsControl.windowActionsDelay.title,
        current.windowActionsDelayMs, defaults.windowActionsDelayMs)
    bool(nil, "scratchpad-enabled", SettingsControl.scratchpadEnabled.title,
         current.scratchpadEnabled, defaults.scratchpadEnabled)
    bool(nil, "enable-normalization-flatten-containers", SettingsControl.flattenContainers.title,
         current.enableNormalizationFlattenContainers, defaults.enableNormalizationFlattenContainers)
    bool(nil, "enable-normalization-opposite-orientation-for-nested-containers",
         SettingsControl.normalizeNestedContainers.title,
         current.enableNormalizationOppositeOrientationForNestedContainers,
         defaults.enableNormalizationOppositeOrientationForNestedContainers)
    add(nil, "fullscreen-width", SettingsControl.fullscreenWidth.title,
        currentLabel: settingsNumberLabel(current.fullscreenWidth ?? 1),
        defaultLabel: "1", isDefault: (current.fullscreenWidth ?? 1) == 1,
        resetEdits: [SettingsConfigEdit(section: nil, key: "fullscreen-width", renderedValue: "1.0")])
    add(nil, "fullscreen-height", SettingsControl.fullscreenHeight.title,
        currentLabel: settingsNumberLabel(current.fullscreenHeight ?? 1),
        defaultLabel: "1", isDefault: (current.fullscreenHeight ?? 1) == 1)
    double("master", "size", SettingsControl.masterSize.title, current.master.size, defaults.master.size)
    string("master", "side", SettingsControl.masterSide.title, current.master.side.rawValue, defaults.master.side.rawValue)
    bool("follow-app-activation", "enabled", SettingsControl.followAppActivation.title,
         current.followAppActivation.enabled, defaults.followAppActivation.enabled,
         resetEdits: [SettingsConfigEdit(section: "follow-app-activation", key: "enabled", renderedValue: nil),
                      SettingsConfigEdit(section: nil, key: "follow-app-activation", renderedValue: nil)])
    list("follow-app-activation", "exclude-apps", SettingsControl.followAppActivationExcluded.title,
         current.followAppActivation.excludeApps, defaults.followAppActivation.excludeApps)
    bool("window-tabs", "enabled", SettingsControl.tabEnabled.title, current.windowTabs.enabled, defaults.windowTabs.enabled)
    int("window-tabs", "height", SettingsControl.tabHeight.title, current.windowTabs.height, defaults.windowTabs.height)
    gap("inner.horizontal", SettingsControl.gapInnerHorizontal.title, current.gaps.inner.horizontal, defaults.gaps.inner.horizontal)
    gap("inner.vertical", SettingsControl.gapInnerVertical.title, current.gaps.inner.vertical, defaults.gaps.inner.vertical)
    gap("outer.left", SettingsControl.gapOuterLeft.title, current.gaps.outer.left, defaults.gaps.outer.left)
    gap("outer.right", SettingsControl.gapOuterRight.title, current.gaps.outer.right, defaults.gaps.outer.right)
    gap("outer.top", SettingsControl.gapOuterTop.title, current.gaps.outer.top, defaults.gaps.outer.top)
    gap("outer.bottom", SettingsControl.gapOuterBottom.title, current.gaps.outer.bottom, defaults.gaps.outer.bottom)

    // Labs (resolved values: inference and legacy keys included)
    bool("labs", "scrolling-minimap", SettingsControl.labsScrollingMinimap.title,
         current.labsScrollingMinimapEnabled, false,
         resetEdits: [SettingsConfigEdit(section: "labs", key: "scrolling-minimap", renderedValue: "false")])
    bool("labs", "swipe-scrub", SettingsControl.labsSwipeScrub.title, current.labs.swipeScrub, defaults.labs.swipeScrub)
    bool("labs", "center-floats", SettingsControl.labsCenterFloats.title, current.labs.centerFloats, defaults.labs.centerFloats)
    bool("labs", "dim-inactive-displays", SettingsControl.labsDimInactiveDisplays.title,
         current.labs.dimInactiveDisplays, defaults.labs.dimInactiveDisplays)
    bool("labs", "focus-follows-mouse", SettingsControl.labsFocusFollowsMouse.title,
         current.labsFocusFollowsMouseEnabled, false,
         resetEdits: [SettingsConfigEdit(section: "labs", key: "focus-follows-mouse", renderedValue: nil),
                      SettingsConfigEdit(section: nil, key: "focus-follows-mouse", renderedValue: nil)])
    bool("labs", "shake-to-toggle-tiling", SettingsControl.shakeToToggleTiling.title,
         current.labsShakeToToggleTilingEnabled, false,
         resetEdits: [SettingsConfigEdit(section: "labs", key: "shake-to-toggle-tiling", renderedValue: nil),
                      SettingsConfigEdit(section: nil, key: "enable-shake-to-toggle-tiling", renderedValue: nil)])
    double("scrolling", "column-width", SettingsControl.scrollingColumnWidth.title,
           current.scrolling.columnWidth, defaults.scrolling.columnWidth)
    list("scrolling", "width-presets", SettingsControl.scrollingWidthPresets.title,
         current.scrolling.widthPresets.map(settingsNumberLabel), defaults.scrolling.widthPresets.map(settingsNumberLabel))
    int("scrolling", "edge-preview", SettingsControl.scrollingEdgePreview.title,
        current.scrolling.edgePreview, defaults.scrolling.edgePreview)
    string("scrolling", "center-focused-column", SettingsControl.scrollingCenter.title,
           current.scrolling.centerFocusedColumn.rawValue, defaults.scrolling.centerFocusedColumn.rawValue)
    bool("scrolling", "minimap-enabled", SettingsControl.scrollingMinimap.title,
         current.scrolling.minimapEnabled, defaults.scrolling.minimapEnabled)

    // Workspaces, Mapa, swipes, modifiers
    bool("workspace-swipe", "enabled", SettingsControl.workspaceSwipes.title,
         current.workspaceSwipe.enabled, defaults.workspaceSwipe.enabled)
    string("workspace-swipe", "axis", "Workspace swipe axis",
           current.workspaceSwipe.axis.rawValue, defaults.workspaceSwipe.axis.rawValue)
    double("workspace-swipe", "sensitivity", SettingsControl.workspaceSwipeSensitivity.title,
           current.workspaceSwipe.sensitivity, defaults.workspaceSwipe.sensitivity)
    bool("mapa", "hover-trigger", "Mapa hover trigger", current.mapa.hoverTrigger, defaults.mapa.hoverTrigger)
    string("mapa", "gesture", SettingsControl.mapaGesture.title, current.mapa.gesture.rawValue, defaults.mapa.gesture.rawValue)
    string("mapa", "rename-shortcut", SettingsControl.mapaRenameShortcut.title,
           current.mapa.renameShortcut, defaults.mapa.renameShortcut)
    string("modifiers", "alt", SettingsControl.modifierAlt.title, current.modifierSides.alt.rawValue, defaults.modifierSides.alt.rawValue)
    string("modifiers", "cmd", SettingsControl.modifierCmd.title, current.modifierSides.cmd.rawValue, defaults.modifierSides.cmd.rawValue)
    string("modifiers", "ctrl", SettingsControl.modifierCtrl.title, current.modifierSides.ctrl.rawValue, defaults.modifierSides.ctrl.rawValue)
    string("modifiers", "shift", SettingsControl.modifierShift.title, current.modifierSides.shift.rawValue, defaults.modifierSides.shift.rawValue)

    // Appearance
    string("workspace-sidebar", "chrome-style", SettingsControl.chromeStyle.title,
           current.legacySidebar.chromeStyle.rawValue, defaults.legacySidebar.chromeStyle.rawValue)
    string("workspace-sidebar", "solid-chrome-color", "Solid chrome color",
           current.legacySidebar.solidChromeColor.rawValue, defaults.legacySidebar.solidChromeColor.rawValue)
    string("workspace-sidebar", "solid-chrome-custom-color", "Solid chrome custom color",
           current.legacySidebar.solidChromeCustomColor, defaults.legacySidebar.solidChromeCustomColor)
    string("workspace-sidebar", "frosted-tint", "Frosted tint",
           current.legacySidebar.frostedTint.rawValue, defaults.legacySidebar.frostedTint.rawValue)
    bool("animations", "enabled", SettingsControl.glideEnabled.title, current.animations.enabled, defaults.animations.enabled)
    int("animations", "duration-ms", SettingsControl.glideDuration.title, current.animations.durationMs, defaults.animations.durationMs)
    bool("borders", "enabled", SettingsControl.bordersEnabled.title, current.windowBorders.enabled, defaults.windowBorders.enabled)
    double("borders", "width", SettingsControl.borderWidth.title, current.windowBorders.width, defaults.windowBorders.width)
    string("borders", "order", SettingsControl.borderOrder.title,
           current.windowBorders.order.rawValue, defaults.windowBorders.order.rawValue)
    string("borders", "active-color", SettingsControl.activeBorderColor.title,
           current.windowBorders.activeColor, defaults.windowBorders.activeColor)
    string("borders", "inactive-color", SettingsControl.inactiveBorderColor.title,
           current.windowBorders.inactiveColor, defaults.windowBorders.inactiveColor)
    list("borders", "exclude-apps", SettingsControl.borderExclusions.title,
         current.windowBorders.excludeApps, defaults.windowBorders.excludeApps)
    string("menu-bar", "indicator", SettingsControl.menuBarIndicator.title,
           current.menuBar.indicator.rawValue, defaults.menuBar.indicator.rawValue)
    string("menu-bar", "icon-appearance", SettingsControl.menuBarIconAppearance.title,
           current.menuBar.iconAppearance.rawValue, defaults.menuBar.iconAppearance.rawValue)
    string("menu-bar", "workspace-list", SettingsControl.menuBarWorkspaceList.title,
           current.menuBar.workspaceList.rawValue, defaults.menuBar.workspaceList.rawValue)
    string("menu-bar", "hints", SettingsControl.menuBarHints.title,
           current.menuBar.hints.rawValue, defaults.menuBar.hints.rawValue)

    // Automation callbacks
    list(nil, "after-startup-command", SettingsControl.afterStartupCommand.title,
         current.afterStartupCommand.map { $0.args.description }, defaults.afterStartupCommand.map { $0.args.description })
    list(nil, "exec-on-workspace-change", SettingsControl.execOnWorkspaceChange.title,
         current.execOnWorkspaceChange, defaults.execOnWorkspaceChange)
    list(nil, "on-focus-changed", SettingsControl.onFocusChanged.title,
         current.onFocusChanged.map { $0.args.description }, defaults.onFocusChanged.map { $0.args.description })
    list(nil, "on-focused-monitor-changed", SettingsControl.onFocusedMonitorChanged.title,
         current.onFocusedMonitorChanged.map { $0.args.description }, defaults.onFocusedMonitorChanged.map { $0.args.description })
    list(nil, "on-display-changed", SettingsControl.onDisplayChanged.title,
         current.onDisplayChanged.map { $0.args.description }, defaults.onDisplayChanged.map { $0.args.description })
    list(nil, "on-mode-changed", SettingsControl.onModeChanged.title,
         current.onModeChanged.map { $0.args.description }, defaults.onModeChanged.map { $0.args.description })

    return entries
}

/// The settings that differ from their defaults, in catalog order.
@MainActor
func settingsDifferencesFromDefaults(current: Config) -> [SettingsDefaultEntry] {
    settingsDefaultCatalog(current: current).filter { !$0.isDefault }
}

/// A Settings save that returns a key to its default removes the key (and,
/// for legacy-inferred Labs keys, the legacy key too) instead of writing
/// the default explicitly, so the config file only carries real choices.
/// Edits for keys outside the catalog, and values that are not the
/// default, pass through unchanged. The whole batch still lands as one
/// atomic document edit through the save queue.
@MainActor
func settingsEditsReturningToDefault(_ edits: [SettingsConfigEdit]) -> [SettingsConfigEdit] {
    let catalog = settingsDefaultCatalog(current: Config())
    return edits.flatMap { edit -> [SettingsConfigEdit] in
        guard let rendered = edit.renderedValue,
              let entry = catalog.first(where: { $0.section == edit.section && $0.key == edit.key }),
              entry.defaultRenderedValues.contains(settingsNormalizedRenderedValue(rendered))
        else { return [edit] }
        return entry.resetEdits
    }
}

func settingsNormalizedRenderedValue(_ rendered: String) -> String {
    var value = rendered.trimmingCharacters(in: .whitespaces)
    if value.count >= 2, (value.hasPrefix("'") && value.hasSuffix("'")) || (value.hasPrefix("\"") && value.hasSuffix("\"")) {
        value = String(value.dropFirst().dropLast())
    }
    if value.hasPrefix("[") {
        return value.filter { !$0.isWhitespace }
    }
    if let number = Double(value), number.isFinite {
        return settingsNumberLabel(number)
    }
    return value.lowercased()
}

func settingsNumberLabel(_ value: Double) -> String {
    if value == value.rounded(), abs(value) < 1e15 {
        return "\(Int(value))"
    }
    return "\(value)"
}

/// Settings → Configuration → Changed from defaults: every scalar setting
/// that differs from its default, with a per-item reset. Resetting removes
/// the key (comments around it survive) through the shared atomic save
/// queue; the list refreshes from the reloaded config.
struct SettingsChangedFromDefaultsView: View {
    var model: ShortcutSettingsModel
    @State private var differences: [SettingsDefaultEntry] = []

    var body: some View {
        SettingsScrollView {
            SettingsSection("Changed from defaults") {
                if differences.isEmpty {
                    Text("Every setting is at its default.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("\(differences.count) setting\(differences.count == 1 ? "" : "s") differ from the default. Reset removes the key from your config, so the default applies again; comments around it are kept.")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(differences) { entry in
                        HStack(alignment: .firstTextBaseline, spacing: SpacingToken.s) {
                            VStack(alignment: .leading, spacing: SpacingToken.xxs) {
                                Text(entry.title)
                                Text("\(entry.keyLabel) = \(entry.currentLabel)  ·  default \(entry.defaultLabel)")
                                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            Spacer(minLength: SpacingToken.s)
                            Button("Reset") { reset(entry) }
                                .accessibilityLabel("Reset \(entry.title) to its default")
                                .accessibilityIdentifier("reset-\(entry.id)")
                        }
                    }
                }
                Text("Bindings, window rules and per-workspace/per-display tables have no single default and are not listed; edit them in their panes or the TOML editor.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { refresh() }
        .onChange(of: model.settingsRevision) { refresh() }
    }

    private func refresh() {
        differences = settingsDifferencesFromDefaults(current: config)
    }

    private func reset(_ entry: SettingsDefaultEntry) {
        ShortcutSettingsModel.shared.activeSettingTitle = entry.title
        persistSettingsConfigEdits(entry.resetEdits, model: model) {
            refresh()
        }
    }
}
