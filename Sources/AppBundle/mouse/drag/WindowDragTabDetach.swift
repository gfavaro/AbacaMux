import AppKit
import Common

/// Dragging a tab out of its stack: the detach destination plus the
/// same-group suppression rules shared by tab/swap destinations.
@MainActor
func currentTabDetachDestination(sourceWindow: Window, mouseLocation: CGPoint, origin: TabDetachOrigin) -> WindowDragIntentDestination? {
    guard let parent = sourceWindow.parent as? TilingContainer,
          parent.layout == .tabGroup,
          parent.children.count > 1,
          let keepRect = sourceWindow.tabDetachKeepRect(origin: origin),
          !keepRect.contains(mouseLocation),
          let previewRect = sourceWindow.tabDetachPreviewRect
    else { return nil }

    return WindowDragIntentDestination(
        kind: .detachTab(windowId: sourceWindow.windowId),
        previewRect: previewRect,
        interactionRect: previewRect.expanded(left: 18, right: 18, top: 10, bottom: 18),
        title: "Detach Tab",
        subtitle: "Release to pull this window out of the stack",
        previewStyle: .detach,
        previewGeometry: .rounded,
        isGroup: false,
    )
}

@MainActor
func shouldSuppressSameTabGroupTabDestination(sourceWindow: Window, targetWindow: Window, detachOrigin _: TabDetachOrigin) -> Bool {
    sourceWindow.sharedTabGroup(with: targetWindow) != nil
}

@MainActor
func shouldSuppressSameTabGroupSwapDestination(
    sourceWindow: Window,
    targetWindow: Window,
    subject: WindowDragSubject,
    detachOrigin: TabDetachOrigin,
) -> Bool {
    subject == .window && detachOrigin == .tabStrip && sourceWindow.sharedTabGroup(with: targetWindow) != nil
}
