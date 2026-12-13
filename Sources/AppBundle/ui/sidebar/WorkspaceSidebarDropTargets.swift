import SwiftUI

/// Resting card frames, kept per panel (monitor scope). Each panel publishes only
/// its own frames and they are converted through that panel alone; converting one
/// panel's frames through every visible panel produced phantom targets on the
/// other displays. `workspaceSidebarDropTargets` is the flattened view for
/// callers that hit-test by point (the point's panel scopes the match).
@MainActor
var workspaceSidebarDropTargetsByPanelScopeId: [String: [WorkspaceSidebarDropTarget]] = [:] {
    didSet { workspaceSidebarDropTargetsFlattenedCache = nil }
}

/// Flattened targets, cached between frame publishes: hit-testing during a
/// drag read this per mouse event and re-flattening allocated a fresh array
/// every time. Invalidated whenever a panel publishes or clears its slice
/// (`updateDropTargets`/`clearDropTargets` write the dictionary above).
@MainActor
private var workspaceSidebarDropTargetsFlattenedCache: [WorkspaceSidebarDropTarget]?

@MainActor
var workspaceSidebarDropTargets: [WorkspaceSidebarDropTarget] {
    if let workspaceSidebarDropTargetsFlattenedCache {
        return workspaceSidebarDropTargetsFlattenedCache
    }
    let flattened = workspaceSidebarDropTargetsByPanelScopeId.values.flatMap { $0 }
    workspaceSidebarDropTargetsFlattenedCache = flattened
    return flattened
}

enum WorkspaceSidebarDropTargetKind: Equatable {
    case workspace(String)
    case newWorkspace(projectId: WorkspaceProjectId, monitorScopeId: String)
    case monitor(String)
}

struct WorkspaceSidebarDropTarget {
    let kind: WorkspaceSidebarDropTargetKind
    let rect: Rect
    /// The panel whose view published this frame; nil only for synthetic targets.
    var monitorScopeId: String? = nil
}

struct WorkspaceSidebarDropTargetFrame: Equatable {
    let kind: WorkspaceSidebarDropTargetKind
    let frame: CGRect
}

struct WorkspaceSidebarDropTargetPreferenceKey: PreferenceKey {
    static let defaultValue: [WorkspaceSidebarDropTargetFrame] = []

    static func reduce(value: inout [WorkspaceSidebarDropTargetFrame], nextValue: () -> [WorkspaceSidebarDropTargetFrame]) {
        value.append(contentsOf: nextValue())
    }
}

@MainActor
func workspaceSidebarDropTarget(at mouseLocation: CGPoint, hitSlop: NSEdgeInsets = NSEdgeInsets()) -> WorkspaceSidebarDropTarget? {
    WorkspaceSidebarPanel.panel(containing: mouseLocation)
        .flatMap { panel in
            workspaceSidebarDropTargets.last(where: { target in
                // Only this panel's own targets: a same-named card on another
                // display must never match a point on this one.
                (target.monitorScopeId == nil || target.monitorScopeId == panel.monitorScopeId) &&
                    panel.visibleScreenRectNormalized()?.contains(target.rect.center) == true &&
                    target.rect.expanded(
                        left: hitSlop.left,
                        right: hitSlop.right,
                        top: hitSlop.top,
                        bottom: hitSlop.bottom
                    ).contains(mouseLocation)
            })
        }
}
