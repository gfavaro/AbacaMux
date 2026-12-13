import AppKit
import Common
import SwiftUI

struct WorkspaceSidebarView: View {
    @Environment(\.colorSchemeContrast) var sidebarContrast
    @Environment(\.workspaceSidebarWallpaperSample) private var wallpaperSample
    @Environment(\.workspaceSidebarPreviewAccessibility) var previewAccessibility
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.colorScheme) var colorScheme
    var solidColorScheme: ColorScheme {
        workspaceSidebarSolidColorScheme(snapshot.configuration.resolvedSolidChromeColor)
    }
    var sidebarColors: WorkspaceSidebarPalette {
        WorkspaceSidebarPalette(appearance: snapshot.configuration.appearance, increasedContrast: sidebarContrast == .increased || previewAccessibility.increasedContrast, colorScheme: snapshot.configuration.appearance == .custom ? solidColorScheme : snapshot.configuration.theme.colorScheme(system: colorScheme))
    }
    let snapshot: WorkspaceSidebarSnapshot
    let actions: WorkspaceSidebarActions
    @State var isSidebarCollapsing = false
    @State var isSidebarExpanding = false
    @State var renamingWorkspaceName: String? = nil
    @State var renamingWorkspaceText = ""
    @State var searchText = ""
    @State var isSearchEditing = false
    @State var searchUsesNativeEditor = false
    @State var searchEditingPanel: WorkspaceSidebarPanel? = nil
    @State var selectedSearchTarget: WorkspaceSidebarSearchSelection? = nil

    func resetTransientSidebarState() {
        isSidebarCollapsing = false
        isSidebarExpanding = false
        finishWorkspaceRename(cancelled: true)
    }

    init(snapshot: WorkspaceSidebarSnapshot, actions: WorkspaceSidebarActions = WorkspaceSidebarActions()) {
        self.snapshot = snapshot
        self.actions = actions
    }

    var sidebarAlignment: Alignment { snapshot.configuration.position == .left ? .leading : .trailing }

    var body: some View {
        let collapsedWidth = snapshot.configuration.collapsedWidth
        let expandedWidth = snapshot.configuration.expandedWidth
        let expansionProgress = max(
            0,
            min(1, (snapshot.visibleWidth - collapsedWidth) / max(expandedWidth - collapsedWidth, 1)),
        )
        
        ZStack(alignment: sidebarAlignment) {
            sidebarContent(expansionProgress: expansionProgress)
                .frame(width: max(snapshot.visibleWidth, 0), alignment: .leading)
                .mask(alignment: sidebarAlignment) {
                    Rectangle()
                        .frame(width: max(snapshot.visibleWidth, 0))
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: sidebarAlignment)
        .background(Color.clear)
        .background(WorkspaceSidebarMaterialGeometry(configuration: snapshot.configuration, wallpaperTone: wallpaperSample?.tone, contentColorScheme: colorScheme, visibleWidth: snapshot.visibleWidth)
            .allowsHitTesting(false))
        .overlay {
            if snapshot.configuration.heightMode == .centered {
                centeredContentMeasurement
            }
        }
        .transaction { transaction in
            if reduceMotion { transaction.animation = nil }
        }
        .environment(\.workspaceSidebarAppearance, snapshot.configuration.appearance)
        .modifier(WorkspaceSidebarColorScheme(appearance: snapshot.configuration.appearance, solidColorScheme: solidColorScheme, theme: snapshot.configuration.theme))
        .onChange(of: snapshot.visibleWidth) { _, visibleWidth in
            if visibleWidth <= collapsedWidth + 0.5 {
                resetTransientSidebarState()
                finishSidebarSearch(clearText: true)
            } else if visibleWidth >= collapsedWidth + 8 {
                isSidebarCollapsing = false
            }
            if visibleWidth >= expandedWidth - 0.5 {
                isSidebarExpanding = false
                beginSidebarSearchIfNeeded()
            }
        }
        .onChange(of: searchText) {
            selectFirstSearchTarget()
        }
        .onAppear {
            showSidebarEdgeHintIfNeeded()
        }
        .onChange(of: snapshot.workspaces) {
            if let renamingWorkspaceName, !snapshot.workspaces.contains(where: { $0.name == renamingWorkspaceName }) {
                finishWorkspaceRename(cancelled: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: workspaceSidebarWillCollapseNotification)) { notification in
            guard notificationPanel(from: notification)?.monitorScopeId == snapshot.targetMonitorScopeId else { return }
            guard snapshot.visibleWidth > collapsedWidth + 0.5 else {
                isSidebarCollapsing = false
                return
            }
            finishSidebarSearch(clearText: true)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.08)) {
                isSidebarCollapsing = true
                isSidebarExpanding = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: workspaceSidebarWillExpandNotification)) { notification in
            guard notificationPanel(from: notification)?.monitorScopeId == snapshot.targetMonitorScopeId else { return }
            isSidebarCollapsing = false
            isSidebarExpanding = true
            let panel = notificationPanel(from: notification)
            let generation = panel?.hoverRevealGeneration
            // Posted just before expandSidebar marks the panel expanded; check once it has.
            DispatchQueue.main.async {
                guard let panel, !panel.isRetired, panel.state.isExpanded,
                      panel.hoverRevealGeneration == generation else { return }
                beginSidebarSearchIfNeeded(panel: panel)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: workspaceSidebarCommandSearchKeyNotification)) { notification in
            guard let panel = notificationPanel(from: notification),
                  panel.monitorScopeId == snapshot.targetMonitorScopeId
            else { return }
            adoptCommandSidebarSearchIfNeeded(panel: panel)
        }
    }

}



