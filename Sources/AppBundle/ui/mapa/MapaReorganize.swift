import AppKit
import Foundation

// MARK: - Pure drop/reorder geometry (schematic miniature, no pixels)

/// Where a dragged window would land: a card, optionally a window tile
/// inside it and the intent zone within that tile (the same zones real
/// window drags use, scaled to the miniature).
struct MapaDropTarget: Equatable {
    let cardId: String
    let tileId: UInt32?
    let zone: WindowDropZone?

    var label: String {
        switch zone {
            case .left: "Split left"
            case .right: "Split right"
            case .top: "Split above"
            case .bottom: "Split below"
            case .middle: "Swap"
            case .tab: "Join as tab"
            case nil: "Move here"
        }
    }
}

func mapaIntentZone(at point: CGPoint, in tileFrame: CGRect) -> WindowDropZone? {
    let rect = Rect(topLeftX: tileFrame.minX, topLeftY: tileFrame.minY,
                    width: tileFrame.width, height: tileFrame.height)
    return WindowIntentZoneBuilder.zone(at: point, in: rect)
}

/// The intent-zone rectangle inside a tile frame, for the drop preview.
func mapaIntentZoneFrame(_ zone: WindowDropZone, in tileFrame: CGRect) -> CGRect? {
    let rect = Rect(topLeftX: tileFrame.minX, topLeftY: tileFrame.minY,
                    width: tileFrame.width, height: tileFrame.height)
    guard let found = WindowIntentZoneBuilder.zones(in: rect).first(where: { $0.zone == zone }) else { return nil }
    return CGRect(x: found.frame.minX, y: found.frame.minY,
                  width: found.frame.width, height: found.frame.height)
}

func mapaDropTarget(at point: CGPoint,
                    cardFrames: [(id: String, frame: CGRect)],
                    tileFrames: [(id: UInt32, cardId: String, frame: CGRect)]) -> MapaDropTarget? {
    guard let card = cardFrames.first(where: { $0.frame.contains(point) }) else { return nil }
    if let tile = tileFrames.first(where: { $0.cardId == card.id && $0.frame.contains(point) }) {
        return MapaDropTarget(cardId: card.id, tileId: tile.id,
                              zone: mapaIntentZone(at: point, in: tile.frame))
    }
    return MapaDropTarget(cardId: card.id, tileId: nil, zone: nil)
}

/// Where a dragged window would land overall: an existing card (with its
/// intent zone), or the dashed "+" ghost card, which creates a brand-new
/// workspace holding the dragged window.
enum MapaWindowDropDestination: Equatable {
    case workspace(MapaDropTarget)
    case newWorkspace
}

func mapaWindowDropDestination(at point: CGPoint,
                               cardFrames: [(id: String, frame: CGRect)],
                               tileFrames: [(id: UInt32, cardId: String, frame: CGRect)],
                               newWorkspaceFrame: CGRect?) -> MapaWindowDropDestination? {
    if let newWorkspaceFrame, newWorkspaceFrame.contains(point) {
        return .newWorkspace
    }
    return mapaDropTarget(at: point, cardFrames: cardFrames, tileFrames: tileFrames)
        .map(MapaWindowDropDestination.workspace)
}

/// Keyboard equivalent of dropping on "+": Option+Right past the last
/// card, or Option+Down from the last row (the ghost card sits below the
/// grid), creates a new workspace for the Tab-selected window. Other
/// clamped Option+arrows stay no-ops, as before.
func mapaOptionArrowCreatesWorkspace(current: Int, dx: Int, dy: Int, count: Int, columns: Int) -> Bool {
    guard count > 0, current >= 0, current < count else { return false }
    if dx == 1, dy == 0 { return current == count - 1 }
    if dx == 0, dy == 1 { return current + max(1, columns) >= count }
    return false
}

/// Reorder landing for a dragged card: the card under the pointer and
/// whether the dragged card lands after it (past its horizontal middle).
func mapaReorderTarget(at point: CGPoint,
                       cardFrames: [(id: String, frame: CGRect)],
                       draggingId: String) -> (targetId: String, placeAfter: Bool)? {
    let candidates = cardFrames.filter { $0.id != draggingId }
    guard let hit = candidates.first(where: { $0.frame.contains(point) }) else {
        // Past the last card (below/right of everything): land at the end.
        guard let last = candidates.last,
              point.y > last.frame.maxY || (point.y >= last.frame.minY && point.x > last.frame.maxX)
        else { return nil }
        return (last.id, true)
    }
    return (hit.id, point.x > hit.frame.midX)
}

