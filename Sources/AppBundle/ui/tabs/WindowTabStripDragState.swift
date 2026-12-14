@MainActor
func shouldDeferWindowTabStripGroupDragToDetachedTabDrag() -> Bool {
    getCurrentMouseManipulationKind() == .move &&
        getCurrentMouseDragSubject() == .window &&
        getCurrentMouseTabDetachOrigin() == .tabStrip
}

func isWindowTabStripDragInProgress(
    kind: MouseManipulationKind,
    subject: WindowDragSubject,
    detachOrigin: TabDetachOrigin,
) -> Bool {
    guard kind == .move else { return false }
    return detachOrigin == .tabStrip || subject == .group
}

@MainActor
func isWindowTabStripDragInProgress() -> Bool {
    isWindowTabStripDragInProgress(
        kind: getCurrentMouseManipulationKind(),
        subject: getCurrentMouseDragSubject(),
        detachOrigin: getCurrentMouseTabDetachOrigin(),
    )
}

func shouldShowCompositedGroupMovePreview(
    subject: WindowDragSubject,
    detachOrigin: TabDetachOrigin = .window,
) -> Bool {
    subject == .group && detachOrigin != .tabStrip
}

func shouldShowCompositedGroupMovePreview(session: WindowMouseInteractionDriver.MoveSession) -> Bool {
    shouldShowCompositedGroupMovePreview(
        subject: session.subject,
        detachOrigin: session.detachOrigin,
    )
}

@MainActor
func shouldHandleWindowTabStripGroupDragEnd() -> Bool {
    !shouldDeferWindowTabStripGroupDragToDetachedTabDrag()
}
