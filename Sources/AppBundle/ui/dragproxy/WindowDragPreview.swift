import AppKit

/// What the drag cursor proxy chip shows while a window or tab group is
/// carried: source label, app identity and tab stack. Formerly the sidebar
/// drop preview model; the chip is its remaining consumer.
struct WindowDragDropPreviewTabItem: Hashable {
    let title: String
    let appName: String
    let appBundleIdentifier: String?
    let appBundlePath: String?
}

struct WindowDragDropPreview: Hashable {
    let sourceWindowId: UInt32
    let label: String
    let appName: String
    let appBundleIdentifier: String?
    let appBundlePath: String?
    let isTabGroup: Bool
    let windowCount: Int
    let tabItems: [WindowDragDropPreviewTabItem]
}

@MainActor
func windowDisplayLabel(for window: Window) -> String {
    let appName = window.app.name ?? window.app.rawAppBundleId ?? "Unknown App"
    return cachedWindowTitle(for: window)?.takeIf { $0 != appName } ?? appName
}

@MainActor
func windowDragDropPreview(sourceWindow: Window, subject: WindowDragSubject) -> WindowDragDropPreview {
    let moveNode = dragSubjectNode(for: sourceWindow, subject: subject)
    let isTabGroup = moveNode is TilingContainer
    let appName = sourceWindow.app.name ?? sourceWindow.app.rawAppBundleId ?? "Window"
    return WindowDragDropPreview(
        sourceWindowId: sourceWindow.windowId,
        label: dragSourceTitle(for: sourceWindow, subject: subject),
        appName: appName,
        appBundleIdentifier: sourceWindow.app.rawAppBundleId,
        appBundlePath: sourceWindow.app.bundlePath,
        isTabGroup: isTabGroup,
        windowCount: max(moveNode.allLeafWindowsRecursive.count, 1),
        tabItems: isTabGroup ? moveNode.allLeafWindowsRecursive.map { window in
            let tabAppName = window.app.name ?? window.app.rawAppBundleId ?? "Window"
            return WindowDragDropPreviewTabItem(
                title: cachedWindowTitle(for: window)?.takeIf { $0 != tabAppName } ?? tabAppName,
                appName: tabAppName,
                appBundleIdentifier: window.app.rawAppBundleId,
                appBundlePath: window.app.bundlePath,
            )
        } : [],
    )
}

@MainActor
func showWindowDragCursorPreview(sourceWindow: Window, subject: WindowDragSubject, point: CGPoint) {
    WindowDragCursorProxyPanel.shared.show(
        preview: windowDragDropPreview(sourceWindow: sourceWindow, subject: subject),
        mouseScreenPoint: normalizeAppKitScreenPoint(point),
    )
}
