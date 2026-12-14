import AppKit
import Common
import HotKey
import OrderedCollections

func getDefaultConfigUrlFromProject() -> URL {
    var url = URL(filePath: #filePath)
    check(FileManager.default.fileExists(atPath: url.path))
    while !FileManager.default.fileExists(atPath: url.appending(component: ".git").path), url.path != "/" {
        url.deleteLastPathComponent()
    }
    let projectRoot: URL = url
    return projectRoot.appending(component: "resources/default-config.toml")
}
var defaultConfigUrl: URL {
    if isUnitTest {
        return getDefaultConfigUrlFromProject()
    } else {
        return Bundle.main.url(forResource: "default-config", withExtension: "toml")
            // Useful for debug builds that are not app bundles
            ?? getDefaultConfigUrlFromProject()
    }
}
@MainActor let defaultConfig: Config = {
    let parsedConfig = parseConfig(Result { try String(contentsOf: defaultConfigUrl, encoding: .utf8) }.getOrDie())
    if !parsedConfig.errors.isEmpty {
        die("Can't parse default config: \(parsedConfig.errors)")
    }
    return parsedConfig.config
}()
// Domain accessors; storage and lifetime belong to the runtime.
@MainActor var config: Config {
    get { runtime.configuration.value }
    set { runtime.configuration.value = newValue }
}
@MainActor var configUrl: URL {
    get { runtime.configuration.url }
    set { runtime.configuration.url = newValue }
}

/// Canonical defaults live in these struct initial values (and the sub-structs
/// below): a TOML key that is absent parses to the value here, so removing a
/// key restores its default. `resources/default-config.toml` (the starter /
/// reference config) mirrors them; `ConfigBootstrapTest`'s parity test fails
/// if the two drift. The only starter-only content is the seeded bindings
/// and `config-version = 2`; mouse warp is explicit-only, off by default. `fullscreenWidth` stays nil
/// here as a sentinel: parsing fills in 1.0 unless the legacy
/// `single-window-aspect-ratio` key is present.
struct Config: ConvenienceCopyable {
    var appearance: AppAppearance = .system
    /// `#RRGGBB` from root `accent-color`; nil follows the system accent (see `winMuxAccentColor`).
    var accentColor: String?
    var configVersion: Int = 1
    var afterStartupCommand: [any Command] = []
    var enableNormalizationFlattenContainers: Bool = true
    var defaultRootContainerLayout: Layout = .dwindle
    /// `default-root-container-layout = 'scrolling'`: new workspaces start as a Scrolling strip
    /// over a tiles root.
    var defaultWorkspaceScrolling = false
    /// The single `default-root-container-layout` key, which also names the Scrolling arrangement.
    var defaultRootLayoutChoice: DefaultRootLayoutChoice {
        get { defaultWorkspaceScrolling ? .scrolling : .container(defaultRootContainerLayout) }
        set {
            switch newValue {
                case .container(let layout): defaultRootContainerLayout = layout; defaultWorkspaceScrolling = false
                case .scrolling: defaultRootContainerLayout = .tiles; defaultWorkspaceScrolling = true
            }
        }
    }
    var defaultRootContainerOrientation: DefaultContainerOrientation = .auto
    var startWorkspacesOnMainMonitor: Bool = false
    var startAtLogin: Bool = false
    var noopBeep: Bool = false
    var autoReloadConfig: Bool = true
    var automaticallyUnhideMacosHiddenApps: Bool = false
    var automaticallyTileNewWindows: Bool = true
    /// Legacy root `enable-shake-to-toggle-tiling`. The gesture lives in
    /// Labs now (`[labs] shake-to-toggle-tiling`, off by default); this key
    /// is still parsed so an existing config that opted in explicitly
    /// (`= true`) keeps it on until the Labs key is set. Absent reads as
    /// false, which is the new default. See `labsShakeToToggleTilingEnabled`.
    var enableShakeToToggleTiling: Bool = false
    var windowActionsHold: WindowActionsHold = .off
    var windowActionsDelayMs: Int = 350
    var scratchpadEnabled = false
    var switchPill: SwitchPillMode = .icons
    var switchPillPosition: SwitchPillPosition = .bottom
    var switchPillSize: SwitchPillSize = .medium
    /// Legacy root `focus-follows-mouse`. The feature lives in Labs now
    /// (`[labs] focus-follows-mouse`); this key is still parsed so an
    /// existing config that opted in keeps it on until the Labs key is
    /// set explicitly. See `labsFocusFollowsMouseEnabled`.
    var focusFollowsMouse: Bool = false
    var master = MasterConfig()
    var followAppActivation = FollowAppActivationConfig()
    var workspaceSwipe = WorkspaceSwipeConfig()
    var scrolling = ScrollingConfig()
    var labs = LabsConfig()
    /// Resolved `[labs] scrolling-minimap` after inference from existing
    /// Scrolling use in the config; the single gate every Labs surface reads.
    var labsScrollingMinimapEnabled = false
    /// Resolved `[labs] focus-follows-mouse` after inference from the
    /// legacy root key; the single gate pointer focus reads.
    var labsFocusFollowsMouseEnabled = false
    /// Resolved `[labs] shake-to-toggle-tiling` after inference from the
    /// legacy root key; the single gate shake recognition reads.
    var labsShakeToToggleTilingEnabled = false
    var enableNormalizationOppositeOrientationForNestedContainers: Bool = true
    var persistentWorkspaces: OrderedSet<String> = []
    var execOnWorkspaceChange: [String] = [] // Kept for AeroSpace configs.
    var modifierSides = ModifierSides()
    var keyMapping = KeyMapping()
    var execConfig: ExecConfig = ExecConfig()

    var onFocusChanged: [any Command] = []
    var onFocusedMonitorChanged: [any Command] = []
    var onDisplayChanged: [any Command] = []

    var autoAddNewWindowsToTabGroup: Bool = true
    var fullscreenHeight: Double?
    var fullscreenWidth: Double?
    var displayWindowSettings: [WorkspaceDisplayLayout] = []
    var singleWindowAspectRatio: DynamicConfigValue<Double> = .constant(1.5)
    var gaps: Gaps = .default
    var legacySidebar = LegacySidebarConfig()
    var mapa = MapaConfig()
    var menuBar = MenuBarConfig()
    var windowTabs = WindowTabsConfig()
    var windowBorders = WindowBordersConfig()
    var animations = AnimationsConfig()
    var workspaceLayouts: [String: WorkspaceLayoutConfig] = [:]
    var workspaceToMonitorForceAssignment: [String: [MonitorDescription]] = [:]
    var modes: [String: Mode] = [:]
    var onWindowDetected: [WindowDetectedCallback] = []
    var onModeChanged: [any Command] = []
}

enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }
    var nativeAppearance: NSAppearance? {
        switch self {
            case .system: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum DefaultContainerOrientation: String {
    case horizontal, vertical, auto
}

enum LegacySidebarPosition: String, CaseIterable, Sendable { case left, right }
enum LegacySidebarHeightMode: String, CaseIterable, Sendable { case standard, centered, full }

struct LegacySidebarConfig: ConvenienceCopyable, Equatable, Sendable {
    /// Legacy: the sidebar surface is retired (mapa-first). The table still
    /// parses for workspace labels and shared chrome theme keys.
    var enabled: Bool = false
    var enableFocus: Bool = false
    var stayOnTop: Bool = true
    var autoHide: Bool = false
    var alwaysExpanded: Bool = false
    var collapsedWidth: Int = 50
    var width: Int = 280
    var monitor: [MonitorDescription] = []
    var showClock: Bool = false
    var showSeconds: Bool = true
    var showDate: Bool = false
    var showWeekday: Bool = true
    var menuBarBackground = false
    var frostedTint: ChromeFrostedTint = .automatic
    // The chrome style is the single surface choice; it decides the effective appearance.
    var effectiveAppearance: ChromeSurfaceKind { chromeStyle == .solid ? .custom : .system }
    var chromeStyle: ChromeStyle = .liquidGlass
    var solidChromeColor: ChromeSolidColor = .midnight
    var solidChromeCustomColor: String = "#191B20"
    var position: LegacySidebarPosition = .left
    /// Canonical mode; the optional type only lets programmatic fixtures
    /// express "unset", which geometry treats exactly like `.standard`.
    var heightMode: LegacySidebarHeightMode? = .standard
    var workspaceLabels: [String: String] = [:]
}

enum ChromeSurfaceKind: String, CaseIterable, Identifiable, Sendable {
    case system
    case custom

    var id: String { rawValue }
}

enum ChromeFrostedTint: String, CaseIterable, Identifiable, Sendable {
    case automatic, white, black, cyan, pink, indigo, purple, ice, aurora

    var id: String { rawValue }

}

enum ChromeStyle: String, CaseIterable, Identifiable, Sendable {
    case liquidGlass = "liquid-glass"
    case solid

    var id: String { rawValue }
}

enum ChromeSolidColor: String, CaseIterable, Identifiable, Sendable {
    case purple, pink, red, orange, yellow
    case black
    case onyx
    case charcoal
    case midnight
    case graphite
    case slate
    case steel
    case silver
    case fog
    case blue
    case indigo
    case lavender
    case ocean
    case teal
    case mint
    case green
    case sage
    case gold
    case cocoa
    case rose
    case mauve
    case plum
    case violet
    case apricot
    case custom

    // sRGB samples from the supplied System Settings accent-color reference.
    static let settingsPresets: [ChromeSolidColor] = [.custom, .blue, .purple, .pink, .red, .orange, .yellow, .green, .graphite]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .purple: "Purple"
        case .pink: "Pink"
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .black: "Black"
        case .onyx: "Onyx"
        case .charcoal: "Charcoal"
        case .midnight: "Midnight"
        case .graphite: "Graphite"
        case .slate: "Slate"
        case .steel: "Steel"
        case .silver: "Silver"
        case .fog: "Fog"
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .lavender: "Lavender"
        case .ocean: "Ocean"
        case .teal: "Teal"
        case .mint: "Mint"
        case .green: "Green"
        case .sage: "Sage"
        case .gold: "Gold"
        case .cocoa: "Cocoa"
        case .rose: "Rose"
        case .mauve: "Mauve"
        case .plum: "Plum"
        case .violet: "Violet"
        case .apricot: "Apricot"
        case .custom: "Custom"
        }
    }

    var rgb: (red: Double, green: Double, blue: Double) {
        switch self {
        case .purple: (157.0 / 255, 90.0 / 255, 163.0 / 255)
        case .pink: (235.0 / 255, 118.0 / 255, 172.0 / 255)
        case .red: (217.0 / 255, 94.0 / 255, 86.0 / 255)
        case .orange: (238.0 / 255, 154.0 / 255, 74.0 / 255)
        case .yellow: (249.0 / 255, 209.0 / 255, 96.0 / 255)
        case .black: (0.015, 0.016, 0.020)
        case .onyx: (0.045, 0.048, 0.055)
        case .charcoal: (0.10, 0.105, 0.12)
        case .midnight: (0.07, 0.09, 0.15)
        case .graphite: (168.0 / 255, 169.0 / 255, 169.0 / 255)
        case .slate: (0.19, 0.25, 0.33)
        case .steel: (0.32, 0.34, 0.38)
        case .silver: (0.48, 0.50, 0.54)
        case .fog: (0.67, 0.68, 0.71)
        case .blue: (66.0 / 255, 143.0 / 255, 249.0 / 255)
        case .indigo: (0.18, 0.20, 0.46)
        case .lavender: (0.22, 0.17, 0.34)
        case .ocean: (0.07, 0.23, 0.34)
        case .teal: (0.04, 0.34, 0.33)
        case .mint: (0.08, 0.28, 0.23)
        case .green: (137.0 / 255, 194.0 / 255, 105.0 / 255)
        case .sage: (0.26, 0.33, 0.25)
        case .gold: (0.38, 0.31, 0.02)
        case .cocoa: (0.30, 0.21, 0.17)
        case .rose: (0.34, 0.14, 0.24)
        case .mauve: (0.30, 0.20, 0.28)
        case .plum: (0.33, 0.15, 0.35)
        case .violet: (0.25, 0.18, 0.45)
        case .apricot: (0.35, 0.21, 0.11)
        case .custom: (0.10, 0.11, 0.13)
        }
    }
}

struct WindowTabsConfig: ConvenienceCopyable, Equatable, Sendable {
    var enabled: Bool = true
    var height: Int = 30
}

/// What new workspaces start with: a container layout for their tree, or the Scrolling strip.
enum DefaultRootLayoutChoice: Hashable {
    case container(Layout)
    case scrolling

    var rawValue: String {
        switch self {
            case .container(let layout): layout.rawValue
            case .scrolling: "scrolling"
        }
    }
}
