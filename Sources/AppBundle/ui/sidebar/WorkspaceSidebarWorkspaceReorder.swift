import Foundation
import QuartzCore
import SwiftUI

/// Where a dragged workspace header would land: just above or below `targetWorkspaceName`.
struct WorkspaceSidebarReorderPreview: Equatable {
    let workspaceName: String
    let targetWorkspaceName: String
    let placeAfter: Bool
    /// Panel (monitor scope) the drag is currently on; only that panel renders
    /// the carried card and slide-aside. Nil when the pointer is outside panels.
    var monitorScopeId: String? = nil
    /// Pointer translation since the drag began, so the source card can be
    /// carried under the pointer instead of merely highlighting a destination.
    var translation: CGSize = .zero

    /// Equality ignores `translation`: the landing slot is the identity.
    /// Including the pointer position made every mouse move look like a new
    /// preview, re-firing neighbor animations mid-drag.
    static func == (lhs: WorkspaceSidebarReorderPreview, rhs: WorkspaceSidebarReorderPreview) -> Bool {
        lhs.workspaceName == rhs.workspaceName
            && lhs.targetWorkspaceName == rhs.targetWorkspaceName
            && lhs.placeAfter == rhs.placeAfter
            && lhs.monitorScopeId == rhs.monitorScopeId
    }
}

/// The active workspace reorder drag, including drags that have not crossed
/// into a valid landing slot yet.
struct WorkspaceSidebarReorderDragState: Equatable {
    let workspaceName: String
    var translation: CGSize = .zero
    /// Panel (monitor scope) the drag is currently on; see the preview's scope.
    var monitorScopeId: String? = nil
}

/// Whether landing at `landingIndex` (an insertion index in the displayed list)
/// would shift a persistent workspace off its fixed index. Mirrors the model
/// guard in `moveWorkspaceInOrder(_:before:)` so the preview never promises a
/// slot the commit would refuse. `persistentFlags` is per displayed card.
func workspaceSidebarReorderLandingDisplacesPersistent(
    persistentFlags: [Bool],
    sourceIndex: Int,
    landingIndex: Int,
) -> Bool {
    guard persistentFlags.indices.contains(sourceIndex) else { return true }
    if landingIndex > sourceIndex {
        // Cards after the source up to (not including) the landing index shift
        // up one; a persistent card exactly at the landing index keeps its slot
        // (the source lands immediately before it).
        return persistentFlags[(sourceIndex + 1) ..< min(landingIndex, persistentFlags.count)].contains(true)
    }
    if landingIndex < sourceIndex {
        // Cards from the landing index to just before the source shift down one.
        return persistentFlags[max(landingIndex, 0) ..< sourceIndex].contains(true)
    }
    return false
}

/// The settled preview may stand in for a fresh one at release only when it is
/// this drag's preview, the pointer is still near the list, and the pointer is
/// not back over the dragged card itself — returning home and dropping cancels,
/// it does not commit the last slot the pointer passed through.
func workspaceSidebarReorderSettledPreview(
    _ settled: WorkspaceSidebarReorderPreview?,
    workspaceName: String,
    pointerOverOwnCard: Bool,
    nearList: Bool,
) -> WorkspaceSidebarReorderPreview? {
    guard let settled, settled.workspaceName == workspaceName, !pointerOverOwnCard, nearList else { return nil }
    return settled
}

/// Spoken position after a VoiceOver move, e.g. "Work, position 2 of 5".
func workspaceSidebarReorderPositionAnnouncement(name: String, position: Int, total: Int) -> String {
    "\(name), position \(position) of \(total)"
}

/// Per-card animation delay for slide-aside. Kept intentionally tiny: a
/// strong ripple makes distant cards lag behind the landing slot. The
/// neighbor spring itself carries the smoothness; this only separates
/// adjacent cards by a hair. `distance` is in card slots.
func workspaceSidebarReorderNeighborDelay(distance: Int) -> Double {
    Double(max(0, distance)) * 0.004
}


