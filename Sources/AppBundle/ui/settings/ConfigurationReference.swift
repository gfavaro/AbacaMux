import Foundation
import Common

struct ConfigurationReferenceSection: Identifiable {
    let id: String
    let title: String
    let description: String
    var defaults: String? = nil
    var example: String? = nil
    var pane: SettingsSidebarItem? = nil
}

@MainActor
var configurationReferenceSections: [ConfigurationReferenceSection] {
    // Canonical defaults are the struct initial values in Config.swift: what
    // an omitted TOML key parses to. Deriving from Config() (not the parsed
    // starter config) keeps this reference truthful about removing a key;
    // starter-only seeds (bindings) are
    // called out in their sections instead.
    let defaults = Config()
    func gapDefault(_ value: DynamicConfigValue<Int>) -> Int {
        switch value {
            case .constant(let value): value
            case .perMonitor(_, let fallback): fallback
        }
    }
    return [
        .init(id: "general", title: "General", description: "start-at-login launches AbacaMux at login. auto-reload-config watches the configuration file for changes. switch-pill shows a brief workspace app-icon strip on the changed display after a keyboard, gesture, CLI, external-activation or move-workspace-to-monitor switch (icons, default, or off; Mapa, Tray and HoverBar switches never show it, and window titles are never shown). switch-pill-position anchors it to the bottom (default) or top of that display visible frame. switch-pill-size is small, medium (default, the original size) or large.", defaults: "start-at-login = \(defaults.startAtLogin), auto-reload-config = \(defaults.autoReloadConfig), switch-pill = '\(defaults.switchPill.rawValue)', switch-pill-position = '\(defaults.switchPillPosition.rawValue)', switch-pill-size = '\(defaults.switchPillSize.rawValue)'", pane: .general),
        .init(id: "workspaces", title: "Workspaces", description: "persistent-workspaces lists stable slots in presentation order; these remain available when empty. Numeric entries keep their numbers, named entries keep their names, and custom labels override either. Other empty workspaces close automatically. A requested temporary blank lasts until you leave it; active displays keep their required workspace.", defaults: "persistent-workspaces = []", example: "persistent-workspaces = ['1', '3', 'Code']", pane: .workspaces),
        .init(id: "windows", title: "Windows", description: "Controls new-window tiling, tab groups, pointer focus, shake gestures, default layout, normalization and single-window size. scratchpad-enabled turns on the scratchpad (also toggled from the menu bar). window-actions-delay-ms (0-5000, default 350) sets how long the pointer rests on a window top edge before its action bar appears. fullscreen-width sets a share of usable width for lone windows and AbacaMux fullscreen; a lone window is centered. Width supports display and workspace tables. Legacy single-window-aspect-ratio remains readable when no width is configured. [follow-app-activation] follows app activation to its workspace; exclude-apps lists bundle IDs whose activation leaves focus in place. [labs] scrolling-minimap enables the experimental Scrolling strip, strip map and workspace swipes (off by default; a config already binding Scrolling commands keeps it on). [labs] swipe-scrub (off by default) makes the switch pill follow the fingers and preview the target during a horizontal workspace swipe; swiping back cancels the preview. [labs] center-floats (off by default) centres a window on its display visible rect when layout floating floats it, preserving its floating size. [labs] dim-inactive-displays (off by default) puts a subtle dark wash over every display except the focused workspace's when more than one display is connected; click-through, and the menu bar, Dock, HUDs and native fullscreen are never dimmed. [labs] focus-follows-mouse (off by default) focuses a tiled window after the pointer rests on it for about 150 ms; floating, ScratchPad and unmanaged windows, open menus, held mouse buttons, Mission Control, the Mapa, Settings, HUDs, the menu bar and the Dock never steal focus, and a pointer left resting after a keyboard switch, Space slide or mouse warp must really move first. The legacy root focus-follows-mouse key is still read when the Labs key is absent; an explicit Labs value wins. [labs] shake-to-toggle-tiling (off by default) shakes a dragged window by its title bar to toggle floating/tiling; an explicit legacy root enable-shake-to-toggle-tiling = true keeps it on when the Labs key is absent. [scrolling] sets column width, width presets, edge preview, scroll-to-focus and the strip map.", defaults: "default-root-container-layout = '\(defaults.defaultRootContainerLayout.rawValue)', default-root-container-orientation = '\(defaults.defaultRootContainerOrientation.rawValue)', focus-follows-mouse = \(defaults.focusFollowsMouse), auto-add-new-windows-to-tab-group = \(defaults.autoAddNewWindowsToTabGroup)", example: "[follow-app-activation]\nexclude-apps = ['com.apple.finder']\n\n[scrolling]\nwidth-presets = [0.3333333333333333, 0.5, 0.75, 1]", pane: .windows),
                .init(id: "sidebar", title: "[workspace-sidebar] (legacy)", description: "Retired with the sidebar surface: no panel is created and no layout inset is reserved, whatever these keys say. workspace-labels still name workspaces (the Mapa rename writes them) and chrome-style/frosted-tint still feed the shared theme. Doctor warns while enabled = true remains. There is no Settings page for the dead rail, clock and monitor keys (width, position, show-clock, monitor and friends); edit the TOML to remove them.", defaults: "enabled = \(defaults.legacySidebar.enabled)", pane: .configuration),
        .init(id: "appearance", title: "Appearance", description: "[borders] controls width, colors, stacking and excluded apps. [animations] controls window motion. [gaps] controls spacing. Root appearance chooses system, light or dark for AbacaMux UI. System follows macOS rather than wallpaper or tint. Root accent-color (#RRGGBB) replaces the macOS accent for 'accent' borders, the active tab, the hover bar and mode indicators. workspace-sidebar.chrome-style selects the shared glass or solid surface.", defaults: "appearance = '\(defaults.appearance.rawValue)', borders.width = \(defaults.windowBorders.width), gaps.inner = \(gapDefault(defaults.gaps.inner.horizontal)), gaps.outer = \(gapDefault(defaults.gaps.outer.left)), animations.enabled = \(defaults.animations.enabled), animations.duration-ms = \(defaults.animations.durationMs)", example: "[borders]\nexclude-apps = ['com.apple.ScreenContinuity']", pane: .appearance),
        .init(id: "menu-bar", title: "[menu-bar]", description: "indicator chooses icon, workspace or all-displays for the native menu bar; all-displays lists the workspace each display shows. icon-appearance chooses color or monochrome. workspace-list = 'occupied-first-empty' (default) or 'all' for tray workspace lists; hints = 'compact' (default, one key equivalent), 'full' or 'off' for tray keybinding hints. Settings and file edits use the same TOML values.", defaults: "indicator = '\(defaults.menuBar.indicator.rawValue)', icon-appearance = '\(defaults.menuBar.iconAppearance.rawValue)'", example: "[menu-bar]\nindicator = 'workspace'\nicon-appearance = 'monochrome'", pane: .appearance),
        .init(id: "window-tabs", title: "[window-tabs]", description: "enabled shows tab strips. height sets their height in points.", defaults: "enabled = \(defaults.windowTabs.enabled), height = \(defaults.windowTabs.height)", example: "[window-tabs]\nenabled = true\nheight = 30", pane: .windows),
        .init(id: "workspace-swipe", title: "[workspace-swipe]", description: "Labs, experimental (needs [labs] scrolling-minimap). Three-finger swipes switch workspaces on the display under the pointer, horizontally by default like macOS Spaces (the vertical bottom-to-top swipe opens the Mapa). It uses macOS's own recognition, so Swipe between full-screen applications (horizontal) or Mission Control (vertical) must be on three fingers in Trackpad settings; the direction follows macOS. Enabled by default once Labs is on; set enabled = false to opt out. Finger-tracked previews navigate existing workspaces and stop at boundaries. Release past halfway to commit, otherwise cancel. sensitivity (0.5-2.0, default 1.0) scales how easily a swipe commits: higher commits with less travel or a slower flick, lower needs a longer swipe; the Mapa and Scrolling-strip swipes share the same thresholds. With [labs] swipe-scrub on, the switch pill follows the fingers during a horizontal swipe and previews the target; swiping back cancels the preview. Settling uses animations.duration-ms.", defaults: "enabled = \(defaults.workspaceSwipe.enabled), axis = '\(defaults.workspaceSwipe.axis.rawValue)', sensitivity = \(defaults.workspaceSwipe.sensitivity)", example: "[workspace-swipe]\nenabled = false", pane: .gestures),
        .init(id: "modifier-sides", title: "Modifier sides", description: "[modifiers] accepts alt, cmd, ctrl and shift with both, left or right. Applies to shortcut chords; modifier taps retain their explicit sides. The unused side passes through for normal typing.", defaults: "All modifiers use both sides.", example: "[modifiers]\nalt = 'left'"),
        .init(id: "rules", title: "[[on-window-detected]]", description: "Match exact app-id, app-id-regex, workspace, app-name-regex-substring, window-title-regex-substring or during-winmux-startup. Regex matches are case-insensitive; every supplied condition must match. Rules run in file order; check-further-callbacks = true continues after a match. Declarative actions combine with run: float = true/false, sticky = true (float following workspace switches), ignore = true (unmanaged; cannot combine with the others), workspace = 'name' routing (target should be a named persistent workspace; doctor warns otherwise). Restored windows keep their saved placement instead of replaying these rules. The menu bar can add exact-app floating rules or escaped exact/prefix title rules; an earlier stopping rule opens configuration review instead of being silently overridden.", defaults: "No rules; check-further-callbacks = false.", example: """
        [[on-window-detected]]
        if.app-id = 'com.apple.finder'
        check-further-callbacks = false
        run = 'layout floating'
        """),
        .init(id: "assignments", title: "[workspace-to-monitor-force-assignment]", description: "Assign internal workspace names to displays. Display selectors include uuid:<UUID>, hardware:<vendor>:<model>:<serial>, main, secondary, display numbers and name patterns. While its display is connected, an assigned workspace shows only there; moving it elsewhere is refused. Configure them in Settings → General → Displays.", defaults: "No forced assignments.", example: """
        [workspace-to-monitor-force-assignment]
        '1' = 'main'
        '2' = 'secondary'
        """),
        .init(id: "window-width", title: "Lone-window and fullscreen width", description: "fullscreen-width accepts 0.1 to 1.0 on any display; lone tiled windows and AbacaMux fullscreen are centered. Overrides: workspace/display, workspace, display, global. Named displays beat main/secondary; exact UUID/hardware/number selectors beat names. Layout policies retain their existing selector order.", example: """
        fullscreen-width = 0.70
        [display.'Built-in']
        fullscreen-width = 0.70
        [workspace.3]
        fullscreen-width = 0.80
        [workspace.3.display.'Built-in']
        fullscreen-width = 0.65
        """, pane: .windows),
        .init(id: "workspace-layouts", title: "Per-display workspace modes", description: "[workspace.<internal-name>] sets the workspace-wide arrangement mode and orientation defaults. Master arranges existing top-level groups without changing their nested layouts or tabs. Nested display.<selector> tables override settings on matching displays. Omitted keys inherit workspace/global defaults. Explicit selectors win over name regexes; longer regexes win, then lexical order. Manual commands survive refreshes until resolved settings change. These settings never relocate workspaces.", example: """
        [workspace.1]
        layout = 'dwindle'
        [workspace.1.display.'Built-in']
        layout = 'master'
        orientation = 'vertical'
        """),
        .init(id: "gaps", title: "Per-display gaps", description: "Each [gaps] value accepts a constant or an ordered list of display overrides followed by a fallback. Values are measured in points. Replace the existing key inside [gaps].", defaults: "inner.horizontal = inner.vertical = \(gapDefault(defaults.gaps.inner.horizontal)), outer.left = outer.bottom = outer.top = outer.right = \(gapDefault(defaults.gaps.outer.left)). See Appearance for the spacing controls.", example: """
        [gaps]
        inner.horizontal = [{ monitor.main = 4 }, 8]
        outer.left = [{ monitor.secondary = 12 }, 8]
        """, pane: .appearance),
        .init(id: "keyboard", title: "[key-mapping] and shortcut modes", description: "Keyboard presets: qwerty, dvorak or colemak. [key-mapping.key-notation-to-key-code] adds custom key names. [mode.<name>.binding] defines command shortcuts and sequences; hyper means alt-ctrl-cmd-shift and meh means alt-ctrl-shift; [mode.<name>.binding-tap] defines tap-only shortcuts. A mode can set timeout-ms (0–60000; default 0), show-indicator (default false), indicator-color (#RRGGBB; default system accent), and exit-on-unbound-key (default false; unassigned keys return to main and pass through to the app). The main mode never expires or displays a mode badge.", defaults: "qwerty; no custom key mappings.", example: """
        [key-mapping]
        preset = 'qwerty'

        [key-mapping.key-notation-to-key-code]
        mykey = 'a'

        [mode.main.binding]
        alt-mykey = 'focus left'
        """, pane: .shortcuts),
        .init(id: "next-window", title: "Layout for the next detected window", description: "A command, not a persistent setting. Schedule floating or tiling once; another request replaces it. Existing windows, popups, restored windows and native minimized/fullscreen/hidden windows do not consume it. The explicit layout overrides automatic layout rules and is forgotten when AbacaMux quits.", defaults: "No pending request.", example: """
        [mode.main.binding]
        alt-shift-n = 'layout floating --for-next-detected-window'
        """, pane: .shortcuts),
        .init(id: "automation", title: "Automation callbacks", description: "after-startup-command runs after startup. on-focus-changed, on-focused-monitor-changed and on-mode-changed run after the corresponding focus or mode changes. on-display-changed runs after a settled display topology change; shell commands receive WINMUX_DISPLAYS and WINMUX_PREV_DISPLAYS. They accept a AbacaMux command or an array of commands. exec-on-workspace-change instead accepts an executable followed by its arguments.", defaults: "on-focused-monitor-changed = \(tomlStringArray(defaults.onFocusedMonitorChanged.map { $0.args.description }.joined(separator: "\n"))); other callbacks are empty. Mouse warp is explicit-only and off by default; opt in with the example or bind 'ctl warp'.", example: """
        on-display-changed = []
        on-focus-changed = []
        on-focused-monitor-changed = ['move-mouse monitor-lazy-center']
        on-mode-changed = []
        after-startup-command = []
        exec-on-workspace-change = []
        """, pane: .automation),
        .init(id: "exec", title: "[exec] and [exec.env-vars]", description: "Commands inherit the app’s environment. When [exec] is omitted, PATH receives /opt/homebrew/bin:/opt/homebrew/sbin before the inherited PATH. Defining [exec] replaces that implicit configuration; add PATH explicitly to retain the prefix. Variables support ${NAME} interpolation. exec-and-forget prepends this app’s bundled CLI directory to PATH so hooks can call winmuxx after a Finder launch.", defaults: "inherit-env-vars = true; Homebrew PATH prefix when [exec] is absent.", example: """
        [exec]
        inherit-env-vars = true

        [exec.env-vars]
        PATH = '/opt/homebrew/bin:/opt/homebrew/sbin:${PATH}'
        """),
        .init(id: "labels", title: "Workspace labels", description: "Use internal workspace names as workspace-label keys. Labels change the visible name, not the identity or assignments.", defaults: "No workspace labels.", example: """
        [workspace-sidebar.workspace-labels]
        '1' = 'Terminal'
        """),
        .init(id: "legacy", title: "Legacy options", description: "minimum-workspace-count is removed; startup migration converts its count to explicit persistent-workspaces names. Legacy menu-bar preferences are imported into TOML once, with existing TOML taking precedence. shortcuts-preset, window-tabs.double-sided-windows, workspace-sidebar.project-labels/project-colors and workspace-sidebar.appearance/background are removed from the config file at launch; chrome-style determines the effective appearance and frosted-tint still applies to glass. Projects are removed: the project/move-node-to-project commands are legacy stubs failing with a clear message, and workspaces from old projects fold into the flat list. dimming.inactive-windows (the inactive-window dimmer and no-peek command are removed), after-login-command, non-empty-workspaces-root-containers-layout-on-startup, indent-for-nested-containers-with-the-same-orientation and use-liquid-glass are removed from the config file at launch.", defaults: "Use the current Settings controls for new configurations.")
    ]
}
