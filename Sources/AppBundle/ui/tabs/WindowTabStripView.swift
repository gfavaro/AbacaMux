/// VoiceOver position for a tab, in tab groups and Tabbed workspaces alike.
func tabAccessibilityValue(index: Int, count: Int, isActive: Bool) -> String {
    "Tab \(index + 1) of \(max(count, 1))" + (isActive ? ", selected" : "")
}

import AppKit
import SwiftUI
import Foundation

struct WindowTabStripView: View {
    let strip: WindowTabStripViewModel

    // Observes only the reentry preview, not the whole TrayMenuModel: the shared model
    // republishes on every refresh session, which would re-render every tab strip.
    var reentryPreviewModel = WindowTabReentryPreviewModel.shared
    @State var draggingTabId: UInt32?
    @State var hoveredTabId: UInt32?
    @State var dragTranslationX: CGFloat = 0
    @State var hasCommittedToDetach = false
    @State var pendingReorderDrop: WindowTabPendingReorderDrop?
    @State var tabScrollContentMinX: CGFloat = 0
    @State var tabScrollContentMaxX: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            tabStripBody(
                stripWidth: max(proxy.size.width, 0),
                stripHeight: max(proxy.size.height, 0),
            )
        }
        .modifier(ChromeResolvedAppearance())
    }
}

/// Dragging a tab group by its strip or its handle moves the whole group.
@MainActor
func windowTabGroupDragGesture(for windowId: UInt32?) -> some Gesture {
    DragGesture(minimumDistance: windowTabStripGroupDragMinimumDistance, coordinateSpace: .global)
        .onChanged { _ in
            noteCurrentMousePointerSample()
            guard let windowId,
                  shouldAllowTabStripChromeGroupDrag(windowId: windowId)
            else { return }
            updateMoveFromTabStrip(windowId)
        }
        .onEnded { _ in
            noteCurrentMousePointerSample()
            guard let windowId,
                  shouldContinueCurrentGroupDrag(windowId: windowId)
            else { return }
            finishMoveFromTabStrip()
        }
}

extension WindowTabStripView {
    func tabScrollBackgroundGroupDragGesture(
        for windowId: UInt32?,
        context: WindowTabStripLayoutContext,
    ) -> some Gesture {
        DragGesture(minimumDistance: windowTabStripGroupDragMinimumDistance, coordinateSpace: .local)
            .onChanged { value in
                guard isWindowTabStripScrollBackgroundDragStart(
                    localX: value.startLocation.x,
                    contentMinX: tabScrollContentMinX,
                    tabsWidth: context.scrollContentWidth - windowTabStripContentHorizontalPadding * 2,
                ) else { return }
                noteCurrentMousePointerSample()
                guard let windowId,
                      shouldAllowTabStripChromeGroupDrag(windowId: windowId)
                else { return }
                updateMoveFromTabStrip(windowId)
            }
            .onEnded { value in
                guard isWindowTabStripScrollBackgroundDragStart(
                    localX: value.startLocation.x,
                    contentMinX: tabScrollContentMinX,
                    tabsWidth: context.scrollContentWidth - windowTabStripContentHorizontalPadding * 2,
                ) else { return }
                noteCurrentMousePointerSample()
                guard let windowId,
                      shouldContinueCurrentGroupDrag(windowId: windowId)
                else { return }
                finishMoveFromTabStrip()
            }
    }

}

/// Horizontal extent of the tabs themselves, excluding padding and trailing chrome.
private func windowTabStripTabsSpan(contentMinX: CGFloat, tabsWidth: CGFloat) -> (start: CGFloat, end: CGFloat) {
    let tabsStart = contentMinX + windowTabStripContentHorizontalPadding
    return (tabsStart, tabsStart + tabsWidth)
}

func isWindowTabStripScrollBackgroundDragStart(
    localX: CGFloat,
    contentMinX: CGFloat,
    tabsWidth: CGFloat,
) -> Bool {
    guard tabsWidth > 0 else { return true }
    let (tabsStart, tabsEnd) = windowTabStripTabsSpan(contentMinX: contentMinX, tabsWidth: tabsWidth)
    return localX < tabsStart || localX > tabsEnd
}