/// Vertical displacement for the card at `index` while a reorder preview is
/// active, Spaceman-style: cards between the source and the landing slot
/// slide one source-card height toward the vacated spot, opening a gap
/// exactly at the landing point. `slotHeight` is the dragged card's measured
/// height plus the list spacing. Returns 0 outside the moving range.
func workspaceSidebarReorderNeighborOffset(
    cardIndex: Int,
    sourceIndex: Int,
    landingIndex: Int,
    slotHeight: CGFloat,
) -> CGFloat {
    guard slotHeight > 0, sourceIndex != landingIndex else { return 0 }
    if landingIndex > sourceIndex {
        // Dragging down: cards after the source up to the landing slot move up.
        return cardIndex > sourceIndex && cardIndex < landingIndex ? -slotHeight : 0
    }
    // Dragging up: cards from the landing slot to just before the source move down.
    return cardIndex >= landingIndex && cardIndex < sourceIndex ? slotHeight : 0
}

/// How far past a card's center the pointer must travel before the landing
/// slot switches sides. Without this deadband, hovering near a boundary
/// flips the preview back and forth and the neighboring cards bounce.
let workspaceSidebarReorderHysteresis: CGFloat = 5

func workspaceSidebarReorderPlaceAfter(
    pointerY: CGFloat,
    targetCenterY: CGFloat,
    previous: WorkspaceSidebarReorderPreview?
) -> Bool {
    if let previous, abs(pointerY - targetCenterY) < workspaceSidebarReorderHysteresis {
        return previous.placeAfter
    }
    return pointerY >= targetCenterY
}

extension WorkspaceSidebarWorkspaceSection {
    /// Release glide: while dragging, track the latest landing-adjusted
    /// residual; when the drag state clears, seed that residual as the
    /// release offset (without animation) and glide it to zero over the
    /// settle spring, so the card travels the last stretch into its slot
    /// instead of cutting there. The residual already subtracts the slot
    /// delta, keeping the card continuous across the drop commit.
    func handleReorderDragTranslationChange(_ newValue: CGSize?) {
        if let newValue {
            lastReorderDragTranslation = newValue
            lastReorderReleaseResidual = reorderLandingResidual
            reorderReleaseTask?.cancel()
            reorderReleaseOffset = .zero
            return
        }
        guard lastReorderDragTranslation != .zero else { return }
        let remaining = lastReorderReleaseResidual
        lastReorderDragTranslation = .zero
        lastReorderReleaseResidual = .zero
        if reduceMotion {
            reorderReleaseOffset = .zero
            return
        }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            reorderReleaseOffset = remaining
        }
        reorderReleaseTask?.cancel()
        // Long returns (cancelled drops from far away) take a plain ease-out;
        // short residuals take the critically damped settle. No bounce either way.
        let settle: Animation = abs(remaining.height) > 140 ? Animation.easeOut(duration: 0.18) : MotionToken.reorderSettle
        reorderReleaseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled else { return }
            withAnimation(settle) {
                reorderReleaseOffset = .zero
            }
        }
    }

    /// The workspace currently being carried by a reorder drag, if it is this row.
    var reorderDragTranslation: CGSize? {
        guard reorderDrag?.workspaceName == workspace.name || reorderPreview?.workspaceName == workspace.name else { return nil }
        return reorderDrag?.translation ?? reorderPreview?.translation
    }
    var isReorderDragSource: Bool { reorderDragTranslation != nil }
    /// Any workspace is being carried (this card may be a bystander).
    var isAnyReorderActive: Bool { reorderActive || reorderDrag != nil || reorderPreview != nil }
}

