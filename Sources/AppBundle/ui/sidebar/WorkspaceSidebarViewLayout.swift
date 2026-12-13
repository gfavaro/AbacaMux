import AppKit
import Common
import SwiftUI

extension WorkspaceSidebarView {
    func sidebarContent(expansionProgress: CGFloat) -> some View {
        let isCompact = expansionProgress < workspaceSidebarRowsRevealProgress
        let leadingInset = workspaceSidebarOuterLeadingPadding(isCompact: isCompact)
        let trailingInset = workspaceSidebarOuterTrailingPadding(isCompact: isCompact)
        let showsMonitorSelector = !isCompact && shouldShowTopFilterBar
        let visibleWorkspaces = workspaceSidebarVisibleWorkspaces(
            workspaces: snapshot.workspaces,
            selectedScopeId: snapshot.selectedMonitorScopeId,
            focusedMonitorScopeId: snapshot.focusedMonitorScopeId,
        )
        let filteredWorkspaces = workspaceSidebarFilteredWorkspaces(visibleWorkspaces, query: searchText)

        return VStack(alignment: .leading, spacing: 0) {
            if showsMonitorSelector {
                monitorSelectorSection(
                    expansionProgress: expansionProgress,
                    leadingInset: leadingInset,
                    trailingInset: trailingInset,
                )
            }

            if !isCompact, isSearchEditing || !searchText.isEmpty {
                sidebarSearchSection(
                    expansionProgress: expansionProgress,
                    leadingInset: leadingInset,
                    trailingInset: trailingInset,
                )
            }

            workspacePage(
                workspaces: filteredWorkspaces,
                expansionProgress: expansionProgress,
                leadingInset: leadingInset,
                trailingInset: trailingInset,
                topPadding: showsMonitorSelector ? 0 : snapshot.configuration.topPadding,
                isInteractive: true,
            )
            .frame(width: max(snapshot.visibleWidth, 0), alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)

            statusSection(
                expansionProgress: expansionProgress,
                isCompact: isCompact,
                leadingInset: leadingInset,
                trailingInset: trailingInset,
            )

            if !snapshot.configuration.showsClock {
                Color.clear
                    .frame(height: workspaceSidebarFooterBottomPadding(showsClock: false))
            }
        }
        .coordinateSpace(name: "workspaceSidebarContent")
        .onPreferenceChange(WorkspaceSidebarDropTargetPreferenceKey.self) { frames in
            actions.setDropTargets(frames)
        }
        .background {
            sidebarSurface(in: sidebarShape)
                .contentShape(Rectangle())
        }
        .overlay(alignment: snapshot.configuration.position == .left ? .trailing : .leading) {
            // A resting flat rail continues into the windows' edge, so it has no edge to mark.
            if !restingFlatRailJoinsWindows {
                Rectangle()
                    .fill(sidebarColors.separator)
                    .frame(width: snapshot.configuration.chromeAppearance(
                        systemScheme: colorScheme,
                        reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
                        increasedContrast: sidebarColors.increasedContrast,
                    ).separatorWidth)
            }
        }
        .clipShape(sidebarShape)
    }
}


extension WorkspaceSidebarView {
    var shouldShowTopFilterBar: Bool {
        snapshot.monitorScopes.contains { $0.id == workspaceSidebarFocusedScopeId }
    }
}
