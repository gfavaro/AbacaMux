import AppKit
import SwiftUI
import Common

struct ShortcutBehaviorSettingsView: View, SettingsPersisting {
    @Environment(\.settingsSearchTarget) private var searchTarget
    @State private var showsNormalization = false
    @State private var showsNewWindowMore = false
    @State private var showsWindowActions = false
    @State private var showsOrientation = false
    @State private var showsLoneWindows = false
    @State private var showsMaster = false
    @State private var showsScrolling = false
    @State private var showsFollowActivation = false
    @State private var showsTabOptions = false
    @State private var showsAdvancedLayout = false
    private var minimums = PersistedAppMinimums.shared
    var model: ShortcutSettingsModel
    var settingsModel: ShortcutSettingsModel { model }
    @SettingsDraft("window-tabs.enabled", load: { config.windowTabs.enabled }) private var tabEnabled: Bool
    @SettingsDraft("window-tabs.height", load: { config.windowTabs.height }) private var tabHeight: Int
    @SettingsDraft("master.size", load: { Int((config.master.size * 100).rounded()) }) private var masterSize: Int
    @SettingsDraft("scrolling.column-width", load: { Int((config.scrolling.columnWidth * 100).rounded()) }) private var scrollingColumnWidth: Int
    @SettingsDraft("scrolling.edge-preview", load: { config.scrolling.edgePreview }) private var scrollingEdgePreview: Int
    @SettingsDraft("scrolling.center-focused-column", load: { config.scrolling.centerFocusedColumn }) private var scrollingCenter: ScrollingCenterMode
    @SettingsDraft("scrolling.minimap-enabled", load: { config.scrolling.minimapEnabled }) private var scrollingMinimap: Bool
    @SettingsDraft("labs.scrolling-minimap", load: { config.labsScrollingMinimapEnabled }) private var labsScrollingMinimap: Bool
    @SettingsDraft("labs.swipe-scrub", load: { config.labs.swipeScrub }) private var labsSwipeScrub: Bool
    @SettingsDraft("labs.center-floats", load: { config.labs.centerFloats }) private var labsCenterFloats: Bool
    @SettingsDraft("labs.dim-inactive-displays", load: { config.labs.dimInactiveDisplays }) private var labsDimInactiveDisplays: Bool
    @SettingsDraft("scratchpad-enabled", load: { config.scratchpadEnabled }) private var scratchpadEnabled: Bool
    @SettingsDraft("master.side", load: { config.master.side }) private var masterSide: MasterSide
    @SettingsDraft("follow-app-activation.enabled", load: { config.followAppActivation.enabled }) private var followAppActivation: Bool
    @SettingsDraft("automatically-tile-new-windows", load: { config.automaticallyTileNewWindows }) private var automaticallyTileNewWindows: Bool
    @SettingsDraft("auto-add-new-windows-to-tab-group", load: { config.autoAddNewWindowsToTabGroup }) private var autoAddNewWindowsToTabGroup: Bool
    @SettingsDraft("labs.shake-to-toggle-tiling", load: { config.labsShakeToToggleTilingEnabled }) private var labsShakeToToggleTiling: Bool
    @SettingsDraft("automatically-unhide-macos-hidden-apps", load: { config.automaticallyUnhideMacosHiddenApps }) private var automaticallyUnhideMacosHiddenApps: Bool
    @SettingsDraft("default-root-container-layout", load: { config.defaultRootLayoutChoice }) private var defaultLayout: DefaultRootLayoutChoice
    @SettingsDraft("default-root-container-orientation", load: { config.defaultRootContainerOrientation }) private var defaultOrientation: DefaultContainerOrientation
    @SettingsDraft("enable-normalization-flatten-containers", load: { config.enableNormalizationFlattenContainers }) private var flattenContainers: Bool
    @SettingsDraft("enable-normalization-opposite-orientation-for-nested-containers", load: { config.enableNormalizationOppositeOrientationForNestedContainers }) private var normalizeNestedContainers: Bool
    @SettingsDraft("labs.focus-follows-mouse", load: { config.labsFocusFollowsMouseEnabled }) private var labsFocusFollowsMouse: Bool
    @State private var confirmsForgetAllMinimums = false
    @State private var confirmsForgetApp: AppMinimumEvidence?
    @State private var fitIssues: [WorkspaceFitIssue] = []