/// Whether a pointer with no card under it still targets the slot after
/// the last card: inside the panel and past the last card's center
/// (hysteresis-aware). Pure decision core of the below-last fallback.
func workspaceSidebarReorderBelowLastPlaceAfter(
    pointerY: CGFloat,
    lastCenterY: CGFloat,
    previous: WorkspaceSidebarReorderPreview?,
    lastName: String,
) -> Bool {
    workspaceSidebarReorderPlaceAfter(
        pointerY: pointerY,
        targetCenterY: lastCenterY,
        previous: previous?.targetWorkspaceName == lastName ? previous : nil,
    )
}

/// The landing spot for `workspaceName` dragged to `pointer`, or nil when the pointer isn't
/// over another workspace of the same project. A spot that leaves the order unchanged is nil too.
/// Past the last card (still inside the panel) targets the end slot.
@MainActor
func workspaceSidebarReorderPreview(
    _ workspaceName: String,
    pointer: CGPoint,
    previousPreview: WorkspaceSidebarReorderPreview? = nil
) -> WorkspaceSidebarReorderPreview? {
    guard let source = Workspace.existing(byName: workspaceName) else { return nil }
    // Hysteresis history belongs to this drag only.
    let previousPreview = previousPreview?.workspaceName == workspaceName ? previousPreview : nil
    let shown = cachedShownWorkspaces(for: source)
    guard let sourceIndex = shown.firstIndex(of: source) else { return nil }
    if let preview = workspaceSidebarReorderCardPreview(
        workspaceName, pointer: pointer, previousPreview: previousPreview, source: source, shown: shown, sourceIndex: sourceIndex,
    ) {
        return preview
    }
    return workspaceSidebarReorderBelowLastPreview(
        pointer: pointer, previousPreview: previousPreview, source: source, shown: shown, sourceIndex: sourceIndex,
    )
}

/// The drag's workspace list, computed once per signature: preview runs per
/// pointer event at mouse rate. The list is the project's displayed order —
/// the cards the sidebar actually shows, empty ones included — so an empty
/// displayed workspace reorders like any other card instead of silently
/// snapping back (it is absent from the user-facing/numbered set). The
/// signature covers every input the preview reads: order, names, focus,
/// visibility, window presence and persistent flags. Cleared at drag
/// end/cancel so no stale list survives into the next drag.
@MainActor
private var reorderShownCache: (signature: Int, shown: [Workspace])?

@MainActor
private func cachedShownWorkspaces(for source: Workspace) -> [Workspace] {
    let ordered = orderedWorkspaces(in: source.projectId)
    var hasher = Hasher()
    hasher.combine(source.projectId.rawValue)
    hasher.combine(focus.workspace.name)
    for workspace in ordered {
        hasher.combine(workspace.id.rawValue)
        hasher.combine(workspace.name)
        hasher.combine(workspace.isVisible)
        hasher.combine(workspace.isConfiguredPersistent)
        hasher.combine(workspace.rootTilingContainer.children.count)
        hasher.combine(workspace.floatingWindows.count)
    }
    let signature = hasher.finalize()
    if let reorderShownCache, reorderShownCache.signature == signature {
        return reorderShownCache.shown
    }
    reorderShownCache = (signature: signature, shown: ordered)
    return ordered
}

