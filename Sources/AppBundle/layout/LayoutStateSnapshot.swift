import AppKit
import Common

struct WorkspaceLayoutStateSnapshot: Equatable {
    let workspaceTreeHashes: [Int]
    let focusedWorkspace: ObjectIdentifier
    let focusedWindowId: UInt32?
    let selectionGeneration: Generation

    @MainActor
    static func capture() -> Self {
        // Hash combine instead of building one large String per node: this runs
        // twice per AX event over every workspace, and equality within this
        // process is all the comparison at the call site needs.
        func hashTree(_ node: TreeNode, _ hasher: inout Hasher) {
            if let window = node as? Window {
                hasher.combine(1)
                hasher.combine(window.windowId)
                hasher.combine(window.isInactiveWindowTab)
                hasher.combine(window.minimumLayoutSize.width)
                hasher.combine(window.minimumLayoutSize.height)
                return
            }
            guard let container = node as? TilingContainer else {
                hasher.combine(2)
                hasher.combine(node.children.count)
                for child in node.children { hashTree(child, &hasher) }
                return
            }
            hasher.combine(3)
            hasher.combine(container.layout.rawValue)
            hasher.combine(container.orientation.rawValue)
            hasher.combine(container.isMasterStack)
            hasher.combine(container.masterRatio ?? -1)
            // Field-wise, not String(describing:): this runs twice per
            // refresh session over every container.
            hasher.combine(container.appliedMasterConfig?.size ?? -1)
            hasher.combine(container.appliedMasterConfig?.side.rawValue ?? "")
            hasher.combine(container.dwindleOrientation?.rawValue ?? "")
            for ratio in container.dwindleChildRatios { hasher.combine(ratio) }
            for child in container.children {
                hasher.combine(child.getWeight(container.orientation))
                hasher.combine(child.scrollingColumnWidth ?? -1)
                hashTree(child, &hasher)
            }
        }

        let hashes = Workspace.all.map { workspace in
            var hasher = Hasher()
            hasher.combine(ObjectIdentifier(workspace))
            hasher.combine(workspace.arrangement.rawValue)
            let monitor = workspace.workspaceMonitor
            hasher.combine(monitor.displayUUID ?? monitor.name)
            hasher.combine(monitor.visibleRect.width)
            hasher.combine(monitor.visibleRect.height)
            let gaps = ResolvedGaps(gaps: config.gaps, monitor: monitor)
            hasher.combine(gaps.inner.horizontal)
            hasher.combine(gaps.inner.vertical)
            hasher.combine(gaps.outer.left)
            hasher.combine(gaps.outer.right)
            hasher.combine(gaps.outer.top)
            hasher.combine(gaps.outer.bottom)
            hashTree(workspace.rootTilingContainer, &hasher)
            for floating in workspace.floatingWindows {
                hasher.combine(floating.windowId)
                hasher.combine(floating.lastKnownActualRect?.width ?? -1)
                hasher.combine(floating.lastKnownActualRect?.height ?? -1)
                hasher.combine(floating.lastKnownActualRect?.topLeftX ?? -1)
                hasher.combine(floating.lastKnownActualRect?.topLeftY ?? -1)
            }
            return hasher.finalize()
        }
        return Self(workspaceTreeHashes: hashes,
                    focusedWorkspace: ObjectIdentifier(focus.workspace),
                    focusedWindowId: focus.windowOrNil?.windowId,
                    selectionGeneration: runtime.refresh.currentSelectionGeneration)
    }
}

