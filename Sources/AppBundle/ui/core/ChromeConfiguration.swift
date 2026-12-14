import AppKit
import SwiftUI

/// Shared chrome theme for every AbacaMux surface (Mapa, tab strips, hover
/// bar, HUDs, drag proxy). The values still parse from the legacy
/// `[workspace-sidebar]` table (`chrome-style`, `solid-chrome-*`,
/// `frosted-tint`) so existing configs keep working byte-for-byte; the
/// sidebar surface itself is retired.
struct ChromeConfiguration: Equatable {
    var theme: AppAppearance = .system
    var appearance: ChromeSurfaceKind = .system
    var frostedTint: ChromeFrostedTint = .automatic
    var chromeStyle: ChromeStyle = .liquidGlass
    var solidChromeColor: ChromeSolidColor = .midnight
    var solidChromeCustomColor: String = "#191B20"
    /// Wallpaper sampling strip for the frosted veil, from the legacy
    /// sidebar width/position keys.
    var wallpaperSampleWidth: CGFloat = 280
    var wallpaperSampleFromLeft = true

    func usesWallpaperContrast(reduceTransparency: Bool) -> Bool {
        appearance == .system && !reduceTransparency && frostedTint == .automatic
    }

    static let empty = ChromeConfiguration()
}

@MainActor
func chromeConfiguration() -> ChromeConfiguration {
    ChromeConfiguration(
        theme: config.appearance,
        appearance: config.legacySidebar.effectiveAppearance,
        frostedTint: config.legacySidebar.frostedTint,
        chromeStyle: config.legacySidebar.chromeStyle,
        solidChromeColor: config.legacySidebar.solidChromeColor,
        solidChromeCustomColor: config.legacySidebar.solidChromeCustomColor,
        wallpaperSampleWidth: CGFloat(config.legacySidebar.width),
        wallpaperSampleFromLeft: config.legacySidebar.position == .left,
    )
}

/// Only deterministic developer previews set these; production uses system preferences.
struct ChromePreviewAccessibility: Sendable {
    var reduceTransparency = false
    var increasedContrast = false
}

extension EnvironmentValues {
    @Entry var chromeWallpaperSample: ChromeWallpaperSample? = nil
    @Entry var chromePreviewAccessibility = ChromePreviewAccessibility()
    @Entry var chromeSurfaceKind: ChromeSurfaceKind = .custom
}

/// Semantic colors shared by overlay and tab chrome descendants.
@propertyWrapper
struct ChromeColors: DynamicProperty {
    @Environment(\.chromeSurfaceKind) var appearance
    @Environment(\.colorSchemeContrast) var contrast
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.chromePreviewAccessibility) var previewAccessibility

    var wrappedValue: ChromePalette {
        // Also redraw AppKit-generated menu swatches when the system theme changes.
        _ = colorScheme
        return ChromePalette(appearance: appearance, increasedContrast: contrast == .increased || previewAccessibility.increasedContrast, colorScheme: colorScheme)
    }
}

struct ChromePalette {
    let appearance: ChromeSurfaceKind
    var increasedContrast = false
    var colorScheme: ColorScheme = .dark

    var foreground: Color {
        appearance == .custom ? (colorScheme == .light ? .black : .white) : Color(nsColor: .labelColor)
    }
    var separator: Color {
        appearance == .system
            ? Color(nsColor: .separatorColor).opacity(increasedContrast ? 1 : 0.7)
            : foreground.opacity(GlassToken.separatorOpacity)
    }

    func text(opacity: Double) -> Color {
        guard opacity > 0 else { return .clear }
        // Contrast floor: small text below ~0.62 foreground opacity
        // falls under WCAG AA on the glass/solid surfaces. Every caller
        // is text or a meaningful glyph, so the floor lives here instead
        // of at each call site.
        return foreground.opacity(increasedContrast ? 1 : max(opacity, 0.62))
    }
}

func chromeOpaqueColor(dark: Bool) -> NSColor {
    let white: CGFloat = dark ? 32.0 / 255 : 218.0 / 255
    return NSColor(srgbRed: white, green: white, blue: white, alpha: 1)
}

/// One translucent backing shared by the Mapa and tab chrome.
struct ChromeGlassSurface: View {
    var body: some View { ChromeNativeGlass() }
}

private struct ChromeNativeGlass: NSViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        configure(view)
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        configure(view)
    }

    private func configure(_ view: NSGlassEffectView) {
        view.style = .regular
        view.cornerRadius = 0
        view.tintColor = nil
        view.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
    }
}

/// A tint only: the panel already owns the single native blur surface.
struct ChromeFrostedVeil: View {
    var tint: ChromeFrostedTint = .automatic
    @Environment(\.chromeWallpaperSample) private var wallpaperSample
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.chromePreviewAccessibility) private var previewAccessibility

    var body: some View {
        if !reduceTransparency && !previewAccessibility.reduceTransparency {
            LinearGradient(colors: tint.colors(colorScheme: colorScheme, wallpaperSample: wallpaperSample),
                startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(chromeFrostedVeilOpacity(tint: tint, hasWallpaperSample: wallpaperSample != nil))
                .allowsHitTesting(false)
        }
    }
}

func chromeFrostedVeilOpacity(tint: ChromeFrostedTint, hasWallpaperSample: Bool) -> Double {
    tint == .automatic && !hasWallpaperSample ? 0.14 : 0.18
}

extension ChromeFrostedTint {
    var preferredColorScheme: ColorScheme? {
        switch self {
            case .automatic: nil
            case .white, .cyan, .pink, .ice: .light
            case .black, .indigo, .purple, .aurora: .dark
        }
    }

    func colors(colorScheme: ColorScheme, wallpaperSample: ChromeWallpaperSample? = nil) -> [Color] {
        if self == .automatic, let wallpaperSample { return [wallpaperSample.color] }
        return switch self {
            case .automatic: [colorScheme == .dark ? .black : .white]
            case .white: [.white]
            case .black: [.black]
            case .cyan: [.cyan]
            case .pink: [.pink]
            case .indigo: [.indigo]
            case .purple: [.purple]
            case .ice: [.white, .cyan, .pink]
            case .aurora: [.black, .indigo, .purple]
        }
    }
}

/// Chooses the higher-contrast foreground for an opaque chrome color.
func chromeSolidColorScheme(_ color: Color) -> ColorScheme {
    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return .dark }
    func linear(_ component: CGFloat) -> Double {
        let value = Double(component)
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    return luminance > 0.179 ? .light : .dark
}

func chromeColor(hex: String) -> Color? {
    guard let nsColor = chromeNSColor(hex: hex) else { return nil }
    return Color(nsColor: nsColor)
}

func chromeNSColor(hex: String) -> NSColor? {
    guard let normalized = normalizedChromeColorHex(hex),
          let rgb = UInt32(String(normalized.dropFirst()), radix: 16)
    else { return nil }
    return NSColor(
        srgbRed: CGFloat((rgb >> 16) & 0xff) / 255,
        green: CGFloat((rgb >> 8) & 0xff) / 255,
        blue: CGFloat(rgb & 0xff) / 255,
        alpha: 1,
    )
}