@MainActor
private func workspaceSidebarReorderCardPreview(
    _ workspaceName: String,
    pointer: CGPoint,
    previousPreview: WorkspaceSidebarReorderPreview?,
    source: Workspace,
    shown: [Workspace],
    sourceIndex: Int,
) -> WorkspaceSidebarReorderPreview? {
    guard let hit = workspaceSidebarDropTarget(at: pointer),
          case .workspace(let targetName) = hit.kind,
          targetName != workspaceName,
          let target = Workspace.existing(byName: targetName),
          target.projectId == source.projectId,
          !source.isConfiguredPersistent, !target.isConfiguredPersistent
    else { return nil }
    let rect = hit.rect
    let placeAfter = workspaceSidebarReorderPlaceAfter(
        pointerY: pointer.y,
        targetCenterY: rect.center.y,
        previous: previousPreview?.targetWorkspaceName == targetName ? previousPreview : nil,
    )
    guard let targetIndex = shown.firstIndex(of: target) else { return nil }
    let landingIndex = placeAfter ? targetIndex + 1 : targetIndex
    if landingIndex == sourceIndex || landingIndex == sourceIndex + 1 { return nil }
    // Fixed slots: never preview a landing the model would refuse.
    if workspaceSidebarReorderLandingDisplacesPersistent(
        persistentFlags: shown.map(\.isConfiguredPersistent),
        sourceIndex: sourceIndex,
        landingIndex: landingIndex,
    ) { return nil }
    return WorkspaceSidebarReorderPreview(
        workspaceName: workspaceName, targetWorkspaceName: targetName, placeAfter: placeAfter,
        monitorScopeId: hit.monitorScopeId)
}

/// End-slot preview when the pointer is inside the panel but below every
/// card: dropping there lands after the last workspace (Finder-style),
/// instead of cancelling. No-op when the source is already last (or
/// second-last, which is also unchanged).
@MainActor
private func workspaceSidebarReorderBelowLastPreview(
    pointer: CGPoint,
    previousPreview: WorkspaceSidebarReorderPreview?,
    source: Workspace,
    shown: [Workspace],
    sourceIndex: Int,
) -> WorkspaceSidebarReorderPreview? {
    // Only when no workspace card is under the pointer: in split browse,
    // dropping project A's card over project B's card must not read as
    // "below A's last card" and commit to the end of A.
    if case .workspace = workspaceSidebarDropTarget(at: pointer)?.kind { return nil }
    guard let last = shown.last, last.name != source.name, !source.isConfiguredPersistent,
          !last.isConfiguredPersistent,
          let panel = WorkspaceSidebarPanel.panel(containing: pointer),
          // The last card's rect from this panel, not the first same-named
          // target published by any display.
          let rect = workspaceSidebarDropTargets.first(where: {
              guard $0.monitorScopeId == nil || $0.monitorScopeId == panel.monitorScopeId else { return false }
              if case .workspace(let name) = $0.kind { return name == last.name }
              return false
          })?.rect,
          workspaceSidebarReorderBelowLastPlaceAfter(
              pointerY: pointer.y, lastCenterY: rect.center.y, previous: previousPreview, lastName: last.name,
          )
    else { return nil }
    let landingIndex = shown.count
    if landingIndex == sourceIndex || landingIndex == sourceIndex + 1 { return nil }
    if workspaceSidebarReorderLandingDisplacesPersistent(
        persistentFlags: shown.map(\.isConfiguredPersistent),
        sourceIndex: sourceIndex,
        landingIndex: landingIndex,
    ) { return nil }
    return WorkspaceSidebarReorderPreview(
        workspaceName: source.name, targetWorkspaceName: last.name, placeAfter: true,
        monitorScopeId: panel.monitorScopeId)
}

/// Offset still to travel after drop commit: the pointer translation minus
/// the layout shift the card gains by landing in its new slot. Gliding this
/// residual (not the full translation) keeps the card visually continuous
/// across the commit. Pure so the landing math is testable.
func workspaceSidebarReorderReleaseResidual(translation: CGSize, landingDeltaHeight: CGFloat) -> CGSize {
    CGSize(width: translation.width, height: translation.height - landingDeltaHeight)
}

/// Drag-event coalescing: high-rate mice deliver far more moved events than
/// the display can render, and computing preview + publishing state for
/// every one backlogs the main thread (carried card trailing ~90pt at
/// 250Hz synthetic rate). Intermediate events collapse to the latest;
/// the first event of a drag publishes immediately, and drop handling
/// recomputes preview from the release pointer, so nothing is lost.
@MainActor
private var reorderPublishLastAt: CFTimeInterval = 0
@MainActor
private var reorderPublishPending: (name: String, pointer: CGPoint, translation: CGSize)?
@MainActor
private var reorderPublishScheduled = false
/// Bumped on every drag end/cancel. A coalesced publish scheduled before the
/// mouse-up carries the old generation and must not resurrect a ghost drag
/// after the state was cleared (or publish into the next drag).
@MainActor
private var reorderPublishGeneration = 0