private func notificationPanel(from notification: Notification) -> WorkspaceSidebarPanel? {
    notification.object as? WorkspaceSidebarPanel
}

struct WorkspaceSidebarContainerView: View {
    let state: WorkspaceSidebarPanelState
    let actions: WorkspaceSidebarActions

    var body: some View {
        let snapshot = workspaceSidebarSnapshot(shared: TrayMenuModel.shared, panel: state)
        Group {
            if state.contentLoaded {
                WorkspaceSidebarView(
                    snapshot: snapshot,
                    actions: actions
                )
            } else {
                Color.clear
            }
        }
        .modifier(WorkspaceSidebarWallpaperContrast(
            snapshot: snapshot,
            refreshGeneration: TrayMenuModel.shared.wallpaperRefreshGeneration
        ))
    }
}
extension WorkspaceSidebarView {
    func workspacePage(
        workspaces: [WorkspaceSidebarWorkspaceViewModel],
        expansionProgress: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        topPadding: CGFloat,
        isInteractive: Bool,
        showsCreateWorkspace: Bool = true,
        allowsActivation: Bool? = nil,
    ) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                workspacePageContent(workspaces: workspaces, expansionProgress: expansionProgress,
                                 leadingInset: leadingInset, trailingInset: trailingInset, topPadding: topPadding,
                                 showsCreateWorkspace: showsCreateWorkspace,
                                 allowsActivation: allowsActivation)
            }
            .onChange(of: selectedSearchTarget) { _, target in
                guard isInteractive, let target,
                    workspaceSidebarSearchSelections(workspaces: workspaces, includeWorkspaceHeaders: true).contains(target) else { return }
                proxy.scrollTo(target, anchor: .top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    func workspacePageContent(
        workspaces: [WorkspaceSidebarWorkspaceViewModel], expansionProgress: CGFloat,
        leadingInset: CGFloat, trailingInset: CGFloat, topPadding: CGFloat,
        showsCreateWorkspace: Bool = true,
        allowsActivation: Bool? = nil, measuring: Bool = false
    ) -> some View {
            VStack(alignment: .leading, spacing: SpacingToken.s) {
                if expansionProgress >= workspaceSidebarRowsRevealProgress,
                   workspaceSidebarShowsNoSearchMatches(query: searchText, pageWorkspaces: workspaces) {
                    HStack(spacing: SpacingToken.s) {
                        Text("No matches for \u{201C}\(searchText)\u{201D}")
                            .font(.system(size: TypographyToken.body))
                            .foregroundStyle(sidebarColors.text(opacity: 0.55))
                        Button("Clear") { finishSidebarSearch(clearText: true) }
                            .buttonStyle(.link)
                            .font(.system(size: TypographyToken.body))
                        Spacer()
                    }
                    .padding(.horizontal, workspaceSidebarRowHorizontalPadding)
                    .padding(.vertical, SpacingToken.xs)
                }
                // Source/target indices and slot height are page-level facts:
                // resolve them once here instead of rescanning the page list
                // (and the drop targets) for every card on every drag event.
                let reorderContext = reorderPageContext(pageWorkspaces: workspaces)
                ForEach(Array(workspaces.enumerated()), id: \.element.id) { index, workspace in
                    workspaceSection(
                        workspace: workspace,
                        expansionProgress: expansionProgress,
                        emitsDropTarget: !measuring,
                        allowsWorkspaceActivation: allowsActivation ?? allowsWorkspaceActivation(),
                        reorderNeighborOffset: reorderNeighborOffset(for: workspace, visibleIndex: index, context: reorderContext),
                        reorderNeighborDelay: reorderNeighborDelay(for: workspace, visibleIndex: index, context: reorderContext),
                        reorderLandingResidual: reorderLandingResidual(for: workspace, context: reorderContext),
                        reorderLandingGapHeight: reorderLandingGapHeight(for: workspace, context: reorderContext)
                    )
                }
                if showsCreateWorkspace && !workspaceSidebarShowsCreateWorkspace(selectedScopeId: snapshot.selectedMonitorScopeId) {
                    Text("Showing this display only \u{2014} switch scope above to add workspaces.")
                        .font(.caption)
                        .foregroundStyle(sidebarColors.text(opacity: 0.55))
                        .padding(.horizontal, SpacingToken.m)
                        .padding(.vertical, SpacingToken.xs)
                }
                if showsCreateWorkspace && workspaceSidebarShowsCreateWorkspace(selectedScopeId: snapshot.selectedMonitorScopeId) {
                    let createMonitorScopeId = workspaceSidebarWorkspaceCreateScope(
                        selectedScopeId: snapshot.selectedMonitorScopeId,
                        targetMonitorScopeId: snapshot.targetMonitorScopeId,
                        focusedScopeId: snapshot.focusedMonitorScopeId,
                    )
                    WorkspaceSidebarCreateWorkspaceSection(
                        projectId: workspaceProjectDefaultId,
                        monitorScopeId: createMonitorScopeId,
                        dragPreview: snapshot.dropPreview,
                        expansionProgress: expansionProgress,
                        layout: snapshot.configuration,
                        emitsDropTarget: !measuring,
                        onCreateWorkspace: {
                            actions.send(.createWorkspace(
                                projectId: workspaceProjectDefaultId,
                                monitorScopeId: createMonitorScopeId
                            ))
                        },
                        onDropPayload: { payload in
                            switch payload {
                                case .window(let windowId):
                                    actions.send(.moveWindowToNewWorkspace(
                                        windowId,
                                        projectId: workspaceProjectDefaultId,
                                        monitorScopeId: createMonitorScopeId,
                                    ))
                                case .tabGroup(let representativeWindowId):
                                    actions.send(.moveTabGroupToNewWorkspace(
                                        representativeWindowId,
                                        projectId: workspaceProjectDefaultId,
                                        monitorScopeId: createMonitorScopeId,
                                    ))
                            }
                        },
                        actions: actions,
                    )
                }
            }
            .padding(.leading, leadingInset)
            .padding(.trailing, trailingInset)
            .padding(.top, topPadding)
            .padding(.bottom, SpacingToken.m)
    }

    /// Page-level reorder facts shared by every card: resolved once per page
    /// render so per-card helpers are O(1). Indices are into the page's full
    /// workspace list, exactly as the per-card scans resolved them.
    private struct ReorderPageContext {
        let preview: WorkspaceSidebarReorderPreview
        let sourceIndex: Int?
        let targetIndex: Int?
        let slotHeight: CGFloat?

        var landingIndex: Int? {
            targetIndex.map { preview.placeAfter ? $0 + 1 : $0 }
        }
    }

    private func reorderPageContext(
        pageWorkspaces: [WorkspaceSidebarWorkspaceViewModel],
    ) -> ReorderPageContext? {
        guard let preview = snapshot.reorderPreview else { return nil }
        return ReorderPageContext(
            preview: preview,
            sourceIndex: pageWorkspaces.firstIndex(where: { $0.name == preview.workspaceName }),
            targetIndex: pageWorkspaces.firstIndex(where: { $0.name == preview.targetWorkspaceName }),
            slotHeight: workspaceSidebarReorderSlotHeight(sourceName: preview.workspaceName),
        )
    }

    /// Spaceman-style slide-aside while a workspace is being carried: cards
    /// between the origin and the landing slot shift by one dragged-card
    /// height (measured live, plus list spacing) so the gap opens exactly
    /// where the card will land. No valid landing slot → no displacement.
    /// `visibleIndex` is into this page's list.
    private func reorderNeighborOffset(
        for workspace: WorkspaceSidebarWorkspaceViewModel,
        visibleIndex: Int,
        context: ReorderPageContext?,
    ) -> CGFloat {
        guard let context,
              context.preview.workspaceName != workspace.name,
              let sourceIndex = context.sourceIndex,
              let landingIndex = context.landingIndex,
              let slotHeight = context.slotHeight
        else { return 0 }
        return workspaceSidebarReorderNeighborOffset(
            cardIndex: visibleIndex,
            sourceIndex: sourceIndex,
            landingIndex: landingIndex,
            slotHeight: slotHeight,
        )
    }

    /// Ripple delay for this card's slide-aside, by slot distance from the
    /// landing point (0 for the dragged card and unaffected cards).
    private func reorderNeighborDelay(
        for workspace: WorkspaceSidebarWorkspaceViewModel,
        visibleIndex: Int,
        context: ReorderPageContext?,
    ) -> Double {
        guard let context,
              context.preview.workspaceName != workspace.name,
              let landingIndex = context.landingIndex
        else { return 0 }
        return workspaceSidebarReorderNeighborDelay(distance: abs(visibleIndex - landingIndex))
    }

    /// Release-glide residual for the carried card: pointer translation
    /// minus the layout shift its landing slot will grant, so the card
    /// glides only the final stretch after commit. No landing slot (cancel)
    /// means the card glides home from the pointer position.
    private func reorderLandingResidual(
        for workspace: WorkspaceSidebarWorkspaceViewModel,
        context: ReorderPageContext?,
    ) -> CGSize {
        guard let drag = snapshot.reorderDrag, drag.workspaceName == workspace.name else { return .zero }
        guard let context,
              let sourceIndex = context.sourceIndex,
              let landingIndex = context.landingIndex,
              let slotHeight = context.slotHeight
        else { return drag.translation }
        return workspaceSidebarReorderReleaseResidual(
            translation: drag.translation,
            landingDeltaHeight: CGFloat(landingIndex - sourceIndex) * slotHeight,
        )
    }

    /// Landing-gap height for the insertion indicator on the preview's
    /// target card: the measured slot height the slide-aside opened.
    private func reorderLandingGapHeight(
        for workspace: WorkspaceSidebarWorkspaceViewModel,
        context: ReorderPageContext?,
    ) -> CGFloat {
        guard let context,
              context.preview.targetWorkspaceName == workspace.name,
              let slotHeight = context.slotHeight
        else { return 0 }
        return slotHeight
    }

    /// Measured height of the dragged card plus the 6pt list spacing, from
    /// the live drop-target frames. Nil until frames publish (first frame of
    /// a drag), which simply means no slide-aside for that instant.
    private func workspaceSidebarReorderSlotHeight(sourceName: String) -> CGFloat? {
        workspaceSidebarDropTargets.first {
            // This panel's card, not the first same-named card on any display.
            guard $0.monitorScopeId == nil || $0.monitorScopeId == snapshot.targetMonitorScopeId else { return false }
            if case .workspace(let name) = $0.kind { return name == sourceName }
            return false
        }.map { $0.rect.height + 6 }
    }

    @ViewBuilder
    private func workspaceSection(
        workspace: WorkspaceSidebarWorkspaceViewModel,
        expansionProgress: CGFloat,
        emitsDropTarget: Bool,
        allowsWorkspaceActivation: Bool,
        reorderNeighborOffset: CGFloat = 0,
        reorderNeighborDelay: Double = 0,
        reorderLandingResidual: CGSize = .zero,
        reorderLandingGapHeight: CGFloat = 0,
    ) -> some View {
        let isFromOtherDisplay = false
        let isInUseOnOtherDisplay = allowsWorkspaceActivation &&
            workspaceSidebarWorkspaceIsOnOtherDisplay(
                workspace,
                selectedScopeId: snapshot.targetMonitorScopeId
            )
        WorkspaceSidebarWorkspaceSection(
            workspace: workspace,
            dragPreview: snapshot.dropPreview,
            // Per-section filtering: only the carried card receives the live
            // drag state (changing every event), only source/target receive
            // the preview. Bystanders get a stable bool instead, so their
            // bodies are skipped between slot changes during a drag.
            reorderPreview: (snapshot.reorderPreview?.workspaceName == workspace.name
                || snapshot.reorderPreview?.targetWorkspaceName == workspace.name) ? snapshot.reorderPreview : nil,
            reorderDrag: snapshot.reorderDrag?.workspaceName == workspace.name ? snapshot.reorderDrag : nil,
            reorderActive: snapshot.reorderDrag != nil || snapshot.reorderPreview != nil,
            reorderNeighborOffset: reorderNeighborOffset,
            reorderNeighborDelay: reorderNeighborDelay,
            reorderLandingResidual: reorderLandingResidual,
            reorderLandingGapHeight: reorderLandingGapHeight,
            expansionProgress: expansionProgress,
            layout: snapshot.configuration,
            emitsDropTarget: emitsDropTarget,
            isFromOtherDisplay: isFromOtherDisplay,
            isInUseOnOtherDisplay: isInUseOnOtherDisplay,
            isShownOnOtherDisplay: workspaceSidebarWorkspaceIsShownOnOtherDisplay(
                workspace, selectedScopeId: snapshot.targetMonitorScopeId),
            isOnFocusedMonitor: workspace.monitorScopeId == snapshot.focusedMonitorScopeId,
            allowsWorkspaceActivation: allowsWorkspaceActivation,
            isActiveOnTargetMonitor: workspace.monitorScopeId == snapshot.targetMonitorScopeId && workspace.isVisible,
            renamingWorkspaceName: $renamingWorkspaceName,
            renamingWorkspaceText: $renamingWorkspaceText,
            onBeginRenameWorkspace: {
                beginWorkspaceRename(workspace)
            },
            onCommitRenameWorkspace: {
                finishWorkspaceRename()
            },
            onCancelRenameWorkspace: {
                finishWorkspaceRename(cancelled: true)
            },
            selectedSearchTarget: isSearchEditing ? selectedSearchTarget : nil,
            isSearchFiltering: !searchText.isEmpty,
            searchTerms: workspaceSidebarSearchTerms(searchText),
            actions: actions,
            hoveredWorkspaceName: snapshot.hoveredWorkspaceName,
        )
    }

    func allowsWorkspaceActivation() -> Bool {
        snapshot.selectedMonitorScopeId == workspaceSidebarDefaultScopeId
    }

}