    @SettingsDraft("fullscreen-height", load: { config.fullscreenHeight ?? 1.0 }) private var fullscreenHeight: Double
    @SettingsDraft("fullscreen-width", load: { config.fullscreenWidth ?? 1.0 }) private var fullscreenWidth: Double

    @SettingsDraft("window-actions-hold", load: { config.windowActionsHold }) private var windowActionsHold: WindowActionsHold
    @SettingsDraft("window-actions-delay-ms", load: { config.windowActionsDelayMs }) private var windowActionsDelayMs: Int

    var body: some View {
        SettingsScrollView {
            SettingsSection("New windows") {
                SettingsToggle(.automaticallyTileNewWindows, isOn: $automaticallyTileNewWindows, help: "Place new windows in the current tiled layout.") { persistRootBool("automatically-tile-new-windows", automaticallyTileNewWindows) }
                DisclosureGroup("More new-window options", isExpanded: $showsNewWindowMore) {
                SettingsToggle(.autoAddNewWindowsToTabGroup, isOn: $autoAddNewWindowsToTabGroup, help: "Keep new windows in the selected stack instead of creating a new tile.") { persistRootBool("auto-add-new-windows-to-tab-group", autoAddNewWindowsToTabGroup) }
                SettingsToggle(.automaticallyUnhideApps, isOn: $automaticallyUnhideMacosHiddenApps, help: "Restore apps macOS has hidden when they receive focus.") { persistRootBool("automatically-unhide-macos-hidden-apps", automaticallyUnhideMacosHiddenApps) }
                }
            }
            DisclosureGroup("Window actions", isExpanded: $showsWindowActions) {
                SettingsPicker("Hold to show window actions", id: "window-actions-hold", selection: $windowActionsHold,
                               help: "Show the hover bar on the window under the pointer or on the focused window.") {
                    Text("Off").tag(WindowActionsHold.off)
                    Text("Option + Shift").tag(WindowActionsHold.optionShift)
                    Text("Control + Shift").tag(WindowActionsHold.controlShift)
                    Text("Command + Shift").tag(WindowActionsHold.commandShift)
                } onChange: { persistRootString("window-actions-hold", windowActionsHold.rawValue) }
                SettingsStepper(.windowActionsDelay, value: $windowActionsDelayMs, range: 0 ... 5000,
                                help: "How long the pointer rests on a window's top edge before its action bar appears.", unit: "ms") {
                    persistSettingsConfig(section: nil, key: "window-actions-delay-ms",
                        renderedValue: "\(windowActionsDelayMs)", model: model)
                }
            }
            SettingsSection("New Workspace Layout") {
                SettingsPictogramPicker(title: SettingsControl.defaultLayout.title, id: SettingsControl.defaultLayout.id,
                    selection: $defaultLayout, options: [
                        .init(value: DefaultRootLayoutChoice.container(.dwindle), title: "Dwindle", pictogram: .dwindle),
                        .init(value: DefaultRootLayoutChoice.container(.master), title: "Master", pictogram: .master),
                        .init(value: DefaultRootLayoutChoice.container(.tiles), title: "Tiles", pictogram: .tiles),
                        .init(value: DefaultRootLayoutChoice.container(.tabGroup), title: "Tabbed", pictogram: .tabbed),
                    ] + (labsScrollingMinimap
                        ? [.init(value: DefaultRootLayoutChoice.scrolling, title: "Scrolling (Labs)", pictogram: .scrolling)]
                        : []),
                    help: "Used for new workspaces. Dwindle splits the focused area for each new window; Master keeps one main window with the others beside it; Scrolling lays the windows out as a strip of columns.") {
                    persistRootString("default-root-container-layout", defaultLayout.rawValue)
                }
                SettingsDescription("Note: choosing Dwindle also updates existing tiled workspaces, not just new ones.")
                DisclosureGroup("Orientation", isExpanded: $showsOrientation) {
                SettingsPicker(.defaultOrientation, selection: $defaultOrientation, help: "Controls how new tiled containers split.") {
                    Text("Automatic").tag(DefaultContainerOrientation.auto)
                    Text("Horizontal").tag(DefaultContainerOrientation.horizontal)
                    Text("Vertical").tag(DefaultContainerOrientation.vertical)
                } onChange: { persistRootString("default-root-container-orientation", defaultOrientation.rawValue) }
                .pickerStyle(.segmented)
                }
            }
            SettingsLayoutSpacingSection(model: model)
            SettingsWorkspaceLayoutSection(model: model)
            DisclosureGroup("Lone windows and fullscreen", isExpanded: $showsLoneWindows) {
                HStack {
                    Text("Size preset")
                    Spacer()
                    Button("Full") { applySizePreset(width: 1, height: 1) }
                    Button("Wide") { applySizePreset(width: 0.75, height: 1) }
                    Button("Centered") { applySizePreset(width: 0.75, height: 0.85) }
                }
                SettingsStepper(.fullscreenWidth, value: Binding(
                    get: { Int((fullscreenWidth * 100).rounded()) },
                    set: { fullscreenWidth = Double($0) / 100 }), range: 10...100,
                    help: "Share of the available width for a lone tiled window or AbacaMux fullscreen. A display can use its own width in Settings › General › Displays, and that takes priority.", unit: "%") {
                    persistConfig(section: nil, key: "fullscreen-width", value: String(format: "%.2f", fullscreenWidth))
                }
                SettingsStepper(.fullscreenHeight, value: Binding(
                    get: { Int((fullscreenHeight * 100).rounded()) },
                    set: { fullscreenHeight = Double($0) / 100 }), range: 10...100,
                    help: "Share of available height for a lone tiled window or AbacaMux fullscreen.", unit: "%") {
                    persistConfig(section: nil, key: "fullscreen-height", value: String(format: "%.2f", fullscreenHeight))
                }
                Text("Applies after outer gaps. Lone windows and fullscreen stay centered.")
                    .font(.callout).foregroundStyle(.secondary)
                if let width = focus.workspace.windowWidthSettings.fullscreenWidth {
                    Text("Current workspace: \(Int((width * 100).rounded()))% · \(focus.workspace.workspaceMonitor.name)")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("Current workspace uses the legacy aspect-ratio setting. Saving a width switches to percentage sizing.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Text("Resizing width keeps the window tiled. Changing height makes it floating and preserves the gesture’s size and position.")
                    .font(.callout).foregroundStyle(.secondary)

            }
            masterSettingsSection
            SettingsSection("Scratchpad") {
                SettingsToggle(.scratchpadEnabled, isOn: $scratchpadEnabled,
                    help: "Stash a floating or tiled window and summon it as a float on any workspace (scratchpad stash / toggle / tile-here / return). Also in the menu bar Scratchpad submenu and on a window's hover bar; bind keys in Settings \u{2192} Shortcuts \u{2192} Scratchpad. Membership lasts until AbacaMux restarts or you turn this off.") {
                    persistRootBool("scratchpad-enabled", scratchpadEnabled)
                }
            }
            labsSettingsSection
            if labsScrollingMinimap { scrollingSettingsSection }
            SettingsSection("Pointer focus") {
                Text("Focus follows mouse is an experimental Labs feature now: toggle it in Labs above. Mouse clicks and window manipulation always take priority.")
                    .font(.callout).foregroundStyle(.secondary)
                DisclosureGroup("Follow app activation", isExpanded: $showsFollowActivation) {
                SettingsToggle(.followAppActivation, isOn: $followAppActivation,
                    help: "When another app comes to the front (Dock, Cmd-Tab, a notification), focus follows it to its workspace. A floating window on a hidden workspace comes to the current one instead.") {
                    persistConfig(section: "follow-app-activation", key: "enabled", value: followAppActivation ? "true" : "false")
                }
                }
            }
            SettingsSection("Mouse and trackpad") {
                ForEach(windowMouseGestures(shakeEnabled: config.labsShakeToToggleTilingEnabled, labsEnabled: labsScrollingMinimap), id: \.gesture) { item in
                    LabeledContent(item.gesture) { Text(item.effect).multilineTextAlignment(.trailing) }
                }
            }
            SettingsSection("Window tabs") {
                SettingsTabGroupPreview(enabled: tabEnabled)
                SettingsToggle(.tabEnabled, isOn: $tabEnabled, help: "Display browser-like tabs for stacked windows. A Tabbed workspace always shows its bar, since that is how you switch windows there, even with this off.") { persistConfig(section: "window-tabs", key: "enabled", value: tabEnabled ? "true" : "false") }
                DisclosureGroup("Tab strip options", isExpanded: $showsTabOptions) {
                SettingsStepper("Tab strip height", id: "window-tabs.height", value: $tabHeight, range: 21...200, help: "Height of the tab bar, in tab groups and Tabbed workspaces (which use it even when tab strips are off), and of the zone at the top of a tab group that accepts a dragged window as a new tab.") { persistConfig(section: "window-tabs", key: "height", value: "\(tabHeight)") }
                }
            }
            DisclosureGroup("Advanced layout", isExpanded: $showsAdvancedLayout) {
                DisclosureGroup("Minimum sizes and layout fit") {
                    learnedMinimumsSection
                    fitDiagnosticsSection
                }
                DisclosureGroup("Container normalization", isExpanded: $showsNormalization) {
                SettingsToggle("Flatten matching containers", id: "enable-normalization-flatten-containers", isOn: $flattenContainers, help: "Simplify adjacent containers with the same layout orientation.") { persistRootBool("enable-normalization-flatten-containers", flattenContainers) }
                SettingsToggle("Normalize nested orientations", id: "enable-normalization-opposite-orientation-for-nested-containers", isOn: $normalizeNestedContainers, help: "Avoid nested tiled containers with the same orientation.") { persistRootBool("enable-normalization-opposite-orientation-for-nested-containers", normalizeNestedContainers) }
                }
            }

        }
        .navigationTitle("Windows & Layout")
        .onChange(of: searchTarget, initial: true) {
            guard let id = searchTarget?.id else { return }
            if [SettingsControl.flattenContainers.id, SettingsControl.normalizeNestedContainers.id].contains(id) {
                showsAdvancedLayout = true
                showsNormalization = true
            }
            if ["auto-add-new-windows-to-tab-group", "automatically-unhide-macos-hidden-apps"].contains(id) { showsNewWindowMore = true }
            if id == "window-actions-hold" { showsWindowActions = true }
            if id == "default-root-container-orientation" { showsOrientation = true }
            if ["fullscreen-width", "fullscreen-height"].contains(id) { showsLoneWindows = true }
            if id.hasPrefix("master.") { showsMaster = true }
            if id.hasPrefix("scrolling.") || id == SettingsControl.labsScrollingMinimap.id { showsScrolling = true }
            if id.hasPrefix("follow-app-activation.") { showsFollowActivation = true }
            if id == "window-tabs.height" { showsTabOptions = true }
        }
        .onAppear { refreshFitDiagnostics() }
        .onChange(of: minimums.revision) { refreshFitDiagnostics() }
        .confirmationDialog("Forget all learned minimum sizes?", isPresented: $confirmsForgetAllMinimums, titleVisibility: .visible) {
            Button("Forget All", role: .destructive) { minimums.forgetAll() }
        } message: {
            Text("AbacaMux will relearn app minimums from future resize attempts.")
        }
        .confirmationDialog("Forget this app's learned minimum size?", isPresented: Binding(
            get: { confirmsForgetApp != nil },
            set: { if !$0 { confirmsForgetApp = nil } }
        ), titleVisibility: .visible) {
            Button("Forget", role: .destructive) {
                if let evidence = confirmsForgetApp { minimums.forget(evidence.bundleId) }
                confirmsForgetApp = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let evidence = confirmsForgetApp {
                Text("\(minimumAppName(evidence.bundleId)) (\(evidence.bundleId)) will be tiled without its learned minimum until relearned.")
            }
        }

    }

    private var learnedMinimumsSection: some View {
        SettingsSection("Learned minimum sizes") {
            if minimums.snapshot.isEmpty {
                Text("No confirmed app minimum sizes have been saved.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(minimums.snapshot) { evidence in
                    HStack(spacing: SpacingToken.m) {
                        Image(nsImage: minimumAppIcon(evidence.bundleId))
                            .resizable().frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: SpacingToken.xxs) {
                            Text(minimumAppName(evidence.bundleId)).font(.body)
                            Text(evidence.bundleId).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: SpacingToken.s)
                        VStack(alignment: .trailing, spacing: SpacingToken.xxs) {
                            Text(minimumSizeDescription(evidence.size)).font(.callout.monospacedDigit())
                            if !evidence.unknownAxes.isEmpty {
                                Text("Unknown \(evidence.unknownAxes.joined(separator: ", "))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button("Forget") { confirmsForgetApp = evidence }
                            .buttonStyle(.borderless)
                    }
                    .padding(.vertical, SpacingToken.xs)
                }
                Button("Forget All…", role: .destructive) { confirmsForgetAllMinimums = true }
                    .padding(.top, SpacingToken.xs)
            }
            Text("Only stable, confirmed resize refusals are saved. Forgetting an app also clears its current evidence and prevents an older saved snapshot from restoring it.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var fitDiagnosticsSection: some View {
        SettingsSection("Layout fit diagnostics") {
            if fitIssues.isEmpty {
                Text("No tiled group exceeds its available layout area.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(fitIssues) { issue in
                    VStack(alignment: .leading, spacing: SpacingToken.xs) {
                        Text("Tiled group minimum exceeds its layout area")
                            .font(.body)
                        Text("\(workspaceTitle(workspaceDisplayName(runtime.workspaces.workspaceById[issue.workspaceId]?.name ?? issue.workspaceId.rawValue))) · minimum \(minimumSizeDescription(issue.minimumSize)) · available \(minimumSizeDescription(issue.availableSize))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, SpacingToken.xs)
                }
            }
        }
    }

    private func refreshFitDiagnostics() {
        fitIssues = workspaceFitIssues(in: orderedWorkspacesForPresentation())
    }

    private var scrollingSettingsSection: some View {
        DisclosureGroup("Scrolling workspaces (Labs, experimental)", isExpanded: $showsScrolling) {
            SettingsStepper("New column width", id: "scrolling.column-width", value: $scrollingColumnWidth, range: 10...100,
                help: "Share of the display a new column takes on the strip.", unit: "%") {
                persistConfig(section: "scrolling", key: "column-width", value: String(Double(scrollingColumnWidth) / 100))
            }
            SettingsStepper("Edge preview", id: "scrolling.edge-preview", value: $scrollingEdgePreview, range: 0...40,
                help: "How much of a column off the display stays visible at its edge.", unit: "pt") {
                persistConfig(section: "scrolling", key: "edge-preview", value: "\(scrollingEdgePreview)")
            }
            SettingsPicker("Scroll to focus", id: "scrolling.center-focused-column", selection: $scrollingCenter,
                help: "How the strip scrolls when focus moves to a column: just far enough, centring it when it would be cut off, or always centring it.") {
                Text("Just enough").tag(ScrollingCenterMode.never)
                Text("Center when cut off").tag(ScrollingCenterMode.onOverflow)
                Text("Always center").tag(ScrollingCenterMode.always)
            } onChange: { persistConfig(section: "scrolling", key: "center-focused-column", value: "'\(scrollingCenter.rawValue)'") }
            SettingsToggle("Show the strip map", id: "scrolling.minimap-enabled", isOn: $scrollingMinimap,
                help: "A map of the strip's columns appears while you scroll it and with Toggle Strip Map; click a column to go to it, or drag it to reorder.") {
                persistConfig(section: "scrolling", key: "minimap-enabled", value: scrollingMinimap ? "true" : "false")
            }
        }
    }

    private var labsSettingsSection: some View {
        SettingsSection("Labs") {
            SettingsToggle(.labsScrollingMinimap, isOn: $labsScrollingMinimap,
                help: "Experimental. Scrolling lays a workspace out as a strip of columns with a strip map (minimap), and three-finger swipes switch workspaces or pan the strip. Off removes the layout, map, swipe receiver and their menus; existing Scrolling workspaces keep rendering so windows are never stranded. A config that already binds Scrolling commands keeps it on until you turn it off here.") {
                persistConfig(section: "labs", key: "scrolling-minimap", value: labsScrollingMinimap ? "true" : "false")
            }
            SettingsToggle(.labsSwipeScrub, isOn: $labsSwipeScrub,
                help: "Experimental. During a horizontal three-finger workspace swipe, the switch pill follows your fingers and previews the workspace you are heading to; swiping back cancels the preview. Needs Scrolling + minimap (Labs) above and the horizontal workspace swipe; off by default.") {
                persistConfig(section: "labs", key: "swipe-scrub", value: labsSwipeScrub ? "true" : "false")
            }
            SettingsToggle(.labsCenterFloats, isOn: $labsCenterFloats,
                help: "Experimental. When a window starts floating (layout floating), center it on its display, keeping its floating size. Off by default; windows that are already floating never move.") {
                persistConfig(section: "labs", key: "center-floats", value: labsCenterFloats ? "true" : "false")
            }
            SettingsToggle(.labsDimInactiveDisplays, isOn: $labsDimInactiveDisplays,
                help: "Experimental. With more than one display connected, put a subtle dark wash over every display except the focused workspace's, so the display in use reads at a glance. Click-through; the menu bar, Dock, HUDs and native fullscreen are never dimmed. Off by default.") {
                persistConfig(section: "labs", key: "dim-inactive-displays", value: labsDimInactiveDisplays ? "true" : "false")
            }
            SettingsToggle(.labsFocusFollowsMouse, isOn: $labsFocusFollowsMouse,
                help: "Experimental. Rest the pointer on a tiled window for about 150 ms to focus it. Floating, ScratchPad and unmanaged windows, open menus, held mouse buttons, Mission Control, the Mapa, Settings, HUDs, the menu bar and the Dock never steal focus, and a pointer left resting after a keyboard switch or mouse warp does not either — it has to really move first. Off by default; a legacy root focus-follows-mouse = true keeps it on until you set it here.") {
                persistConfig(section: "labs", key: "focus-follows-mouse", value: labsFocusFollowsMouse ? "true" : "false")
            }
            SettingsToggle(.shakeToToggleTiling, isOn: $labsShakeToToggleTiling,
                help: "Experimental. Shake a window by its title bar while dragging it to switch between floating and tiled. Off by default; a legacy root enable-shake-to-toggle-tiling = true keeps it on until you set it here.") {
                persistConfig(section: "labs", key: "shake-to-toggle-tiling", value: labsShakeToToggleTiling ? "true" : "false")
            }
        }
    }

    private var masterSettingsSection: some View {
        DisclosureGroup("Master workspaces", isExpanded: $showsMaster) {
            SettingsStepper("Main window size", id: "master.size", value: $masterSize, range: 10...90,
                help: "Share of the display the main window takes. Dragging the split changes it per workspace.", unit: "%") {
                persistConfig(section: "master", key: "size", value: String(Double(masterSize) / 100))
            }
            SettingsPicker("Main window side", id: "master.side", selection: $masterSide, help: "Where the main window sits; the stack takes the other side.") {
                Text("Left").tag(MasterSide.left)
                Text("Right").tag(MasterSide.right)
                Text("Top").tag(MasterSide.top)
                Text("Bottom").tag(MasterSide.bottom)
            } onChange: { persistConfig(section: "master", key: "side", value: "'\(masterSide.rawValue)'") }
        }
    }

    private func applySizePreset(width: Double, height: Double) {
        fullscreenWidth = width
        fullscreenHeight = height
        persistSettingsConfigEdits([
            .init(section: nil, key: "fullscreen-width", renderedValue: String(width)),
            .init(section: nil, key: "fullscreen-height", renderedValue: String(height)),
        ], model: model, draftIDs: ["fullscreen-width", "fullscreen-height"])
    }

}


private func minimumAppName(_ bundleId: String) -> String {
    NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first?.localizedName
        ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId).flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String }
        ?? bundleId
}

private func minimumAppIcon(_ bundleId: String) -> NSImage {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
        return NSWorkspace.shared.icon(forFile: url.path)
    }
    return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: "Application") ?? NSImage(size: NSSize(width: 24, height: 24))
}

private func minimumSizeDescription(_ size: CGSize) -> String {
    let width = size.width == 0 ? "?" : String(Int(size.width.rounded()))
    let height = size.height == 0 ? "?" : String(Int(size.height.rounded()))
    return "\(width) × \(height)"
}

/// The pointer and trackpad gestures AbacaMux responds to, listed on Settings → Windows.
/// They have no controls of their own, so they were only discoverable from the README.
func windowMouseGestures(shakeEnabled: Bool, labsEnabled: Bool = true) -> [(gesture: String, effect: String)] {
    var gestures: [(gesture: String, effect: String)] = [
        ("Drag a window onto another's middle", "Swap the two windows"),
        ("Drag onto another window's side", "Place it beside that window"),
        ("Drag onto another window's top strip", "Add it to that window's tabs"),
        ("Drag a tab out of its strip", "Take the window out of the group"),
        ("Drag a tiled window's edge", "Resize it and its neighbours"),
        ("Drag a window onto a Mapa card", "Move it to that workspace"),
        ("Rest the pointer on a tab group's top edge", "Open the hover bar"),
    ]
    if labsEnabled {
        gestures += [
            ("Three-finger swipe up or down", "Switch workspace, when Workspace swipes is on (Labs)"),
            ("Three-finger swipe left or right", "Scroll a Scrolling workspace's strip (Labs)"),
        ]
    }
    if shakeEnabled { gestures.insert(("Shake a window while dragging it", "Toggle floating and tiling"), at: 6) }
    return gestures
}