@MainActor
func updateSidebarWorkspaceReorder(_ workspaceName: String, pointer: CGPoint, translation: CGSize = .zero) {
    let now = CACurrentMediaTime()
    let isNewDrag = TrayMenuModel.shared.workspaceSidebarReorderDrag?.workspaceName != workspaceName
    // 120Hz cap: half the publishes of the previous 240Hz cap, still at or
    // above the refresh rate of the displays this runs on.
    if !isNewDrag, now - reorderPublishLastAt < 1.0 / 120 {
        reorderPublishPending = (workspaceName, pointer, translation)
        if !reorderPublishScheduled {
            reorderPublishScheduled = true
            let generation = reorderPublishGeneration
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(8))
                // Stale generation: the drag ended/was cancelled (or a new one
                // began) while this slept. Touch nothing — the clearing path
                // already reset the flags, and a newer drag owns them now.
                guard generation == reorderPublishGeneration else { return }
                reorderPublishScheduled = false
                guard let pending = reorderPublishPending else { return }
                reorderPublishPending = nil
                publishSidebarWorkspaceReorder(pending.name, pointer: pending.pointer, translation: pending.translation)
            }
        }
        return
    }
    reorderPublishPending = nil
    reorderPublishLastAt = now
    publishSidebarWorkspaceReorder(workspaceName, pointer: pointer, translation: translation)
}

/// Preview memo by 4pt pointer bucket: hit-testing and shown-list derivation
/// (even cached) dwarf the publish itself at high event rates, and a 4pt
/// bucket is well inside the 5pt hysteresis band. Cleared on drop.
@MainActor
private var reorderPreviewMemo: (bucket: String, preview: WorkspaceSidebarReorderPreview?)?

@MainActor
private func previewForPublish(workspaceName: String, pointer: CGPoint) -> WorkspaceSidebarReorderPreview? {
    let bucket = "\(workspaceName)|\(Int(pointer.x / 4))|\(Int(pointer.y / 4))"
    if let memo = reorderPreviewMemo, memo.bucket == bucket {
        return memo.preview
    }
    let preview = workspaceSidebarReorderPreview(
        workspaceName,
        pointer: pointer,
        previousPreview: TrayMenuModel.shared.workspaceSidebarReorderPreview,
    )
    reorderPreviewMemo = (bucket: bucket, preview: preview)
    return preview
}

@MainActor
private func publishSidebarWorkspaceReorder(_ workspaceName: String, pointer: CGPoint, translation: CGSize = .zero) {
    reorderPublishLastAt = CACurrentMediaTime()
    // Direct manipulation: the carried card tracks the pointer 1:1. No tilt,
    // no velocity layer — every decorative motion was removed from the drag
    // path; only the monotonic release glide remains.
    // Scope to the panel under the pointer; outside every panel keep the
    // drag's last panel so the carried card does not vanish mid-transit.
    let previousDrag = TrayMenuModel.shared.workspaceSidebarReorderDrag
    let scopeId = WorkspaceSidebarPanel.panel(containing: pointer)?.monitorScopeId
        ?? (previousDrag?.workspaceName == workspaceName ? previousDrag?.monitorScopeId : nil)
    let dragState = WorkspaceSidebarReorderDragState(
        workspaceName: workspaceName,
        translation: translation,
        monitorScopeId: scopeId,
    )
    if previousDrag != dragState {
        TrayMenuModel.shared.workspaceSidebarReorderDrag = dragState
    }
    var preview = previewForPublish(workspaceName: workspaceName, pointer: pointer)
    preview?.translation = translation
    if let preview {
        if TrayMenuModel.shared.workspaceSidebarReorderPreview != preview {
            TrayMenuModel.shared.workspaceSidebarReorderPreview = preview
        }
    } else if TrayMenuModel.shared.workspaceSidebarReorderPreview != nil,
              pointerIsOverOwnCard(workspaceName, pointer: pointer)
                || !workspaceSidebarReorderPointerNearList(pointer, monitorScopeId: scopeId)
    {
        // Pointer left the list, or returned over the dragged card itself:
        // clear. In the inter-card gap (still near the list) keep the last
        // valid preview instead — clearing it made gap releases after
        // wiggling cancel despite a shown landing slot.
        TrayMenuModel.shared.workspaceSidebarReorderPreview = nil
    }
}

