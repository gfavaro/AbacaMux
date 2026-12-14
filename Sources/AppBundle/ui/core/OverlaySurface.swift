import AppKit
import SwiftUI

/// Shared chrome surface for the Mapa, tab strips and overlays.
struct OverlaySurface: View {
    var cornerRadius: CGFloat = 0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.chromePreviewAccessibility) private var previewAccessibility
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let appearance = chromeConfiguration().chromeAppearance(systemScheme: colorScheme,
            reduceTransparency: reduceTransparency || previewAccessibility.reduceTransparency,
            increasedContrast: contrast == .increased || previewAccessibility.increasedContrast)
        Group {
            if let fill = appearance.fill { shape.fill(fill) }
            else {
                ZStack {
                    ChromeGlassSurface()
                    if let tint = appearance.veil { ChromeFrostedVeil(tint: tint) }
                }
            }
        }
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}

struct OverlayAppearance: ViewModifier {
    var monitor: MonitorViewportId? = nil
    private var tray = TrayMenuModel.shared

    func body(content: Content) -> some View {
        let configuration = chromeConfiguration()
        let targetMonitor = monitor.flatMap { id in
            sortedMonitors.first { MonitorViewportId($0) == id }
        } ?? focus.workspace.workspaceMonitor
        content.modifier(ChromeResolvedAppearance())
            .modifier(ChromeWallpaperContrast(configuration: configuration, monitor: targetMonitor,
                refreshGeneration: tray.wallpaperRefreshGeneration))
    }
}

struct ChromeResolvedAppearance: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.chromePreviewAccessibility) private var previewAccessibility
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let configuration = chromeConfiguration()
        let resolved = configuration.chromeAppearance(systemScheme: colorScheme,
            reduceTransparency: reduceTransparency || previewAccessibility.reduceTransparency,
            increasedContrast: contrast == .increased || previewAccessibility.increasedContrast)
        content.environment(\.colorScheme, resolved.scheme)
            .environment(\.chromeSurfaceKind, configuration.appearance)
    }
}

@MainActor
func overlayHasMarkedText(_ responder: NSResponder?) -> Bool {
    (responder as? any NSTextInputClient)?.hasMarkedText() ?? false
}