extension WindowTabStripView {
    func tabStripBody(stripWidth: CGFloat, stripHeight: CGFloat) -> some View {
        let context = WindowTabStripLayoutContext(strip: strip, width: stripWidth)
        let itemHeight = windowTabPillHeight(stripHeight: stripHeight)
        let activeWindowId = strip.tabs.first(where: \.isActive)?.windowId
        let groupDragWindowId = activeWindowId ?? strip.tabs.first?.windowId

        return HStack(spacing: SpacingToken.s) {
            tabScrollView(
                context: context,
                itemHeight: itemHeight,
                groupDragWindowId: groupDragWindowId,
            )
                .frame(maxWidth: .infinity)

            if strip.isWorkspaceTabs {
                // The focused Tabbed group's buttons; other groups' bars leave the same room empty.
                WorkspaceTabGroupControlsView(controls: strip.groupControls, windowId: groupDragWindowId, itemHeight: itemHeight)
                    .frame(width: workspaceTabBarControlsWidth)
            } else {
                Color.clear
                    .frame(width: windowTabStripTrailingGroupDragGutterWidth)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard let groupDragWindowId, !isWindowTabStripDragInProgress() else { return }
                        focusWindowFromTabStripClick(groupDragWindowId, fallbackWorkspace: strip.workspaceName)
                    }
                    .gesture(windowTabGroupDragGesture(for: groupDragWindowId))
            }

            WindowTabGroupHandleView(
                windowId: groupDragWindowId,
                workspaceName: strip.workspaceName,
                itemHeight: itemHeight
            )
        }
        .padding(.leading, windowTabStripLeadingInset)
        .padding(.trailing, SpacingToken.s)
        .padding(.vertical, SpacingToken.xxs)
        .frame(width: stripWidth, height: stripHeight)
        // No background rectangle and no corner radius of its own: the bar is
        // transparent, the pills float in the reserved header, and the accent
        // border is the group's single outline, its top corners following the
        // system window radius. Nothing here can mismatch the window chrome.
        .animation(reduceMotion ? nil : windowTabPillAnimation, value: hoveredTabId)
        .animation(reduceMotion ? nil : windowTabPillAnimation, value: activeWindowId)
        .onChange(of: context.tabOrder) { _, newOrder in
            clearPendingReorderDropIfModelApplied(currentOrder: newOrder)
        }
    }

    func tabScrollView(
        context: WindowTabStripLayoutContext,
        itemHeight: CGFloat,
        groupDragWindowId: UInt32?,
    ) -> some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: windowTabStripTabSpacing) {
                    ForEach(strip.tabs) { tab in
                        tabItem(tab, context: context, itemHeight: itemHeight)
                            .id(tab.windowId)
                    }
                }
                .padding(.horizontal, windowTabStripContentHorizontalPadding)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(context.scrollCoordinateSpaceName)) } action: { nextFrame in
                    if abs(tabScrollContentMinX - nextFrame.minX) > 0.5 {
                        tabScrollContentMinX = nextFrame.minX
                    }
                    // Drops onto a Tabbed workspace's bar land by where its tabs are now.
                    if strip.isWorkspaceTabs { recordWorkspaceTabBarScroll(strip.id, contentMinX: nextFrame.minX) }
                    if abs(tabScrollContentMaxX - nextFrame.maxX) > 0.5 {
                        tabScrollContentMaxX = nextFrame.maxX
                    }
                }
            }
            // A tab chosen from the keyboard while scrolled out of view comes into view.
            .onAppear { scrollToActiveTab(scroller) }
            .onChange(of: strip.activeWindowId) { scrollToActiveTab(scroller) }
        }
        .coordinateSpace(name: context.scrollCoordinateSpaceName)
        .mask {
            WindowTabStripScrollFadeMask(
                leadingFadeWidth: context.leadingFadeWidth(contentMinX: tabScrollContentMinX),
                trailingFadeWidth: context.trailingFadeWidth(contentMinX: tabScrollContentMinX),
            )
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard let groupDragWindowId, !isWindowTabStripDragInProgress() else { return }
            focusWindowFromTabStripClick(groupDragWindowId, fallbackWorkspace: strip.workspaceName)
        }
        .simultaneousGesture(tabScrollBackgroundGroupDragGesture(
            for: groupDragWindowId,
            context: context,
        ))
    }

}

