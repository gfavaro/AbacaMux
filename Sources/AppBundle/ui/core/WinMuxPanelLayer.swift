import AppKit

enum WinMuxPanelLayer: CaseIterable {
    case windowChrome
    /// Small marks drawn over a window's edge, such as a tab group's pills; they must stay
    /// visible when the window comes to the front.
    case windowIndicator
    case windowIntentPreview
    case overlay
    /// The drag cursor proxy chip rides above every other surface,
    /// including the Mapa overlay.
    case dragCursorProxy

    var level: NSWindow.Level {
        switch self {
            case .windowChrome:
                .normal
            case .windowIndicator:
                .floating
            case .windowIntentPreview:
                .statusBar
            case .overlay:
                .statusBar
            case .dragCursorProxy:
                NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)
        }
    }
}

extension NSPanelHud {
    func applyWinMuxLayer(_ layer: WinMuxPanelLayer) {
        level = layer.level
    }
}