/// Session undo: last-in-first-out, capped, cleared when the Mapa closes.
struct MapaUndoStack<Element> {
    private(set) var entries: [Element] = []
    let capacity: Int

    init(capacity: Int = 50) { self.capacity = capacity }

    var isEmpty: Bool { entries.isEmpty }
    var last: Element? { entries.last }

    mutating func push(_ entry: Element) {
        entries.append(entry)
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    mutating func pop() -> Element? { entries.popLast() }
    mutating func clear() { entries.removeAll() }
}

// MARK: - Panel reorganize actions

struct MapaUndoEntry {
    let description: String
    /// Runs inside a light session; true when the undo landed.
    let undo: @MainActor () -> Bool
}

extension MapaPanel {
    /// Runs a reorganize mutation in a light session, records its inverse
    /// for Cmd+Z, then reloads the cards keeping the selection in place.
    func performMapaMutation(description: String,
                             selectCardId: String? = nil,
                             onReloaded: @escaping @MainActor () -> Void = {},
                             mutation: @escaping @MainActor () -> MapaUndoEntry?) {
        guard let token: RunSessionGuard = .isServerEnabled else {
            model.statusMessage = "AbacaMux is paused; reorganize is unavailable."
            return
        }
        let selectedBefore = selectCardId ?? model.selectedCard?.id
        Task { @MainActor in
            var undoEntry: MapaUndoEntry?
            var failure: String?
            do {
                try await runLightSession(.menuBarButton, token) {
                    undoEntry = mutation()
                }
            } catch {
                failure = error.localizedDescription
            }
            if let undoEntry {
                undoStack.push(undoEntry)
                model.undoDescription = undoEntry.description
                model.statusMessage = description
            } else if let failure {
                model.statusMessage = failure
            }
            await reloadCards(selecting: selectedBefore)
            onReloaded()
        }
    }

    func reloadCards(selecting cardId: String?) async {
        guard isMapaActive else { return }
        model.monitors = buildMapaMonitors()
        let cards = await loadCardsForReload()
        guard isMapaActive else { return }
        let tileBefore = model.selectedTileId
        model.cards = cards
        if let cardId, let index = model.filteredCards.firstIndex(where: { $0.id == cardId }) {
            model.selection = index
        } else {
            model.selection = min(model.selection, max(0, model.filteredCards.count - 1))
        }
        if let tileBefore, model.selectedCard?.tiles.contains(where: { $0.id == tileBefore }) == true {
            model.selectedTileId = tileBefore
        } else if model.selectedCard?.tiles.contains(where: { $0.id == tileBefore }) != true {
            model.selectedTileId = nil
        }
    }

    func undoLastMapaAction() {
        guard let entry = undoStack.pop() else {
            model.statusMessage = "Nothing to undo in this Mapa session."
            return
        }
        model.undoDescription = undoStack.last?.description
        guard let token: RunSessionGuard = .isServerEnabled else { return }
        let selectedBefore = model.selectedCard?.id
        Task { @MainActor in
            var landed = false
            try? await runLightSession(.menuBarButton, token) {
                landed = entry.undo()
            }
            model.statusMessage = landed ? "Undid: \(entry.description)" : "Could not undo: \(entry.description)"
            await reloadCards(selecting: selectedBefore)
        }
    }