extension WindowTabStripView {
    func tabDragGesture(
        for tab: WindowTabItemViewModel,
        context: WindowTabStripLayoutContext,
    ) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                noteCurrentMousePointerSample()
                handleTabDragChanged(tab: tab, translation: value.translation)
            }
            .onEnded { _ in
                noteCurrentMousePointerSample()
                handleTabDragEnded(tab: tab, context: context)
            }
    }

    func handleTabDragChanged(tab: WindowTabItemViewModel, translation: CGSize) {
        if shouldPromoteTabStripDragToGroup(windowId: tab.windowId) {
            clearTabDragState()
            updateMoveFromTabStrip(tab.windowId)
            return
        }
        if hasCommittedToDetach {
            updateDetachedTabFromTabStrip(tab.windowId)
            return
        }
        // A Tabbed workspace's tab also comes loose once the pointer leaves its bar sideways, so it
        // can be carried straight into the next group's bar; even a group's only tab can go.
        let leftWorkspaceBar = strip.isWorkspaceTabs
            && !strip.frame.insetBy(dx: -tabReorderVerticalEscapeThreshold / 2, dy: -tabReorderVerticalEscapeThreshold)
                .contains(NSEvent.mouseLocation)
        if leftWorkspaceBar || abs(translation.height) > tabReorderVerticalEscapeThreshold
            && (strip.tabs.count > 1 || strip.isWorkspaceTabs) {
            hasCommittedToDetach = true
            draggingTabId = nil
            hoveredTabId = nil
            dragTranslationX = 0
            updateDetachedTabFromTabStrip(tab.windowId)
            return
        }
        draggingTabId = tab.windowId
        hoveredTabId = nil
        dragTranslationX = translation.width
    }

    func handleTabDragEnded(tab: WindowTabItemViewModel, context: WindowTabStripLayoutContext) {
        if shouldContinueCurrentGroupDrag(windowId: tab.windowId) {
            finishMoveFromTabStrip()
        } else if hasCommittedToDetach {
            hasCommittedToDetach = false
            Task { @MainActor in
                await resetManipulatedWithMouseIfPossible()
            }
        } else if let srcIdx = draggingIndex(context: context),
                  let tgtIdx = reorderTargetIndex(context: context),
                  srcIdx != tgtIdx {
            settleReorderedTab(
                windowId: tab.windowId,
                sourceIndex: srcIdx,
                targetIndex: tgtIdx,
                orderBeforeDrop: context.tabOrder,
            )
            reorderTabInStrip(tab.windowId, stripId: strip.id, toIndex: tgtIdx)
            return
        }
        clearTabDragState()
    }

    func clearTabDragState() {
        draggingTabId = nil
        hoveredTabId = nil
        dragTranslationX = 0
        hasCommittedToDetach = false
    }
}