/// Whether a release point is near enough to the resting card list for the
/// settled-preview fallback to apply. The fallback exists for releases in
/// the vacated gap (inside the list); far outside it, the last previewed
/// slot is stale transit history and must not commit.
func workspaceSidebarReorderReleaseNearList(
    _ point: CGPoint,
    minX: CGFloat, minY: CGFloat, maxX: CGFloat, maxY: CGFloat,
    margin: CGFloat = 12,
) -> Bool {
    point.x >= minX - margin && point.x <= maxX + margin
        && point.y >= minY - margin && point.y <= maxY + margin
}

@MainActor
private func pointerIsOverOwnCard(_ workspaceName: String, pointer: CGPoint) -> Bool {
    if case .workspace(let name)? = workspaceSidebarDropTarget(at: pointer)?.kind {
        return name == workspaceName
    }
    return false
}

/// Whether the pointer is within margin of the resting workspace cards'
/// union — the zone where a shown landing slot remains believable. Scoped to
/// one panel's cards when a scope is given, so a release near another
/// display's list does not validate this drag's settled preview.
@MainActor
func workspaceSidebarReorderPointerNearList(_ pointer: CGPoint, monitorScopeId: String? = nil) -> Bool {
    let workspaceRects = workspaceSidebarDropTargets.compactMap { target -> Rect? in
        guard monitorScopeId == nil || target.monitorScopeId == nil || target.monitorScopeId == monitorScopeId else { return nil }
        if case .workspace = target.kind { return target.rect }
        return nil
    }
    guard !workspaceRects.isEmpty else { return false }
    return workspaceSidebarReorderReleaseNearList(
        pointer,
        minX: workspaceRects.map(\.minX).min()!,
        minY: workspaceRects.map(\.minY).min()!,
        maxX: workspaceRects.map(\.maxX).max()!,
        maxY: workspaceRects.map(\.maxY).max()!,
    )
}

/// The single drag-end clearing path: pending coalesced publish, preview memo,
/// shown-list cache and published drag/preview all go together, and the
/// generation bump strands any already-scheduled publish. Finish and global
/// cancellation both come through here so no ghost state survives either.
@MainActor
private func clearSidebarWorkspaceReorderState() {
    reorderPublishGeneration += 1
    reorderPublishPending = nil
    reorderPublishScheduled = false
    reorderPreviewMemo = nil
    reorderShownCache = nil
    TrayMenuModel.shared.workspaceSidebarReorderDrag = nil
    TrayMenuModel.shared.workspaceSidebarReorderPreview = nil
}

/// Cancel any reorder drag without committing (global mouse-up outside the
/// sidebar's own drag handling, display teardown). No-op when idle, so the
/// global mouse-up monitor can call it on every release.
@MainActor
func cancelSidebarWorkspaceReorder() {
    guard TrayMenuModel.shared.workspaceSidebarReorderDrag != nil
        || TrayMenuModel.shared.workspaceSidebarReorderPreview != nil
        || reorderPublishPending != nil
        || reorderPreviewMemo != nil
        || reorderShownCache != nil
    else { return }
    clearSidebarWorkspaceReorderState()
}

