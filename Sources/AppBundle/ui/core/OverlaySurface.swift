import AppKit
import SwiftUI

/// The palette uses the expanded sidebar's chrome and accessibility colors.
struct OverlaySurface: View {
    var cornerRadius: CGFloat = 0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.workspaceSidebarPreviewAccessibility) private var previewAccessibility
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let appearance = workspaceSidebarConfiguration().chromeAppearance(systemScheme: colorScheme,
            reduceTransparency: reduceTransparency || previewAccessibility.reduceTransparency,
            increasedContrast: contrast == .increased || previewAccessibility.increasedContrast)
        Group {
            if let fill = appearance.fill { shape.fill(fill) }
            else {
                ZStack {
                    WorkspaceSidebarGlassSurface()
                    if let tint = appearance.veil { WorkspaceSidebarFrostedVeil(tint: tint) }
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
        let configuration = workspaceSidebarConfiguration()
        let scope = monitor.flatMap { id in
            sortedMonitors.first { MonitorViewportId($0) == id }.map(workspaceSidebarMonitorScopeId)
        } ?? tray.workspaceSidebarFocusedMonitorScopeId
        content.modifier(ChromeResolvedAppearance())
            .modifier(WorkspaceSidebarWallpaperContrast(configuration: configuration, visibleWidth: configuration.expandedWidth, targetMonitorScopeId: scope,
                refreshGeneration: tray.wallpaperRefreshGeneration))
    }
}

struct ChromeResolvedAppearance: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.workspaceSidebarPreviewAccessibility) private var previewAccessibility
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let configuration = workspaceSidebarConfiguration()
        let resolved = configuration.chromeAppearance(systemScheme: colorScheme,
            reduceTransparency: reduceTransparency || previewAccessibility.reduceTransparency,
            increasedContrast: contrast == .increased || previewAccessibility.increasedContrast)
        content.environment(\.colorScheme, resolved.scheme)
            .environment(\.workspaceSidebarAppearance, configuration.appearance)
    }
}

@MainActor
func overlayHasMarkedText(_ responder: NSResponder?) -> Bool {
    (responder as? any NSTextInputClient)?.hasMarkedText() ?? false
}
