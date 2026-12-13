import AppKit
import Common
import SwiftUI

// MARK: - Monitor Selector

struct WorkspaceSidebarMonitorSelector: View {
    let scopes: [WorkspaceSidebarMonitorScopeViewModel]
    let selectedScopeId: String
    let expansionProgress: CGFloat
    let sectionWidth: CGFloat
    var onSelectScope: (String) -> Void
    var measuring = false

    private var quickScopes: [WorkspaceSidebarMonitorScopeViewModel] {
        var result = [
            scopes.first { $0.id == workspaceSidebarDefaultScopeId }
                ?? WorkspaceSidebarMonitorScopeViewModel(
                    id: workspaceSidebarDefaultScopeId,
                    displayName: "Default",
                    subtitle: nil,
                    systemImageName: "display",
                    isFocusedMonitor: false
                ),
        ]
        if let focusedScope = scopes.first(where: { $0.id == workspaceSidebarFocusedScopeId }) {
            result.append(focusedScope)
        }
        return result
    }

    private var scopeControlWidth: CGFloat {
        quickScopes.reduce(0) { width, scope in
            let label = scope.id == workspaceSidebarFocusedScopeId ? "Focus" : scope.displayName
            return width + ceil((label as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: TypographyToken.body)]).width) + 22
        }
    }

    var body: some View {
        HStack(spacing: SpacingToken.xxs) {
            WorkspaceSidebarScopeSegmentedControl(
                scopes: quickScopes,
                selectedScopeId: selectedScopeId,
                onSelect: onSelectScope
            )
            .frame(width: scopeControlWidth, height: workspaceSidebarDropdownHeight)
            Spacer(minLength: 0)
        }
        .frame(width: sectionWidth, height: workspaceSidebarDropdownHeight, alignment: .leading)
        .opacity(expansionProgress)
    }
}