    /// Drag/keyboard window move. A zone on a target tile splits, swaps or
    /// tab-joins there; no zone appends to the workspace. Tab-group tiles
    /// carry their whole group; floating windows stay floating.
    func moveMapaWindow(windowId: UInt32, tabCount: Int, to target: MapaDropTarget) {
        performMapaMutation(description: "Moved window to \(target.cardId)", selectCardId: target.cardId) {
            guard let sourceWindow = Window.get(byId: windowId),
                  let targetWorkspace = Workspace.existing(byName: target.cardId)
            else { return nil }
            let subject: WindowDragSubject = tabCount > 1 ? .group : .window
            let sourceNode = dragSubjectNode(for: sourceWindow, subject: subject)
            let sourceWorkspaceName = sourceNode.nodeWorkspace?.name
            let originalParent = sourceNode.parent
            let originalIndex = sourceNode.ownIndex ?? INDEX_BIND_LAST
            guard sourceWorkspaceName != nil else { return nil }
            syncClosedWindowsCacheToCurrentWorld()
            suppressPostDragAxObserverEvents(for: sourceNode.allLeafWindowsRecursive.map(\.windowId))
            let applied: Bool
            if sourceWindow.isFloating || target.tileId == nil || target.zone == nil {
                applySidebarWorkspaceMove(sourceNode: sourceNode, sourceWindow: sourceWindow,
                                          targetWorkspace: targetWorkspace)
                applied = true
            } else if let tileId = target.tileId, let targetWindow = Window.get(byId: tileId),
                      targetWindow !== sourceWindow {
                applied = switch target.zone {
                    case .left, .right, .top, .bottom:
                        target.zone?.stackSplitPosition.map {
                            applyWindowStackSplitDragIntent(sourceWindow: sourceWindow, sourceSubject: subject,
                                                            targetWindow: targetWindow, position: $0)
                        } ?? false
                    case .middle:
                        applyWindowSwapDragIntent(sourceWindow: sourceWindow, sourceSubject: subject,
                                                  targetWindow: targetWindow)
                    case .tab:
                        subject == .window
                            ? { createOrAppendWindowTabStack(sourceWindow: sourceWindow, onto: targetWindow); return true }()
                            : false
                    case nil:
                        false
                }
            } else {
                applied = false
            }
            guard applied else { return nil }
            return MapaUndoEntry(description: "move window back to \(sourceWorkspaceName ?? "its workspace")") {
                guard let window = Window.get(byId: windowId) else { return false }
                let node = dragSubjectNode(for: window, subject: subject)
                syncClosedWindowsCacheToCurrentWorld()
                suppressPostDragAxObserverEvents(for: node.allLeafWindowsRecursive.map(\.windowId))
                if let originalParent, originalParent.nodeWorkspace != nil {
                    node.bind(to: originalParent, adaptiveWeight: WEIGHT_AUTO, index: originalIndex)
                } else if let sourceWorkspaceName, let workspace = Workspace.existing(byName: sourceWorkspaceName) {
                    applySidebarWorkspaceMove(sourceNode: node, sourceWindow: window, targetWorkspace: workspace)
                } else {
                    return false
                }
                return true
            }
        }
    }

    func reorderMapaWorkspace(cardId: String, before targetCardId: String?) {
        performMapaMutation(description: "Reordered \(cardId)", selectCardId: cardId) {
            guard let workspace = Workspace.existing(byName: cardId) else { return nil }
            let orderBefore = orderedWorkspacesForPresentation().map(\.name)
            guard let indexBefore = orderBefore.firstIndex(of: cardId) else { return nil }
            let neighborBefore: String? = orderBefore.indices.contains(indexBefore + 1) ? orderBefore[indexBefore + 1] : nil
            let target = targetCardId.flatMap { Workspace.existing(byName: $0) }
            guard moveWorkspaceInOrder(workspace, before: target) else { return nil }
            return MapaUndoEntry(description: "reorder \(cardId) back") {
                guard let workspace = Workspace.existing(byName: cardId) else { return false }
                let neighbor = neighborBefore.flatMap { Workspace.existing(byName: $0) }
                return moveWorkspaceInOrder(workspace, before: neighbor)
            }
        }
    }

    func reorderMapaWorkspace(cardId: String, by offset: Int) {
        performMapaMutation(description: "Reordered \(cardId)", selectCardId: cardId) {
            guard let workspace = Workspace.existing(byName: cardId),
                  moveWorkspaceInOrder(workspace, by: offset)
            else { return nil }
            return MapaUndoEntry(description: "reorder \(cardId) back") {
                guard let workspace = Workspace.existing(byName: cardId) else { return false }
                return moveWorkspaceInOrder(workspace, by: -offset)
            }
        }
    }