extension WindowTabStripView {
    func tabVisualOffset(
        for tab: WindowTabItemViewModel,
        context: WindowTabStripLayoutContext,
    ) -> CGFloat {
        // A tab from elsewhere over this bar: the tabs from where it would land move aside for it.
        if let incoming = reentryPreviewModel.incoming, incoming.stripId == strip.id, incoming.orderBeforeDrop == context.tabOrder {
            return (context.tabIndicesById[tab.windowId] ?? 0) >= incoming.targetIndex ? context.incomingTabWidth + windowTabStripTabSpacing : 0
        }
        if let reentryPreview = reentryPreviewModel.value,
           reentryPreview.stripId == strip.id,
           reentryPreview.orderBeforeDrop == context.tabOrder {
            return tabReentryVisualOffset(for: tab, context: context, drop: reentryPreview)
        }
        if let pendingReorderDrop, pendingReorderDrop.orderBeforeDrop == context.tabOrder {
            return pendingReorderOffset(for: tab, context: context, drop: pendingReorderDrop)
        }
        guard let draggingIndex = draggingIndex(context: context),
              let targetIndex = reorderTargetIndex(context: context)
        else {
            return tab.windowId == draggingTabId ? dragTranslationX : 0
        }
        if tab.windowId == draggingTabId {
            return dragTranslationX
        }
        return tabShiftOffset(
            for: tab,
            context: context,
            sourceIndex: draggingIndex,
            targetIndex: targetIndex,
        )
    }

    func draggingIndex(context: WindowTabStripLayoutContext) -> Int? {
        draggingTabId.flatMap { context.tabIndicesById[$0] }
    }

    func reorderTargetIndex(context: WindowTabStripLayoutContext) -> Int? {
        draggingIndex(context: context).map { sourceIndex in
            windowTabReorderTargetIndex(
                widths: context.tabWidths,
                sourceIndex: sourceIndex,
                translationX: dragTranslationX)
        }
    }

    func pendingReorderOffset(
        for tab: WindowTabItemViewModel,
        context: WindowTabStripLayoutContext,
        drop: WindowTabPendingReorderDrop,
    ) -> CGFloat {
        if tab.windowId == drop.windowId {
            if let sourceVisualOffset = drop.sourceVisualOffset {
                return sourceVisualOffset
            }
            return windowTabSlotOffset(widths: context.tabWidths,
                                       sourceIndex: drop.sourceIndex, targetIndex: drop.targetIndex)
        }
        return tabShiftOffset(
            for: tab,
            context: context,
            sourceIndex: drop.sourceIndex,
            targetIndex: drop.targetIndex,
        )
    }

    func tabReentryVisualOffset(
        for tab: WindowTabItemViewModel,
        context: WindowTabStripLayoutContext,
        drop: WindowTabPendingReorderDrop,
    ) -> CGFloat {
        if tab.windowId == drop.windowId {
            return drop.sourceVisualOffset ?? windowTabSlotOffset(widths: context.tabWidths,
                                       sourceIndex: drop.sourceIndex, targetIndex: drop.targetIndex)
        }
        return tabShiftOffset(
            for: tab,
            context: context,
            sourceIndex: drop.sourceIndex,
            targetIndex: drop.targetIndex,
        )
    }

    func tabShiftOffset(
        for tab: WindowTabItemViewModel,
        context: WindowTabStripLayoutContext,
        sourceIndex: Int,
        targetIndex: Int,
    ) -> CGFloat {
        guard let tabIndex = context.tabIndicesById[tab.windowId] else { return 0 }
        let draggedSlot = context.tabWidth(at: sourceIndex) + windowTabStripTabSpacing
        if sourceIndex < targetIndex, tabIndex > sourceIndex, tabIndex <= targetIndex {
            return -draggedSlot
        }
        if sourceIndex > targetIndex, tabIndex >= targetIndex, tabIndex < sourceIndex {
            return draggedSlot
        }
        return 0
    }

}

