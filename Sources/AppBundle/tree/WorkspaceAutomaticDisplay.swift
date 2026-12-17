import Common
import Foundation

/// Slot numbering (ADR-021): the user-facing workspaces form one ordered
/// array in presentation order, and a workspace's number is its slot —
/// `index + 1` in that array, derived live and never stored as identity.
/// Every user-facing workspace consumes a slot, whatever its naming style:
/// automatic, explicit, letter, labeled or configured persistent. Moving
/// the workspace in slot 7 to slot 2 makes `alt-2` / `workspace 2` reach
/// it, and every other number re-derives from the new order. Labels and
/// internal names travel with the workspace object; parked windows point
/// at that object, not at the number.
@MainActor
func workspaceSlotIndex(_ workspace: Workspace, focusedWorkspace: Workspace? = nil) -> Int? {
    let indices = workspaceSlotIndices(in: workspace.projectId, focusedWorkspace: focusedWorkspace)
    // A newly created transient slot may not be user-facing until a window
    // is moved into it or it becomes visible. Its provisional internal
    // name still carries the number it was created for.
    return indices[workspace.id] ?? parsePositiveWorkspaceDisplayIndex(workspace.name)
}

/// Legacy name for the slot index; kept so call sites read as before.
@MainActor
func automaticWorkspaceDisplayIndex(_ workspace: Workspace, focusedWorkspace: Workspace?) -> Int? {
    workspaceSlotIndex(workspace, focusedWorkspace: focusedWorkspace)
}

/// Allocation memo: this runs inside per-row label computation during every
/// sidebar re-render (including every drag event), so recomputing it per
/// call made drags lag. Keyed by project+focused; validated by a cheap
/// signature over the allocation's inputs (registry order, lifecycle,
/// persistent config) plus a short TTL covering the inputs the signature
/// cannot see cheaply (visibility/window counts).
@MainActor
private var workspaceSlotIndicesCache: [String: (signature: Int, computedAt: Date, indices: [WorkspaceId: Int])] = [:]

/// Test-fixture reset hook: caches are process-global, fixtures are not.
@MainActor
func invalidateAutomaticDisplayIndicesCache() {
    workspaceSlotIndicesCache.removeAll()
    clearWorkspaceNavigationShortcutCache()
}

@MainActor
func automaticWorkspaceDisplayIndicesSignature(in projectId: WorkspaceProjectId, focusedWorkspace: Workspace?) -> Int {
    var hasher = Hasher()
    hasher.combine(projectId.rawValue)
    hasher.combine(focusedWorkspace?.id.rawValue ?? "")
    hasher.combine(config.persistentWorkspaces)
    let workspaces = runtime.workspaces.projectsById[projectId].map {
        $0.workspaceOrder.compactMap { runtime.workspaces.workspaceById[$0] }.filter { $0.projectId == projectId }
    } ?? []
    for workspace in (workspaces.isEmpty ? projectWorkspaces(projectId: projectId) : workspaces) {
        hasher.combine(workspace.id.rawValue)
        hasher.combine(workspace.name)
        hasher.combine(workspace.isArchived)
        hasher.combine(workspace.lifecycle.rawValue)
        // Cheap visibility proxies: the user-facing set depends on them,
        // and they change exactly when windows attach/detach at root.
        hasher.combine(workspace.rootTilingContainer.children.count)
        hasher.combine(workspace.floatingWindows.count)
        hasher.combine(workspace.isVisible)
    }
    return hasher.finalize()
}

/// Live slot numbers for a project (memoized; see signature above).
@MainActor
func workspaceSlotIndices(in projectId: WorkspaceProjectId, focusedWorkspace: Workspace? = nil) -> [WorkspaceId: Int] {
    let cacheKey = "\(projectId.rawValue)|\(focusedWorkspace?.id.rawValue ?? "")"
    let signature = automaticWorkspaceDisplayIndicesSignature(in: projectId, focusedWorkspace: focusedWorkspace)
    if let cached = workspaceSlotIndicesCache[cacheKey],
       cached.signature == signature,
       Date().timeIntervalSince(cached.computedAt) < 0.5
    {
        return cached.indices
    }
    let indices = computeWorkspaceSlotIndices(in: projectId, focusedWorkspace: focusedWorkspace)
    workspaceSlotIndicesCache[cacheKey] = (signature: signature, computedAt: Date(), indices: indices)
    return indices
}

/// Legacy name for the slot allocation; kept so call sites read as before.
@MainActor
func automaticWorkspaceDisplayIndices(in projectId: WorkspaceProjectId, focusedWorkspace: Workspace? = nil) -> [WorkspaceId: Int] {
    workspaceSlotIndices(in: projectId, focusedWorkspace: focusedWorkspace)
}