    /// Drop on "+" / Option+arrow past the last card: create a brand-new
    /// workspace and move the window (or its whole tab group) into it.
    /// The ghost card is global, below every monitor group, so the new
    /// space inherits the dragged window's project and monitor — the
    /// window never jumps displays. Selection lands on the new card with
    /// the moved window Tab-selected.
    func moveMapaWindowToNewWorkspace(windowId: UInt32, tabCount: Int) {
        var createdName: String?
        performMapaMutation(description: "Moved window to new workspace", onReloaded: { [weak self] in
            guard let self, let createdName else { return }
            Task { @MainActor in
                await self.reloadCards(selecting: createdName)
                if self.model.selectedCard?.id == createdName {
                    self.model.selectedTileId = windowId
                }
            }
        }) {
            guard let sourceWindow = Window.get(byId: windowId),
                  let move = mapaMoveWindowToNewWorkspace(sourceWindow: sourceWindow, tabCount: tabCount)
            else { return nil }
            createdName = move.workspaceName
            return move.undoEntry
        }
    }

    func createMapaWorkspace() {
        let existingIds = Set(model.cards.map(\.id))
        var createdName: String?
        performMapaMutation(description: "Created workspace", onReloaded: { [weak self] in
            // Select and rename the new space right away.
            guard let self, let createdName else { return }
            Task { @MainActor in
                await self.reloadCards(selecting: createdName)
                if let card = self.model.selectedCard, card.id == createdName {
                    self.beginRename(card)
                }
            }
        }) {
            let workspace = getOrCreateAdjacentBlankWorkspace(
                projectId: workspaceProjectDefaultId,
                monitor: focus.workspace.workspaceMonitor)
            let name = workspace.name
            createdName = name
            let wasExisting = existingIds.contains(name)
            guard !wasExisting else { return nil }
            return MapaUndoEntry(description: "remove created workspace \(name)") {
                guard let workspace = Workspace.existing(byName: name),
                      workspace.allLeafWindowsRecursive.isEmpty
                else { return false }
                try? deleteWorkspace(workspace)
                return Workspace.existing(byName: name) == nil
            }
        }
    }

    /// Empty spaces close at once; with windows, the first call arms the
    /// confirmation (windows move to the neighboring workspace, as in the
    /// old sidebar delete) and the second call closes.
    func closeMapaWorkspace(cardId: String) {
        guard let card = model.cards.first(where: { $0.id == cardId }) else { return }
        if !card.tiles.isEmpty, model.confirmCloseCardId != cardId {
            model.confirmCloseCardId = cardId
            model.statusMessage = "Close \(card.displayName)? Its \(card.tiles.count) window(s) move to the neighboring workspace. Press ⌘⌫ or Enter to confirm, Esc to cancel."
            return
        }
        model.confirmCloseCardId = nil
        let windowIds = card.tiles.map(\.id)
        let label = config.workspaceSidebar.workspaceLabels[cardId]
        let order = model.cards.map(\.id)
        let neighbor: String? = order.firstIndex(of: cardId).flatMap { index in
            order.indices.contains(index + 1) ? order[index + 1] : nil
        }
        performMapaMutation(description: "Closed \(card.displayName)") {
            guard Workspace.existing(byName: cardId) != nil else { return nil }
            do {
                try deleteWorkspaceForSidebar(workspaceName: cardId)
            } catch {
                return nil
            }
            return MapaUndoEntry(description: "reopen \(card.displayName)") {
                let workspace = Workspace.get(byName: cardId)
                workspace.assignProject(workspaceProjectDefaultId)
                workspace.seedMonitorIfNeeded(focus.workspace.workspaceMonitor)
                for windowId in windowIds {
                    guard let window = Window.get(byId: windowId) else { continue }
                    let node = dragSubjectNode(for: window, subject: .window)
                    applySidebarWorkspaceMove(sourceNode: node, sourceWindow: window, targetWorkspace: workspace)
                }
                if let label {
                    try? renameWorkspaceForSidebar(workspaceName: cardId, displayName: label)
                }
                if let neighbor, let target = Workspace.existing(byName: neighbor) {
                    _ = moveWorkspaceInOrder(workspace, before: target)
                }
                return true
            }
        }
    }

