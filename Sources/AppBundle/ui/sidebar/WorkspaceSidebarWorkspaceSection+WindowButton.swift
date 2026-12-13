import AppKit
import Common
import SwiftUI

extension WorkspaceSidebarWorkspaceSection {
    private func moveWindowByAccessibility(windowId: UInt32, subject: WindowDragSubject, toWorkspace name: String) {
        if subject == .group {
            moveTabGroupFromSidebar(windowId, toWorkspace: name)
        } else {
            moveWindowFromSidebar(windowId, toWorkspace: name)
        }
    }

    func workspaceWindowButton(
        _ window: WorkspaceSidebarWindowViewModel,
        allowsDrag: Bool,
        subject: WindowDragSubject = .window,
        leadingHitInset: CGFloat = 0,
    ) -> some View {
        Button {
            commitOtherWorkspaceRenameIfNeeded()
            guard allowsWorkspaceActivation else { return }
            guard shouldHandleWorkspaceSidebarActivation(isEditing: false, isSidebarDragInProgress: isWorkspaceSidebarDragInProgress()) else { return }
            actions.send(.selectWindow(window.windowId))
        } label: {
            WorkspaceSidebarWindowRow(
                title: window.title ?? window.appName,
                badge: nil,
                isFocused: window.isFocused,
                suppressFocusedStyle: isSearchFiltering,
                rowHeight: rowHeight,
                isHovered: hoveredWindowId == window.windowId || selectedSearchTarget == .window(window.windowId),
                style: leadingHitInset > 0 ? .tabGroupChild : .window,
                appBundleIds: [window.appBundleId],
                appBundlePaths: [window.appBundlePath],
                highlightTerms: searchTerms,
            )
            .padding(.leading, leadingHitInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(window.title ?? window.appName)
        .accessibilityLabel(window.title.map { "\(window.appName), \($0)" } ?? window.appName)
        .accessibilityAddTraits(window.isFocused ? .isSelected : [])
        .accessibilityActions {
            // The shared per-project destination list includes this
            // workspace; a window cannot move to where it already is.
            ForEach(workspace.moveDestinationNames, id: \.self) { destinationName in
                if destinationName != workspace.name {
                    Button("Move to \(workspaceTitle(workspaceDisplayName(destinationName)))") {
                        moveWindowByAccessibility(windowId: window.windowId, subject: subject, toWorkspace: destinationName)
                    }
                }
            }
        }
        .id(WorkspaceSidebarSearchSelection.window(window.windowId))
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .modifier(WorkspaceSidebarOptionalDragModifier(
            isEnabled: allowsDrag,
            onChanged: { pointer in
                if subject == .group {
                    actions.tabGroupDragChanged(window.windowId, pointer)
                } else {
                    actions.windowDragChanged(window.windowId, pointer)
                }
            },
            onEnded: { pointer in
                if subject == .group {
                    actions.tabGroupDragEnded(window.windowId, pointer)
                } else {
                    actions.windowDragEnded(window.windowId, pointer)
                }
            },
        ))
        .workspaceSidebarDrag(enabled: allowsDrag) {
            WorkspaceSidebarDragPayload.window(window.windowId).itemProvider
        }
        .onHover { hover in
            hoveredWindowId = nextWorkspaceSidebarHoveredWindowId(
                currentHoveredWindowId: hoveredWindowId,
                windowId: window.windowId,
                isHovering: hover,
            )
        }
        .opacity(activeSidebarDragSourceWindowId == window.windowId ? 0.5 : 1)
        .overlay {
            if selectedSearchTarget == .window(window.windowId) {
                RoundedRectangle(cornerRadius: workspaceSidebarRowCornerRadius)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .animation(reduceMotion ? nil : MotionToken.reorder, value: activeSidebarDragSourceWindowId == window.windowId)
    }
}