@MainActor
private func computeWorkspaceSlotIndices(in projectId: WorkspaceProjectId, focusedWorkspace: Workspace? = nil) -> [WorkspaceId: Int] {
    // One ordered array: every user-facing workspace in presentation
    // order consumes the next slot, regardless of naming style or label.
    // Persisted stable/restored numbers remain read-compatible but no
    // longer feed this allocation.
    let visible = userFacingWorkspaces(
        orderedWorkspacesForPresentation().filter { $0.projectId == projectId && !$0.isArchived },
        focusedWorkspace: focusedWorkspace,
    )
    return Dictionary(uniqueKeysWithValues: visible.enumerated().map { ($0.element.id, $0.offset + 1) })
}

/// The slot array itself, in order: `scopedSlotWorkspaces(current:)[1]`
/// is what `alt-2` reaches.
@MainActor
func scopedSlotWorkspaces(current: Workspace) -> [Workspace] {
    orderedUserFacingWorkspaces(in: current.projectId, focusedWorkspace: current)
}

/// Legacy name for the slot array; kept so call sites read as before.
@MainActor
func scopedAutomaticDisplayWorkspaces(current: Workspace) -> [Workspace] {
    scopedSlotWorkspaces(current: current)
}

@MainActor
func createAdjacentTransientBlankWorkspaceIfAllowed(named workspaceName: String, from current: Workspace) -> Workspace? {
    guard let targetIndex = parsePositiveWorkspaceDisplayIndex(workspaceName) else {
        return nil
    }
    let slotWorkspaces = scopedSlotWorkspaces(current: current)
    guard targetIndex == nextAdjacentWorkspaceDisplayIndex(current: current) else { return nil }
    if let lastWorkspace = slotWorkspaces.last,
       orderedUserFacingWorkspaces(in: current.projectId, focusedWorkspace: current).count > 1,
       lastWorkspace.isOrdinaryEmptySlot {
        return nil
    }

    let workspace = Workspace.get(byName: nextAutomaticWorkspaceName(for: current.workspaceMonitor))
    workspace.markAsTransientBlank()
    workspace.assignProject(current.projectId)
    workspace.stableWorkspaceNumber = targetIndex
    workspace.seedMonitorIfNeeded(current.workspaceMonitor)
    return workspace
}

/// The slot after the last user-facing workspace: the only numeric target
/// past the end that may open a new blank workspace.
@MainActor
func nextAdjacentWorkspaceDisplayIndex(current: Workspace) -> Int {
    scopedSlotWorkspaces(current: current).count + 1
}

/// `next` past the last workspace, without wrapping or a list from stdin, may open a new blank
/// workspace after it, for `workspace` and `move-node-to-workspace` alike.
@MainActor
func createNextTransientBlankWorkspaceIfAllowed(
    from current: Workspace,
    isNext: Bool,
    wrapAround: Bool,
    usesStdin: Bool,
) -> Workspace? {
    guard isNext, !wrapAround, !usesStdin else { return nil }
    let nextWorkspaceIndex = nextAdjacentWorkspaceDisplayIndex(current: current)
    return createAdjacentTransientBlankWorkspaceIfAllowed(named: String(nextWorkspaceIndex), from: current)
}

/// Direct-target lookup under slot numbering (ADR-021): a numeric target
/// is a slot address (`workspace 2` is whoever sits second now, whatever
/// its internal name or label); a non-numeric target resolves by custom
/// label first, then by internal name, among user-facing workspaces.
/// `--name` remains the identity-addressed form and bypasses this.
@MainActor
func findWorkspaceBySlotOrLabel(named workspaceName: String, from current: Workspace) -> Workspace? {
    // A configured persistent workspace that has not materialized yet
    // still occupies its slot; never let an adjacent blank shadow it.
    if config.persistentWorkspaces.contains(where: { Workspace.existing(byName: $0) == nil }) {
        materializePersistedWorkspaces()
    }
    if let targetIndex = parsePositiveWorkspaceDisplayIndex(workspaceName) {
        return scopedSlotWorkspaces(current: current).getOrNil(atIndex: targetIndex - 1)
    }
    let candidates = scopedSlotWorkspaces(current: current)
    if let labeled = candidates.first(where: {
        workspaceEffectiveLabel($0.name, labels: config.legacySidebar.workspaceLabels) == workspaceName
    }) {
        return labeled
    }
    return candidates.first { $0.name == workspaceName }
}