    /// Explicit display choice: show the workspace on the chosen
    /// display. This is the one Mapa action that relocates a workspace
    /// between displays, and only ever on the user's say-so (display
    /// menu, drag onto a display group, Cmd+Option+arrows) — ordinary
    /// selection keeps ownership. Single display / already there /
    /// force-assigned elsewhere are graceful no-ops with a status line,
    /// never a silent move. Cmd+Z returns it.
    func assignMapaWorkspace(cardId: String, monitorKey: String) {
        let displayName = model.cards.first(where: { $0.id == cardId })?.displayName ?? cardId
        guard let target = sortedMonitors.first(where: { mapaMonitorKey($0) == monitorKey }) else {
            model.statusMessage = "That display is no longer connected."
            return
        }
        performMapaMutation(description: "Showing \(displayName) on \(target.name)",
                            selectCardId: cardId) { [weak self] in
            guard let workspace = Workspace.existing(byName: cardId) else { return nil }
            switch mapaShowWorkspaceOnMonitor(workspace, target: target) {
                case .assigned(let entry):
                    return entry
                case .alreadyThere:
                    self?.model.statusMessage = "\(displayName) is already on \(target.name)."
                    return nil
                case .refusedForceAssigned(let assignedName):
                    self?.model.statusMessage = "\(displayName) is assigned to \(assignedName) in Settings, so it stays there."
                    return nil
                case .unavailable:
                    self?.model.statusMessage = "Could not show \(displayName) on \(target.name)."
                    return nil
            }
        }
    }

