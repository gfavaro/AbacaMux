import AppKit
import Common

@MainActor
func createBlankWorkspace(projectId: WorkspaceProjectId, monitor: Monitor) -> Workspace {
    let workspace = Workspace.get(byName: nextAutomaticWorkspaceName(for: monitor))
    workspace.markAsTransientBlank()
    workspace.assignProject(projectId)
    workspace.seedMonitorIfNeeded(monitor)
    return workspace
}

/// A brand-new empty workspace the user asked for by name (Mapa create).
/// Never the retained empty slot — that slot is navigation plumbing, may
/// be showing on another display, and reusing it made "New workspace"
/// select an old space instead of creating one. Marked user-created so
/// the light session's post-mutation reconciliation keeps it: a plain
/// transient blank is pruned there before the Mapa reloads its cards,
/// which is why creation used to show the banner and no new card.
@MainActor
func createExplicitBlankWorkspace(projectId: WorkspaceProjectId, monitor: Monitor) -> Workspace {
    let workspace = Workspace.get(byName: nextAutomaticWorkspaceName(for: monitor))
    workspace.markAsUserCreatedEmpty()
    workspace.assignProject(projectId)
    workspace.seedMonitorIfNeeded(monitor)
    return workspace
}

@MainActor
func getOrCreateAdjacentBlankWorkspace(projectId: WorkspaceProjectId, monitor: Monitor) -> Workspace {
    let scope = WorkspaceScope(projectId: projectId)
    if let workspaceId = retainedEmptyWorkspaceId(in: scope),
       let workspace = runtime.workspaces.workspaceById[workspaceId],
       workspaceIsAvailableForMonitor(workspace, monitor: monitor)
    {
        return workspace
    }
    return createBlankWorkspace(projectId: projectId, monitor: monitor)
}

@MainActor
func deleteWorkspace(_ workspace: Workspace) throws {
    adoptPresentedWorkspaceOrder(workspace.projectId)
    let fallback = workspaceFallbackForDeletion(
        excluding: workspace,
        projectId: workspace.projectId,
        monitor: workspace.workspaceMonitor,
    )
    moveWorkspaceContents(from: workspace, to: fallback)
    if workspace.isVisible {
        check(
            workspace.workspaceMonitor.setActiveWorkspace(fallback),
            "Can't activate fallback workspace '\(fallback.name)' while deleting workspace '\(workspace.name)'",
        )
    }
    if focus.workspace == workspace {
        _ = setFocus(to: fallback.toLiveFocus())
    }
    removeWorkspaceFromRegistry(workspace, forgetLabel: true)
    checkWorkspaceHierarchyInvariants()
}

@MainActor
func workspaceFallbackForDeletion(
    excluding workspace: Workspace,
    projectId: WorkspaceProjectId,
    monitor: Monitor,
) -> Workspace {
    closestWorkspaceForDeletion(
        excluding: workspace,
        projectId: projectId,
        monitor: monitor,
    )
        ?? createBlankWorkspace(projectId: projectId, monitor: monitor)
}

@MainActor
func closestWorkspaceForDeletion(
    excluding workspace: Workspace,
    projectId: WorkspaceProjectId,
    monitor: Monitor,
) -> Workspace? {
    let scopedCandidates = userFacingWorkspaces(
        orderedWorkspaces(in: projectId),
        focusedWorkspace: focus.workspace,
    )
        // A workspace showing on another display cannot take this one's place: activating
        // it here is refused, which crashed deletion (WinMux issue #45). So is one assigned elsewhere.
        .filter { $0 === workspace || !runtime.workspaces.isWorkspaceActive($0.id, outside: MonitorViewportId(monitor)) &&
            !isAssignedElsewhere($0.name, than: monitor) }
    let automaticCandidates = scopedCandidates.filter(\.usesAutomaticDisplayName)
    let candidates = workspace.usesAutomaticDisplayName && automaticCandidates.contains(workspace)
        ? automaticCandidates
        : scopedCandidates

    guard let deletedIndex = candidates.firstIndex(where: { $0 === workspace }) else {
        return candidates.first { $0 !== workspace }
    }
    if let next = candidates.getOrNil(atIndex: deletedIndex + 1) {
        return next
    }
    if deletedIndex > 0 {
        return candidates[deletedIndex - 1]
    }
    return nil
}

