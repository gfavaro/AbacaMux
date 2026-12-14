import AppKit
import SwiftUI
import Common

/// Labs pane: every experimental, off-by-default feature in one place,
/// promoted out of Windows & Layout. Same TOML keys, same defaults,
/// same legacy-key inference as before the move; turning a feature off
/// restores the previous behavior exactly (docs/LABS.md).
struct SettingsLabsView: View, SettingsPersisting {
    @Environment(\.settingsSearchTarget) private var searchTarget
    @State private var showsScrolling = false
    var model: ShortcutSettingsModel
    var settingsModel: ShortcutSettingsModel { model }
    @SettingsDraft("labs.scrolling-minimap", load: { config.labsScrollingMinimapEnabled }) private var labsScrollingMinimap: Bool
    @SettingsDraft("labs.swipe-scrub", load: { config.labs.swipeScrub }) private var labsSwipeScrub: Bool
    @SettingsDraft("labs.center-floats", load: { config.labs.centerFloats }) private var labsCenterFloats: Bool
    @SettingsDraft("labs.dim-inactive-displays", load: { config.labs.dimInactiveDisplays }) private var labsDimInactiveDisplays: Bool
    @SettingsDraft("labs.focus-follows-mouse", load: { config.labsFocusFollowsMouseEnabled }) private var labsFocusFollowsMouse: Bool
    @SettingsDraft("labs.shake-to-toggle-tiling", load: { config.labsShakeToToggleTilingEnabled }) private var labsShakeToToggleTiling: Bool
    @SettingsDraft("scrolling.column-width", load: { Int((config.scrolling.columnWidth * 100).rounded()) }) private var scrollingColumnWidth: Int
    @SettingsDraft("scrolling.edge-preview", load: { config.scrolling.edgePreview }) private var scrollingEdgePreview: Int
    @SettingsDraft("scrolling.center-focused-column", load: { config.scrolling.centerFocusedColumn }) private var scrollingCenter: ScrollingCenterMode
    @SettingsDraft("scrolling.minimap-enabled", load: { config.scrolling.minimapEnabled }) private var scrollingMinimap: Bool

    var body: some View {
        SettingsScrollView {
            labsSettingsSection
            if labsScrollingMinimap { scrollingSettingsSection }
        }
        .navigationTitle("Labs")
        .onChange(of: searchTarget, initial: true) {
            guard let id = searchTarget?.id else { return }
            if id.hasPrefix("scrolling.") || id == SettingsControl.labsScrollingMinimap.id {
                showsScrolling = true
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

}