    func renameMapaWorkspace(cardId: String, displayName: String) {
        let previousLabel = config.workspaceSidebar.workspaceLabels[cardId]
        let previousDisplay = model.cards.first(where: { $0.id == cardId })?.displayName ?? cardId
        performMapaMutation(description: "Renamed to \(displayName)", selectCardId: cardId) {
            do {
                try renameWorkspaceForSidebar(workspaceName: cardId, displayName: displayName)
            } catch {
                return nil
            }
            return MapaUndoEntry(description: "rename back to \(previousDisplay)") {
                if let previousLabel {
                    try? renameWorkspaceForSidebar(workspaceName: cardId, displayName: previousLabel)
                } else {
                    try? resetWorkspaceSidebarName(workspaceName: cardId)
                }
                return true
            }
        }
    }
}

// MARK: - Move to a brand-new workspace (drop on "+", Option+arrow past the end)

struct MapaNewWorkspaceMove {
    let workspaceName: String
    let undoEntry: MapaUndoEntry
}

/// Creates a genuinely new workspace — never the retained empty slot, so
/// dropping on "+" cannot land in a space that already had a card — on
/// the source window's monitor and project, and moves the window (or its
/// whole tab group; floating windows stay floating) into it. Undo moves
/// the window back to its original parent/workspace and removes the
/// created workspace, but only once it is empty again: if other windows
/// joined it in the meantime it stays, rather than evicting them.
@MainActor
func mapaMoveWindowToNewWorkspace(sourceWindow: Window, tabCount: Int) -> MapaNewWorkspaceMove? {
    let subject: WindowDragSubject = tabCount > 1 ? .group : .window
    let sourceNode = dragSubjectNode(for: sourceWindow, subject: subject)
    guard let sourceWorkspace = sourceNode.nodeWorkspace else { return nil }
    let sourceWorkspaceName = sourceWorkspace.name
    let originalParent = sourceNode.parent
    let originalIndex = sourceNode.ownIndex ?? INDEX_BIND_LAST
    let windowId = sourceWindow.windowId
    syncClosedWindowsCacheToCurrentWorld()
    suppressPostDragAxObserverEvents(for: sourceNode.allLeafWindowsRecursive.map(\.windowId))
    let workspace = createBlankWorkspace(projectId: sourceWorkspace.projectId,
                                         monitor: sourceWorkspace.workspaceMonitor)
    let createdName = workspace.name
    applySidebarWorkspaceMove(sourceNode: sourceNode, sourceWindow: sourceWindow,
                              targetWorkspace: workspace)
    guard sourceNode.nodeWorkspace === workspace else { return nil }
    let undoEntry = MapaUndoEntry(
        description: "move window back to \(sourceWorkspaceName) and remove new workspace \(workspaceDisplayName(createdName))",
    ) {
        guard let window = Window.get(byId: windowId) else { return false }
        let node = dragSubjectNode(for: window, subject: subject)
        // Resolve the way back before touching anything: if the original
        // home is gone, leave the window in the created workspace.
        let originalHome: NonLeafTreeNodeObject? = if let originalParent, originalParent.nodeWorkspace != nil {
            originalParent
        } else {
            nil
        }
        let fallbackWorkspace = originalHome == nil
            ? Workspace.existing(byName: sourceWorkspaceName)
            : nil
        guard originalHome != nil || fallbackWorkspace != nil else { return false }
        syncClosedWindowsCacheToCurrentWorld()
        suppressPostDragAxObserverEvents(for: node.allLeafWindowsRecursive.map(\.windowId))
        if let originalHome {
            node.bind(to: originalHome, adaptiveWeight: WEIGHT_AUTO, index: originalIndex)
        } else if let fallbackWorkspace {
            applySidebarWorkspaceMove(sourceNode: node, sourceWindow: window, targetWorkspace: fallbackWorkspace)
        }
        if let created = Workspace.existing(byName: createdName),
           created.allLeafWindowsRecursive.isEmpty {
            try? deleteWorkspace(created)
        }
        return node.nodeWorkspace?.name == sourceWorkspaceName
    }
    return MapaNewWorkspaceMove(workspaceName: createdName, undoEntry: undoEntry)
}

// MARK: - Explicit show-on-display

enum MapaShowOnMonitorOutcome {
    case assigned(MapaUndoEntry)
    case alreadyThere
    /// Configuration pins the workspace to another display; refused
    /// without changes, as everywhere else.
    case refusedForceAssigned(String)
    case unavailable
}

/// Shows `workspace` on `target` — the explicit-move primitive the
/// sidebar's Move to Display and the move-workspace-to-monitor command
/// already use, so the source display keeps a workspace and the
/// displaced one becomes an ordinary hidden space. Undo restores the
/// exact prior arrangement: a visible workspace returns to its display
/// and the displaced one shows again; a hidden workspace hides again
/// (the displaced one returns) with its preferred display restored.
@MainActor
func mapaShowWorkspaceOnMonitor(_ workspace: Workspace, target: Monitor) -> MapaShowOnMonitorOutcome {
    let targetPoint = target.rect.topLeftCorner
    if workspace.visibleMonitor?.rect.topLeftCorner == targetPoint {
        return .alreadyThere
    }
    if isAssignedElsewhere(workspace.name, than: target) {
        return .refusedForceAssigned(workspace.forceAssignedMonitor?.name ?? "another display")
    }
    let workspaceName = workspace.name
    let wasVisible = workspace.isVisible
    let sourcePoint = workspace.workspaceMonitor.rect.topLeftCorner
    let preferredPointBefore = workspace.preferredMonitorPoint
    let displacedName = Workspace.all.first {
        $0 !== workspace && $0.visibleMonitor?.rect.topLeftCorner == targetPoint
    }?.name
    guard activateWorkspaceOnMonitorPreservingSourceViewport(workspace, targetMonitor: target) else {
        return .unavailable
    }
    let entry = MapaUndoEntry(description: "show \(workspaceDisplayName(workspaceName)) back") {
        guard let workspace = Workspace.existing(byName: workspaceName),
              let target = sortedMonitors.first(where: { $0.rect.topLeftCorner == targetPoint })
        else { return false }
        let displaced = displacedName.flatMap { Workspace.existing(byName: $0) }
        if wasVisible {
            guard let source = sortedMonitors.first(where: { $0.rect.topLeftCorner == sourcePoint }),
                  activateWorkspaceOnMonitorPreservingSourceViewport(workspace, targetMonitor: source)
            else { return false }
            if let displaced, !displaced.isVisible {
                _ = activateWorkspaceOnMonitorPreservingSourceViewport(displaced, targetMonitor: target)
            }
            return workspace.visibleMonitor?.rect.topLeftCorner == sourcePoint
        }
        if let displaced {
            _ = activateWorkspaceOnMonitorPreservingSourceViewport(displaced, targetMonitor: target)
        }
        // Reconciliation may have reset the preference while it hid;
        // restore the exact prior one last.
        workspace.preferredMonitorPoint = preferredPointBefore
        return !workspace.isVisible
    }
    return .assigned(entry)
}