@MainActor
func finishSidebarWorkspaceReorder(_ workspaceName: String, pointer: CGPoint) {
    // Prefer the settled preview: at release the pointer may sit in the
    // vacated gap (no card under it) even though a landing slot was shown —
    // but only this drag's preview, near its own panel's list, and not when
    // the pointer came back over the dragged card (that cancels). Far
    // outside, cancel instead of committing a stale slot from mid-transit.
    let settledPreview = TrayMenuModel.shared.workspaceSidebarReorderPreview
    let dragScopeId = TrayMenuModel.shared.workspaceSidebarReorderDrag?.monitorScopeId
        ?? settledPreview?.monitorScopeId
    let fallback = workspaceSidebarReorderSettledPreview(
        settledPreview,
        workspaceName: workspaceName,
        pointerOverOwnCard: pointerIsOverOwnCard(workspaceName, pointer: pointer),
        nearList: workspaceSidebarReorderPointerNearList(pointer, monitorScopeId: dragScopeId),
    )
    let preview = workspaceSidebarReorderPreview(
        workspaceName,
        pointer: pointer,
        previousPreview: settledPreview,
    ) ?? fallback
    clearSidebarWorkspaceReorderState()
    guard let preview, preview.workspaceName == workspaceName,
          let source = Workspace.existing(byName: preview.workspaceName),
          let target = Workspace.existing(byName: preview.targetWorkspaceName),
          source.projectId == target.projectId,
          !source.isConfiguredPersistent, !target.isConfiguredPersistent
    else {
        // Say why the drop was refused instead of silently snapping back.
        if case .workspace(let targetName)? = workspaceSidebarDropTarget(at: pointer)?.kind,
           targetName != workspaceName,
           let source = Workspace.existing(byName: workspaceName),
           let target = Workspace.existing(byName: targetName) {
            if source.projectId != target.projectId {
                NoticePanel.shared.show(title: "Different project", body: "Workspaces stay in their project.", seconds: 2.5)
            } else if source.isConfiguredPersistent || target.isConfiguredPersistent
                || persistentWorkspaceBetween(source, target)
            {
                NoticePanel.shared.show(title: "Fixed slots", body: "Numbered workspaces keep their slots and cannot be reordered.", seconds: 2.5)
            }
        }
        return
    }
    // Displayed order, empty cards included — the same list the preview used.
    let shown = orderedWorkspaces(in: source.projectId)
    guard let sourceIndex = shown.firstIndex(of: source),
          let targetIndex = shown.firstIndex(of: target) else { return }
    let landingIndex = preview.placeAfter ? targetIndex + 1 : targetIndex
    guard !workspaceSidebarReorderLandingDisplacesPersistent(
        persistentFlags: shown.map(\.isConfiguredPersistent),
        sourceIndex: sourceIndex,
        landingIndex: landingIndex,
    ) else {
        NoticePanel.shared.show(title: "Fixed slots", body: "Numbered workspaces keep their slots and cannot be reordered.", seconds: 2.5)
        return
    }
    let before = preview.placeAfter ? shown.dropFirst(targetIndex + 1).first : target
    if moveWorkspaceInOrder(source, before: before) {
        scheduleRefreshSession(.menuBarButton)
    }
}

/// Whether a persistent workspace sits strictly between two displayed cards —
/// dropping across it would displace its fixed slot.
@MainActor
private func persistentWorkspaceBetween(_ source: Workspace, _ target: Workspace) -> Bool {
    let shown = orderedWorkspaces(in: source.projectId)
    guard let sourceIndex = shown.firstIndex(of: source),
          let targetIndex = shown.firstIndex(of: target), sourceIndex != targetIndex
    else { return false }
    let range = sourceIndex < targetIndex ? (sourceIndex + 1) ..< targetIndex : (targetIndex + 1) ..< sourceIndex
    return shown[range].contains(where: \.isConfiguredPersistent)
}
