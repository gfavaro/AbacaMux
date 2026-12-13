import AppKit
import Common
import SwiftUI

extension WorkspaceSidebarView {
    func monitorSelectorSection(
        expansionProgress: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        measuring: Bool = false,
    ) -> some View {
        WorkspaceSidebarMonitorSelector(
            scopes: snapshot.monitorScopes,
            selectedScopeId: snapshot.selectedMonitorScopeId,
            expansionProgress: expansionProgress,
            sectionWidth: workspaceSidebarSectionWidth(expansionProgress, layout: snapshot.configuration),
            onSelectScope: { scopeId in
                actions.send(.selectMonitorScope(scopeId))
            },
            measuring: measuring,
        )
        .padding(.leading, leadingInset)
        .padding(.trailing, trailingInset)
        .padding(.top, snapshot.configuration.topPadding)
        .padding(.bottom, workspaceSidebarSectionGap)
        .zIndex(100)
    }


    func statusSection(
        expansionProgress: CGFloat,
        isCompact: Bool,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        showsClock: Bool? = nil,
    ) -> some View {
        VStack(alignment: .leading, spacing: SpacingToken.s) {
            if showsClock ?? snapshot.configuration.showsClock {
                WorkspaceSidebarStatusView(
                    sectionWidth: workspaceSidebarSectionWidth(expansionProgress, layout: snapshot.configuration),
                    isCompact: isCompact,
                    showsSeconds: snapshot.configuration.showsSeconds,
                    showsDate: snapshot.configuration.showsDate,
                    showsWeekday: snapshot.configuration.showsWeekday,
                )
            }

        }
        .padding(.leading, leadingInset)
        .padding(.trailing, trailingInset)
        .padding(.top, SpacingToken.xs)
        .padding(.bottom, workspaceSidebarStatusBottomPadding(isCompact: isCompact) + 4)
    }

    func sidebarSearchSection(
        expansionProgress: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
    ) -> some View {
        WorkspaceSidebarSearchField(
            text: $searchText,
            requestsFocus: searchUsesNativeEditor,
            onEditorReady: sidebarSearchEditorReady,
            onCommand: handleSidebarSearchKey
        )
        .frame(width: workspaceSidebarSectionWidth(expansionProgress, layout: snapshot.configuration), height: workspaceSidebarSearchHeight)
        .padding(.leading, leadingInset)
        .padding(.trailing, trailingInset)
        .padding(.top, workspaceSidebarSearchTopPadding)
        .padding(.bottom, workspaceSidebarSectionGap)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }
}