@MainActor
func moveWorkspaceContents(from source: Workspace, to target: Workspace) {
    guard source != target else { return }
    for child in source.children {
        switch child.nodeCases {
            case .window(let window):
                window.bind(to: target, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
            case .tilingContainer(let container):
                container.bind(to: target.rootTilingContainer, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
            case .macosFullscreenWindowsContainer(let container):
                for window in container.children.filterIsInstance(of: Window.self) {
                    window.bind(to: target.macOsNativeFullscreenWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
                }
            case .macosHiddenAppsWindowsContainer(let container):
                for window in container.children.filterIsInstance(of: Window.self) {
                    window.bind(to: target.macOsNativeHiddenAppsWindowsContainer, adaptiveWeight: WEIGHT_DOESNT_MATTER, index: INDEX_BIND_LAST)
                }
            case .workspace, .macosMinimizedWindowsContainer, .macosPopupWindowsContainer:
                break
        }
    }
    for window in workspaceOwnedMinimizedWindows(source) {
        switch window.layoutReason {
            case .macos(let prevParentKind, _):
                window.layoutReason = .macos(prevParentKind: prevParentKind, prevWorkspaceName: target.name)
            case .standard:
                break
        }
    }
}

@MainActor
/// `forgetLabel` is for the user deleting the workspace; an automatic prune keeps a
/// configured label for when the workspace comes back.
func removeWorkspaceFromRegistry(_ workspace: Workspace, forgetLabel: Bool) {
    if projectWorkspaces(projectId: workspace.projectId).contains(where: { $0.restoredDisplayIndex != nil }) {
        adoptPresentedWorkspaceOrder(workspace.projectId)
    }
    discardPendingRestartWindows(forWorkspace: workspace.name)
    if forgetLabel || isDraftWorkspaceName(workspace.name) { clearWorkspaceLabelIfNeeded(workspace.name) }
    _ = runtime.workspaces.removeWorkspace(workspace)
}

/// Makes the live project order match the order shown, then drops the restored numbers.
/// Numbering is positional, so adopting the presented order into the registry
/// is all a reorder needs to renumber.
@MainActor
func adoptPresentedWorkspaceOrder(_ projectId: WorkspaceProjectId) {
    guard projectWorkspaces(projectId: projectId).contains(where: { $0.restoredDisplayIndex != nil }) else { return }
    runtime.workspaces.reorderProjectWorkspaces(projectId,
        leading: orderedWorkspaces(in: projectId).map(\.id))
    for survivor in projectWorkspaces(projectId: projectId)
    where survivor.restoredDisplayIndex != nil {
        survivor.restoredDisplayIndex = nil
    }
}

/// Moves `workspace` to just before `target` in its project's order, or to the end when
/// `target` is nil.
///
/// Persistent semantics (one rule for drag, keyboard, VoiceOver and CLI): a configured
/// persistent workspace's slot is its index in the project's displayed order, and that
/// index never changes as a side effect of reordering. Movable workspaces therefore
/// reorder only within the contiguous movable run they already sit in; a move that
/// would cross or displace a persistent workspace is refused (false), never partially
/// applied. Landing immediately before a persistent workspace from above it is fine —
/// the persistent index is preserved — landing there from below it is not.
@MainActor
@discardableResult
func moveWorkspaceInOrder(_ workspace: Workspace, before target: Workspace?) -> Bool {
    let projectId = workspace.projectId
    guard target !== workspace, !workspace.isConfiguredPersistent,
          target.map({ $0.projectId == projectId && !$0.isArchived }) ?? true
    else { return false }
    let displayed = orderedWorkspaces(in: projectId)
    let before = displayed.map(\.id)
    var order = before.filter { $0 != workspace.id }
    let index = target.flatMap { order.firstIndex(of: $0.id) } ?? order.endIndex
    order.insert(workspace.id, at: index)
    // A move that changes nothing must not touch order or saved state.
    guard order != before else { return false }
    // Refuse any move that shifts a persistent workspace off its fixed index.
    let persistentIds = Set(displayed.filter(\.isConfiguredPersistent).map(\.id))
    guard before.enumerated().allSatisfy({ offset, id in
        !persistentIds.contains(id) || order.firstIndex(of: id) == offset
    }) else { return false }
    adoptPresentedWorkspaceOrder(projectId)
    runtime.workspaces.reorderProjectWorkspaces(projectId, leading: order)
    schedulePersistedFrozenWorldSave()
    return orderedWorkspaces(in: projectId).map(\.id) != before
}

/// Steps `workspace` by `offset` places in the order the sidebar displays (empty
/// displayed workspaces included, so keyboard/VoiceOver steps match the cards).
/// False for a zero offset, at either end of the movable run, and for persistent
/// workspaces — the same fixed-slot rule the drag preview enforces.
@MainActor
@discardableResult
func moveWorkspaceInOrder(_ workspace: Workspace, by offset: Int) -> Bool {
    guard offset != 0, !workspace.isConfiguredPersistent else { return false }
    // Steps run over the cards the sidebar actually shows: empty displayed
    // workspaces count, hidden transient blanks do not.
    let shown = orderedUserFacingWorkspaces(in: workspace.projectId, focusedWorkspace: focus.workspace)
    guard let index = shown.firstIndex(of: workspace) else { return false }
    let destination = index + offset
    guard shown.indices.contains(destination) else { return false }
    // The whole path must stay inside the movable run: stepping over (or onto) a
    // persistent workspace would displace its fixed slot.
    let crossed = offset < 0 ? shown[destination ... index] : shown[index ... destination]
    guard crossed.allSatisfy({ !$0.isConfiguredPersistent }) else { return false }
    let beforeIndex = offset < 0 ? destination : destination + 1
    return moveWorkspaceInOrder(workspace, before: shown.indices.contains(beforeIndex) ? shown[beforeIndex] : nil)
}

/// Grace for an emptied-by-closure workspace after the user leaves it:
/// long enough to come back or open the next window there, short enough
/// that abandoned empties do not accumulate.
let emptiedWorkspaceGrace: TimeInterval = 30

@MainActor
func pruneEmptyWorkspaces(now: Date = .now) {
    let retainedEmptyWorkspaceIds = retainedEmptyWorkspaceIdsByScope()
    let focusedWorkspaceBeforePrune = focus.workspace
    let workspacesToRemove = Workspace.all.filter {
        !workspaceShouldSurviveReconciliation($0, retainedEmptyWorkspaceIds: retainedEmptyWorkspaceIds, now: now)
    }
    var focusedReplacement: Workspace?

    for workspace in workspacesToRemove {
        let replacement = replacementWorkspaceForPrunedWorkspace(
            workspace,
            retainedEmptyWorkspaceIds: retainedEmptyWorkspaceIds,
        )
        if workspace.isVisible, let replacement {
            check(
                workspace.workspaceMonitor.setActiveWorkspace(replacement),
                "Can't replace pruned empty workspace '\(workspace.name)' with '\(replacement.name)'",
            )
        }
        if workspace == focusedWorkspaceBeforePrune {
            focusedReplacement = focusReplacementForPrunedWorkspace(workspace) ?? replacement
        }
        removeWorkspaceFromRegistry(workspace, forgetLabel: false)
    }

    if let focusedReplacement, focus.workspace != focusedReplacement {
        _ = setFocus(to: focusedReplacement.toLiveFocus())
    }
}

@MainActor
func focusReplacementForPrunedWorkspace(_ workspace: Workspace) -> Workspace? {
    let visibleWorkspaces = Workspace.all.filter { $0.isVisible && $0 != workspace }
    if let mainVisible = visibleWorkspaces.first(where: { $0 === mainMonitor.activeWorkspace }) {
        return mainVisible
    }
    return visibleWorkspaces.first { $0.projectId == workspace.projectId } ?? visibleWorkspaces.first
}

@MainActor
func workspaceShouldSurviveReconciliation(
    _ workspace: Workspace,
    retainedEmptyWorkspaceIds: [WorkspaceScope: WorkspaceId],
    now: Date = .now,
) -> Bool {
    guard !workspace.isArchived else { return false }
    if workspace.isEmptiedByClosure, !workspaceHasLifecycleWindows(workspace) {
        return emptiedWorkspaceShouldSurvive(workspace, now: now)
    }
    return workspace.isVisible || workspaceHasLifecycleWindows(workspace) || workspace.isConfiguredPersistent ||
        workspace.isUserCreatedEmpty ||
        workspaceIsAwaitingRestoredWindows(workspace.name) || isPendingNewWindowReturnWorkspace(workspace) ||
        macosMinimizedWindowsContainer.children.contains { ($0 as? Window)?.minimizedOriginWorkspace === workspace } ||
        projectWorkspaces(projectId: workspace.projectId).filter { !$0.isArchived }.count == 1 ||
        retainedEmptyWorkspaceIds[WorkspaceScope(projectId: workspace.projectId)] == workspace.id
}

@MainActor
func replacementWorkspaceForPrunedWorkspace(
    _ workspace: Workspace,
    retainedEmptyWorkspaceIds: [WorkspaceScope: WorkspaceId],
) -> Workspace? {
    let scope = WorkspaceScope(projectId: workspace.projectId)
    if let retainedWorkspaceId = retainedEmptyWorkspaceIds[scope],
       retainedWorkspaceId != workspace.id,
       let retainedWorkspace = runtime.workspaces.workspaceById[retainedWorkspaceId],
       workspaceIsAvailableForMonitor(retainedWorkspace, monitor: workspace.workspaceMonitor)
    {
        return retainedWorkspace
    }
    if let candidate = orderedWorkspaces(in: scope).first(where: {
        $0.id != workspace.id &&
            workspaceShouldSurviveReconciliation($0, retainedEmptyWorkspaceIds: retainedEmptyWorkspaceIds) &&
            (workspaceHasVisibleWindows($0) || $0.isConfiguredPersistent) &&
            workspaceIsAvailableForMonitor($0, monitor: workspace.workspaceMonitor)
    }) {
        return candidate
    }
    if workspace.isVisible {
        return createBlankWorkspace(projectId: workspace.projectId, monitor: workspace.workspaceMonitor)
    }
    return nil
}

/// An emptied workspace survives while focused or visible on a display;
/// leaving starts the grace, returning cancels it, expiry prunes it.
@MainActor
func emptiedWorkspaceShouldSurvive(_ workspace: Workspace, now: Date) -> Bool {
    if workspace.isVisible || focus.workspace === workspace {
        workspace.emptyGraceExpiresAt = nil
        return true
    }
    if let expiresAt = workspace.emptyGraceExpiresAt {
        return now < expiresAt
    }
    let expiresAt = now.addingTimeInterval(emptiedWorkspaceGrace)
    workspace.emptyGraceExpiresAt = expiresAt
    scheduleEmptiedWorkspaceGraceExpiry(workspaceId: workspace.id, expiresAt: expiresAt)
    return true
}

@MainActor
private func scheduleEmptiedWorkspaceGraceExpiry(workspaceId: WorkspaceId, expiresAt: Date) {
    let delay = max(expiresAt.timeIntervalSinceNow, 0)
    _ = runtime.task {
        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
        await MainActor.run {
            guard let workspace = runtime.workspaces.workspaceById[workspaceId],
                  workspace.isEmptiedByClosure,
                  !workspace.isVisible, focus.workspace !== workspace,
                  let deadline = workspace.emptyGraceExpiresAt, Date.now >= deadline
            else { return }
            scheduleRefreshSession(.onFocusChanged, recordsActivation: false)
        }
    }
}

@MainActor
func ensureVisibleWorkspaces() {
    for monitor in monitors where runtime.workspaces.visibleWorkspace(for: monitor) == nil {
        let workspace = availablePreferredWorkspace(projectId: workspaceProjectDefaultId, monitor: monitor)
            ?? createBlankWorkspace(projectId: workspaceProjectDefaultId, monitor: monitor)
        check(monitor.setActiveWorkspace(workspace))
    }
}

@MainActor
func availablePreferredWorkspace(projectId: WorkspaceProjectId, monitor: Monitor) -> Workspace? {
    orderedWorkspacesForPresentation().first {
        $0.projectId == projectId && !$0.isArchived && workspaceIsAvailableForMonitor($0, monitor: monitor)
    }
}