extension WindowTabStripView {
    func settleReorderedTab(
        windowId: UInt32,
        sourceIndex: Int,
        targetIndex: Int,
        orderBeforeDrop: [UInt32],
    ) {
        pendingReorderDrop = WindowTabPendingReorderDrop(
            stripId: strip.id,
            windowId: windowId,
            sourceIndex: sourceIndex,
            targetIndex: targetIndex,
            orderBeforeDrop: orderBeforeDrop,
            sourceVisualOffset: nil,
        )
        draggingTabId = nil
        hoveredTabId = nil
        dragTranslationX = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + windowTabReorderDropClearDelay) {
            guard pendingReorderDrop?.windowId == windowId else { return }
            pendingReorderDrop = nil
        }
    }

    func clearPendingReorderDropIfModelApplied(currentOrder: [UInt32]) {
        guard let pendingReorderDrop else { return }
        guard pendingReorderDrop.orderBeforeDrop != currentOrder else { return }
        self.pendingReorderDrop = nil
    }

    func updateHoveredTab(_ windowId: UInt32, hovering: Bool) {
        guard draggingTabId == nil, !hasCommittedToDetach else {
            hoveredTabId = nil
            return
        }
        if hovering {
            hoveredTabId = windowId
        } else if hoveredTabId == windowId {
            hoveredTabId = nil
        }
    }
}

extension WindowTabStripView {
    func tabItem(
        _ tab: WindowTabItemViewModel,
        context: WindowTabStripLayoutContext,
        itemHeight: CGFloat,
    ) -> some View {
        let index = strip.tabs.firstIndex { $0.windowId == tab.windowId } ?? 0
        let isHovered = hoveredTabId == tab.windowId
        return Button {
            guard !isWindowTabStripDragInProgress() else { return }
            focusWindowFromTabStripClick(tab.windowId, fallbackWorkspace: tab.workspaceName)
        } label: {
            WindowTabItemView(
                tab: tab,
                width: context.tabWidth(at: index),
                height: itemHeight,
                isDragSource: draggingTabId == tab.windowId,
                isHovered: isHovered,
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title.isEmpty ? tab.appName : tab.title)
        .accessibilityValue(tabAccessibilityValue(
            index: index,
            count: strip.tabs.count, isActive: tab.isActive))
        .accessibilityHint("Activate to show this window. Move Tab Left and Right reorder it; Close Window closes it.")
        .accessibilityAddTraits(tab.isActive ? .isSelected : [])
        .accessibilityAction(named: "Move Tab Left") { moveTab(tab, by: -1) }
        .accessibilityAction(named: "Move Tab Right") { moveTab(tab, by: 1) }
        .accessibilityAction(named: "Close Window") { closeWindowFromTabStrip(tab.windowId) }
        .offset(x: tabVisualOffset(for: tab, context: context))
        .zIndex(draggingTabId == tab.windowId ? 1 : 0)
        .shadow(
            color: draggingTabId == tab.windowId ? Color.black.opacity(0.18) : Color.clear,
            radius: draggingTabId == tab.windowId ? 7 : 0,
            y: draggingTabId == tab.windowId ? 2 : 0,
        )
        .animation(reduceMotion ? nil : MotionToken.reorder, value: reorderTargetIndex(context: context))
        .animation(reduceMotion ? nil : MotionToken.reorder, value: reentryPreviewModel.value?.targetIndex)
        .animation(reduceMotion ? nil : MotionToken.reorder, value: reentryPreviewModel.incoming?.targetIndex)
        .animation(nil, value: reentryPreviewModel.value?.sourceVisualOffset)
        .highPriorityGesture(tabDragGesture(for: tab, context: context))
        .onHover { hovering in
            updateHoveredTab(tab.windowId, hovering: hovering)
        }
        // In a bar showing folded groups, a thin line marks where each group's tabs begin.
        .overlay(alignment: .leading) {
            if strip.groupStartWindowIds.contains(tab.windowId) {
                Capsule()
                    .fill(Color.primary.opacity(0.25))
                    .frame(width: 1, height: itemHeight * 0.6)
                    .offset(x: -(windowTabStripTabSpacing / 2) - 0.5)
                    .allowsHitTesting(false)
            }
        }
        .contextMenu {
            Button("Close Window") { closeWindowFromTabStrip(tab.windowId) }
            Divider()
            Button("Move Tab Left") { moveTab(tab, by: -1) }
                .disabled(windowTabStripMoveTargetIndex(tab.windowId, by: -1, in: strip.tabs) == nil)
            Button("Move Tab Right") { moveTab(tab, by: 1) }
                .disabled(windowTabStripMoveTargetIndex(tab.windowId, by: 1, in: strip.tabs) == nil)
            Divider()
            if !strip.isWorkspaceTabs {
                Button("Remove Tab From Stack") {
                    removeWindowFromTabStrip(tab.windowId, fallbackWorkspace: tab.workspaceName)
                }
            } else {
                // A tab group of a Tabbed workspace: open the tab in a new group beside this one, or
                // gather every group back into one. Dragging a tab or a group's handle does the rest.
                Button("Move to New Column") { moveTabToNewGroupFromTabStrip(tab.windowId, side: .right) }
                    .disabled(strip.tabs.count < 2)
                Button("Move to New Row") { moveTabToNewGroupFromTabStrip(tab.windowId, side: .down) }
                    .disabled(strip.tabs.count < 2)
                Divider()
                Button("Merge All Groups") { mergeAllTabGroupsFromTabStrip(tab.windowId) }
                    .disabled(!strip.hasOtherTabGroups)
            }
        }
    }
}

extension WindowTabStripView {
    func scrollToActiveTab(_ scroller: ScrollViewProxy) {
        guard draggingTabId == nil, let active = strip.activeWindowId, strip.tabs.contains(where: { $0.windowId == active }) else { return }
        scroller.scrollTo(active)
    }

