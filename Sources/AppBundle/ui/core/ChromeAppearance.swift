import AppKit
import SwiftUI

struct ChromeAppearanceInputs {
    var theme: AppAppearance = .system
    var appearance: WorkspaceSidebarAppearance = .system
    var solidColor: Color = .black
    var tint: WorkspaceSidebarFrostedTint = .automatic
    var systemScheme: ColorScheme = .light
    var reduceTransparency = false
    var increasedContrast = false
}

struct ResolvedChromeAppearance: Equatable {
    enum Material: Equatable { case glass, opaque, solid }
    let material: Material
    let scheme: ColorScheme
    let fill: Color?
    let veil: WorkspaceSidebarFrostedTint?
    let separatorWidth: CGFloat
}

func resolveChromeAppearance(inputs: ChromeAppearanceInputs) -> ResolvedChromeAppearance {
    let custom = inputs.appearance == .custom
    // Theme is independent of wallpaper and decorative tint. Custom solid colors
    // retain a contrasting foreground even when the selected theme differs.
    let scheme = custom ? workspaceSidebarSolidColorScheme(inputs.solidColor)
        : inputs.theme.colorScheme(system: inputs.systemScheme)
    return ResolvedChromeAppearance(material: custom ? .solid : inputs.reduceTransparency ? .opaque : .glass,
        scheme: scheme,
        fill: custom ? inputs.solidColor : inputs.reduceTransparency
            ? Color(nsColor: workspaceSidebarOpaqueColor(dark: scheme == .dark)) : nil,
        veil: !custom && !inputs.reduceTransparency && inputs.tint != .automatic ? inputs.tint : nil,
        separatorWidth: inputs.increasedContrast ? 2 : 0.5)
}

extension WorkspaceSidebarConfiguration {
    func chromeAppearance(systemScheme: ColorScheme,
                          reduceTransparency: Bool, increasedContrast: Bool = false) -> ResolvedChromeAppearance {
        resolveChromeAppearance(inputs: ChromeAppearanceInputs(theme: theme, appearance: appearance,
            solidColor: resolvedSolidChromeColor, tint: frostedTint, systemScheme: systemScheme,
            reduceTransparency: reduceTransparency, increasedContrast: increasedContrast))
    }
}

extension AppAppearance {
    func colorScheme(system: ColorScheme) -> ColorScheme {
        switch self {
            case .system: system
            case .light: .light
            case .dark: .dark
        }
    }
}

/// AppKit HUD surfaces (Notice, leader ModeHint, minimap, hover bar) resolve
/// through the same chrome appearance as the palette and sidebar: every
/// surface follows the selected theme, custom solid chrome, Reduce
/// Transparency and Increase Contrast. No surface is always dark; the old
/// `.hudWindow` material was, which also left semantic label colors
/// resolving against the wrong appearance in light mode.
struct HudSurfaceStyle: Equatable {
    let scheme: ColorScheme
    let material: NSVisualEffectView.Material
    /// Opaque backing for Reduce Transparency / custom solid chrome;
    /// nil keeps the translucent material alone.
    let opaqueFill: NSColor?
    let borderWidth: CGFloat
    let borderAlpha: Double
    let increasedContrast: Bool
}

func resolveHudSurfaceStyle(inputs: ChromeAppearanceInputs) -> HudSurfaceStyle {
    let resolved = resolveChromeAppearance(inputs: inputs)
    return HudSurfaceStyle(
        scheme: resolved.scheme,
        // `.popover` is the vibrancy material that adapts to the panel's
        // appearance; `.hudWindow` is dark in both. Opaque/solid chrome
        // paints its fill over a window-background material instead.
        material: resolved.material == .glass ? .popover : .windowBackground,
        opaqueFill: resolved.fill.map(NSColor.init),
        borderWidth: inputs.increasedContrast ? StrokeToken.emphasis : StrokeToken.hairline,
        borderAlpha: inputs.increasedContrast ? 0.45 : GlassToken.borderOpacity + 0.02,
        increasedContrast: inputs.increasedContrast,
    )
}

/// Secondary HUD text, promoted to primary under Increase Contrast so small
/// text keeps its contrast floor on the themed material.
func hudSecondaryTextColor(increasedContrast: Bool) -> NSColor {
    increasedContrast ? .labelColor : .secondaryLabelColor
}

@MainActor
@discardableResult
func applyHudChrome(
    to effect: NSVisualEffectView,
    panel: NSWindow? = nil,
    cornerRadius: CGFloat,
    clipsToBounds: Bool = true,
) -> HudSurfaceStyle {
    let systemScheme: ColorScheme =
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
    let configuration = workspaceSidebarConfiguration()
    let style = resolveHudSurfaceStyle(inputs: ChromeAppearanceInputs(
        theme: configuration.theme,
        appearance: configuration.appearance,
        solidColor: configuration.resolvedSolidChromeColor,
        tint: configuration.frostedTint,
        systemScheme: systemScheme,
        reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
        increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
    ))
    let appearance = NSAppearance(named: style.scheme == .dark ? .darkAqua : .aqua)
    panel?.appearance = appearance
    effect.appearance = appearance
    effect.material = style.material
    effect.blendingMode = .behindWindow
    effect.state = .active
    effect.wantsLayer = true
    effect.layer?.cornerRadius = cornerRadius
    effect.layer?.cornerCurve = .continuous
    effect.layer?.masksToBounds = clipsToBounds
    effect.layer?.backgroundColor = style.opaqueFill?.cgColor
    effect.layer?.borderWidth = style.borderWidth
    effect.layer?.borderColor = (style.scheme == .dark ? NSColor.white : NSColor.black)
        .withAlphaComponent(style.borderAlpha).cgColor
    return style
}
