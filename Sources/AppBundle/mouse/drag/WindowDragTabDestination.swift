import AppKit

@MainActor
func tabStackDestination(targetWindow: Window, mouseLocation: CGPoint? = nil) -> WindowDragIntentDestination? {
    guard isWindowDragIntentKindEnabled(.tabStack(targetWindowId: targetWindow.windowId)),
          let rects = targetWindow.tabStackTargetRects,
          mouseLocation.map(rects.interactionRect.contains) ?? true
    else { return nil }
    return WindowDragIntentDestination(
        kind: .tabStack(targetWindowId: targetWindow.windowId),
        previewRect: rects.previewRect,
        interactionRect: rects.interactionRect,
        title: "Insert Into Tabs",
        subtitle: "Drop near the top edge to add this window",
        previewStyle: .tabInsert,
        previewGeometry: .tabStrip,
        isGroup: false,
    )
}

/// A tab dragged out of its own tab group and dropped back on that group. Over the group's tab
/// strip it goes where the pointer is among the tabs; anywhere else on the group (`resolution`, a
/// drop zone of its window) it goes back where it was. One rule for both, so the hint and the
/// result always agree.
@MainActor
func ownTabGroupReturnDestination(
    sourceWindow: Window,
    targetWindow: Window,
    mouseLocation: CGPoint,
    subject: WindowDragSubject,
    detachOrigin: TabDetachOrigin,
    resolution: WindowDropIntentResolution? = nil,
) -> WindowDragIntentDestination? {
    guard subject == .window,
          detachOrigin == .tabStrip,
          config.windowTabs.enabled,
          let sourceParent = sourceWindow.sharedTabGroup(with: targetWindow)
    else { return nil }
    let sourceIndex = sourceWindow.ownIndex ?? 0
    if let targetFrame = sourceParent.windowDragVisibleRect,
       let stripRect = sourceParent.windowTabDropZoneRect,
       let stripInteraction = sourceParent.windowTabDropInteractionRect,
       stripInteraction.contains(mouseLocation) {
        let activeIndex = sourceParent.children.compactMap(\.tabRepresentativeWindow)
            .firstIndex { $0.windowId == sourceParent.tabActiveWindow?.windowId }
        let targetIndex = tabReentryTargetIndex(mouseLocation: mouseLocation, tabStripRect: stripRect,
                                                tabCount: sourceParent.children.count, sourceIndex: sourceIndex,
                                                activeIndex: activeIndex)
        return ownTabGroupReturn(sourceWindow, targetIndex: targetIndex, previewRect: stripRect,
            interactionRect: stripInteraction,
            overlay: WindowDropIntentOverlayModel(targetFrame: targetFrame, activeZone: .tab, cornerRadius: nil, landingFrame: targetFrame))
    }
    guard let resolution else { return nil }
    return ownTabGroupReturn(sourceWindow, targetIndex: sourceIndex,
        previewRect: windowDropIntentActivePreviewRect(for: resolution), interactionRect: resolution.targetFrame, overlay: nil)
}

private func ownTabGroupReturn(_ sourceWindow: Window, targetIndex: Int, previewRect: Rect, interactionRect: Rect,
                               overlay: WindowDropIntentOverlayModel?) -> WindowDragIntentDestination {
    WindowDragIntentDestination(
        kind: .reorderTab(windowId: sourceWindow.windowId, targetIndex: targetIndex),
        previewRect: previewRect,
        interactionRect: interactionRect,
        title: "Return To Tabs",
        subtitle: "Drop to put this tab back in its group",
        previewStyle: .tabInsert,
        previewGeometry: .tabStrip,
        isGroup: false,
        dropIntentOverlay: overlay,
    )
}

func tabReentryTargetIndex(
    mouseLocation: CGPoint,
    tabStripRect: Rect,
    tabCount: Int,
    sourceIndex: Int? = nil,
    minimumTabWidth: CGFloat = windowTabStripMinimumTabWidth,
    activeIndex: Int? = nil,
) -> Int {
    guard tabCount > 1, tabStripRect.width > 0 else { return 0 }
    let insertionSlot = tabInsertionSlot(mouseLocation: mouseLocation, tabStripRect: tabStripRect, tabCount: tabCount,
                                         minimumTabWidth: minimumTabWidth, activeIndex: activeIndex)
    guard let sourceIndex else {
        return max(0, min(insertionSlot, tabCount - 1))
    }
    let adjustedTarget = insertionSlot > sourceIndex ? insertionSlot - 1 : insertionSlot
    return max(0, min(adjustedTarget, tabCount - 1))
}

/// The gap between tabs, from 0 before the first to `tabCount` after the last, nearest the pointer.
/// Tab widths as the strip lays them out, the active tab roomier than the
/// resting ones, for drop geometry that must land where the pills are.
func tabStripWidths(tabStripRect: Rect, tabCount: Int, minimumTabWidth: CGFloat, activeIndex: Int?) -> [CGFloat] {
    windowTabStripTabWidths(
        stripWidth: tabStripRect.width,
        isActive: (0 ..< tabCount).map { $0 == activeIndex },
        minimum: minimumTabWidth)
}

func tabInsertionSlot(
    mouseLocation: CGPoint,
    tabStripRect: Rect,
    tabCount: Int,
    minimumTabWidth: CGFloat = windowTabStripMinimumTabWidth,
    activeIndex: Int? = nil,
) -> Int {
    guard tabCount > 0, tabStripRect.width > 0 else { return 0 }
    let widths = tabStripWidths(tabStripRect: tabStripRect, tabCount: tabCount,
                                minimumTabWidth: minimumTabWidth, activeIndex: activeIndex)
    var centreX = tabStripRect.minX + windowTabStripContentHorizontalPadding
    var slot = 0
    for width in widths {
        if mouseLocation.x >= centreX + width / 2 { slot += 1 }
        centreX += width + windowTabStripTabSpacing
    }
    return slot
}

func tabReentrySourceVisualOffset(
    mouseLocation: CGPoint,
    tabStripRect: Rect,
    tabCount: Int,
    sourceIndex: Int,
    minimumTabWidth: CGFloat = windowTabStripMinimumTabWidth,
    activeIndex: Int? = nil,
) -> CGFloat {
    guard tabCount > 1, tabStripRect.width > 0, (0 ..< tabCount).contains(sourceIndex) else { return 0 }
    let widths = tabStripWidths(tabStripRect: tabStripRect, tabCount: tabCount,
                                minimumTabWidth: minimumTabWidth, activeIndex: activeIndex)
    let sourceStartX = tabStripRect.minX + windowTabStripContentHorizontalPadding
        + widths[..<sourceIndex].reduce(0) { $0 + $1 + windowTabStripTabSpacing }
    let sourceCenterX = sourceStartX + widths[sourceIndex] / 2
    let minOffset = windowTabSlotOffset(widths: widths, sourceIndex: sourceIndex, targetIndex: 0)
    let maxOffset = windowTabSlotOffset(widths: widths, sourceIndex: sourceIndex, targetIndex: tabCount - 1)
    return max(min(mouseLocation.x - sourceCenterX, maxOffset), minOffset)
}