    /// Keyboard and VoiceOver alternative to drag reordering.
    func moveTab(_ tab: WindowTabItemViewModel, by offset: Int) {
        guard let target = windowTabStripMoveTargetIndex(tab.windowId, by: offset, in: strip.tabs) else { return }
        reorderTabInStrip(tab.windowId, stripId: strip.id, toIndex: target)
    }
}

/// The buttons at the end of the focused Tabbed group's bar, each with its title and keys as its
/// tooltip, as the hover bar shows them.
struct WorkspaceTabGroupControlsView: View {
    let controls: [WorkspaceTabGroupControl]
    let windowId: UInt32?
    let itemHeight: CGFloat

    var body: some View {
        HStack(spacing: SpacingToken.xxs) {
            ForEach(controls) { control in
                WorkspaceTabGroupControlButton(control: control, windowId: windowId, itemHeight: itemHeight)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }
}

/// One of those buttons, lit on hover as a resting tab is.
private struct WorkspaceTabGroupControlButton: View {
    @ChromeColors var colors
    let control: WorkspaceTabGroupControl
    let windowId: UInt32?
    let itemHeight: CGFloat
    @State private var isHovered = false

    var body: some View {
        Button {
            guard let windowId else { return }
            runWorkspaceTabGroupControl(control, windowId: windowId)
        } label: {
            Image(systemName: control.symbol)
                .font(.system(size: TypographyToken.body, weight: .medium))
                .foregroundStyle(colors.text(opacity: !control.isEnabled ? GlassToken.textTertiary
                    : isHovered ? GlassToken.textPrimary : GlassToken.textSecondary))
                .frame(width: workspaceTabBarControlWidth - 2, height: itemHeight)
                .background {
                    // A floating capsule like the tabs, since the bar behind
                    // it is transparent.
                    ZStack {
                        OverlaySurface(cornerRadius: itemHeight / 2)
                        Capsule(style: .continuous)
                            .fill(isHovered && control.isEnabled ? colors.foreground.opacity(GlassToken.fillHover) : .clear)
                    }
                }
                .overlay {
                    Capsule(style: .continuous)
                        .stroke(colors.foreground.opacity(GlassToken.borderOpacity), lineWidth: StrokeToken.hairline)
                }
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!control.isEnabled)
        .onHover { isHovered = $0 }
        .help(control.unavailableReason.map { "\(control.title): \($0)" }
            ?? control.shortcutHint.map { "\(control.title)  \($0)" } ?? control.title)
        .accessibilityLabel(control.title)
        .accessibilityHint(control.unavailableReason
            ?? control.shortcutHint.map { "Shortcut \($0)" } ?? "")
    }
}
