@MainActor
func stickyTargetWindow(for sticky: PendingWindowDragIntent) -> Window? {
    switch sticky.kind {
        case .tabStack(let targetWindowId), .insertTab(let targetWindowId, _), .stackSplit(let targetWindowId, _), .swap(let targetWindowId):
            Window.get(byId: targetWindowId)
        case .reorderTab, .detachTab, .moveToWorkspace, .moveToWorkspaceZone, .unavailable:
            nil
    }
}

@MainActor
func stickyReferenceRect(targetWindow: Window, previewStyle: WindowTabDropPreviewStyle) -> Rect? {
    switch previewStyle {
        case .tabInsert:
            targetWindow.windowDragVisibleRect
        case .stackSplit, .swap:
            targetWindow.moveNode.windowDragVisibleRect
        case .detach, .workspaceMove:
            nil
    }
}

@MainActor
func stickyTargetTrackingRect(targetWindow: Window, previewStyle: WindowTabDropPreviewStyle) -> Rect? {
    guard let base = stickyReferenceRect(targetWindow: targetWindow, previewStyle: previewStyle) else { return nil }
    switch previewStyle {
        case .tabInsert:
            return base.expanded(
                left: windowTabInsertStickyTrackingHorizontalInset,
                right: windowTabInsertStickyTrackingHorizontalInset,
                top: windowTabInsertStickyTrackingTopInset,
                bottom: windowTabInsertStickyTrackingBottomInset
            )
        case .stackSplit, .swap:
            return base.expanded(by: 16)
        case .detach, .workspaceMove:
            return nil
    }
}
