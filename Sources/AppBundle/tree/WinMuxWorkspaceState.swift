import AppKit
import Common

@MainActor
struct MonitorViewport {
    let id: MonitorViewportId
    var activeWorkspaceId: WorkspaceId?
    var previousWorkspaceId: WorkspaceId?
    var lastActiveWorkspaceByProject: [WorkspaceProjectId: WorkspaceId] = [:]
    /// The physical display, recorded while connected; coordinates change with arrangement.
    var displayUUID: String? = nil
}

@MainActor
struct WinMuxWorkspaceState {
    var workspaceById: [WorkspaceId: Workspace] = [:] {
        didSet { sortedWorkspacesCache = nil }
    }
    /// Workspace.all is read dozens of times per refresh session and sorting by logical name
    /// segments isn't free. The sort key (nameLogicalSegments) is immutable per Workspace
    /// object — renames create new workspaces — so the order can only change when the registry
    /// dictionary itself changes.
    private var sortedWorkspacesCache: [Workspace]? = nil
    var workspaceIdByName: [String: WorkspaceId] = [:]

    mutating func sortedWorkspaces() -> [Workspace] {
        if let cached = sortedWorkspacesCache { return cached }
        let sorted = workspaceById.values.sorted()
        sortedWorkspacesCache = sorted
        return sorted
    }
    var projectsById: [WorkspaceProjectId: WorkspaceProject] = [
        workspaceProjectDefaultId: WorkspaceProject(id: workspaceProjectDefaultId, name: "Default", order: 0),
    ]
    var monitorViewportsById: [MonitorViewportId: MonitorViewport] = [:]
    /// Viewports of disconnected displays by display UUID, so a reconnected display shows its
    /// workspace again instead of a fallback.
    var disconnectedViewportsByDisplay: [String: MonitorViewport] = [:]

    private var nextWorkspaceCounter = 1
    private var nextProjectOrderCounter = 1

    mutating func nextWorkspaceId() -> WorkspaceId {
        while workspaceById[WorkspaceId("workspace-\(nextWorkspaceCounter)")] != nil {
            nextWorkspaceCounter += 1
        }
        defer { nextWorkspaceCounter += 1 }
        return WorkspaceId("workspace-\(nextWorkspaceCounter)")
    }

    /// Projects were removed as a user-facing concept (ADR-018). One implicit
    /// container remains internally to hold the flat workspace order; any
    /// other project id arriving from frozen state or legacy config is
    /// folded into it and never registered.
    mutating func registerProject(_ project: WorkspaceProject) {
        guard project.id == workspaceProjectDefaultId else { return }
        projectsById[project.id] = project
        nextProjectOrderCounter = max(nextProjectOrderCounter, project.order + 1)
    }


    func workspace(named name: String) -> Workspace? {
        workspaceIdByName[name].flatMap { workspaceById[$0] }
    }

    mutating func registerWorkspace(_ workspace: Workspace) {
        workspaceById[workspace.id] = workspace
        workspaceIdByName[workspace.name] = workspace.id
        ensureProjectExists(workspace.projectId)
        insertWorkspace(workspace.id, intoProject: workspace.projectId)
    }

    mutating func removeWorkspace(_ workspace: Workspace) -> MonitorViewportId? {
        workspaceById.removeValue(forKey: workspace.id)
        workspaceIdByName.removeValue(forKey: workspace.name)
        removeWorkspaceFromProjectIndexes(workspace.id)

        var removedViewport: MonitorViewportId?
        for (viewportId, viewport) in monitorViewportsById {
            var viewport = viewport
            if viewport.activeWorkspaceId == workspace.id {
                viewport.activeWorkspaceId = nil
                removedViewport = viewportId
            }
            if viewport.previousWorkspaceId == workspace.id {
                viewport.previousWorkspaceId = nil
            }
            viewport.lastActiveWorkspaceByProject = viewport.lastActiveWorkspaceByProject.filter { _, id in
                id != workspace.id
            }
            monitorViewportsById[viewportId] = viewport
        }
        return removedViewport
    }

    mutating func ensureProjectExists(_ projectId: WorkspaceProjectId) {
        // Only the implicit container exists; other ids fold into it.
        if projectsById[workspaceProjectDefaultId] == nil {
            registerProject(WorkspaceProject(id: workspaceProjectDefaultId, name: "Default", order: 0))
        }
    }

    mutating func ensureMonitorViewportExists(_ viewportId: MonitorViewportId) {
        if monitorViewportsById[viewportId] == nil {
            monitorViewportsById[viewportId] = MonitorViewport(id: viewportId)
        }
    }

    mutating func visibleWorkspace(for monitor: Monitor) -> Workspace? {
        let viewportId = MonitorViewportId(monitor)
        ensureMonitorViewportExists(viewportId)
        return monitorViewportsById[viewportId]?.activeWorkspaceId.flatMap { workspaceById[$0] }
    }

    func isWorkspaceActive(_ workspaceId: WorkspaceId, outside viewportId: MonitorViewportId) -> Bool {
        monitorViewportsById.contains { otherViewportId, viewport in
            otherViewportId != viewportId && viewport.activeWorkspaceId == workspaceId
        }
    }

    mutating func setActiveWorkspace(_ workspace: Workspace, on viewportId: MonitorViewportId, diagnosticContext: String? = nil) -> Bool {
        ensureMonitorViewportExists(viewportId)
        ensureProjectExists(workspace.projectId)

        var viewport = monitorViewportsById[viewportId] ?? MonitorViewport(id: viewportId)
        if viewport.activeWorkspaceId != workspace.id {
            viewport.activeWorkspaceId.flatMap { workspaceById[$0] }?.preferredMonitorPoint = viewportId.topLeftCorner
            viewport.previousWorkspaceId = viewport.activeWorkspaceId
        }
        runtime.events.record(.workspaceActivated, source: .model, generation: runtime.refresh.activeScheduledRefreshGeneration, workspaceID: workspace.id, viewport: viewportId,
                              reason: diagnosticContext)
        workspace.preferredMonitorPoint = viewportId.topLeftCorner
        viewport.activeWorkspaceId = workspace.id
        viewport.lastActiveWorkspaceByProject[workspace.projectId] = workspace.id
        monitorViewportsById[viewportId] = viewport
        return true
    }

    mutating func assignWorkspace(_ workspace: Workspace, to projectId: WorkspaceProjectId) {
        // Legacy/frozen project ids fold into the single implicit container.
        ensureProjectExists(workspaceProjectDefaultId)
        removeWorkspaceFromProjectIndexes(workspace.id)
        workspace.projectId = workspaceProjectDefaultId
        insertWorkspace(workspace.id, intoProject: workspaceProjectDefaultId)
    }

    mutating func pruneProjectWorkspaceIndexes() {
        ensureProjectExists(workspaceProjectDefaultId)
        // Fold any non-default project (frozen state, legacy config, direct
        // test setup) into the flat list: the implicit container's order
        // first, then each folded project's order, preserving relative
        // workspace order and names. No workspace or window is dropped.
        let foldedProjects = projectsById.values
            .filter { $0.id != workspaceProjectDefaultId }
            .sorted { ($0.order, $0.id.rawValue) < ($1.order, $1.id.rawValue) }
        if !foldedProjects.isEmpty || workspaceById.values.contains(where: { $0.projectId != workspaceProjectDefaultId }) {
            var foldedOrder = projectsById[workspaceProjectDefaultId]?.workspaceOrder ?? []
            for project in foldedProjects {
                for workspaceId in project.workspaceOrder where !foldedOrder.contains(workspaceId) {
                    foldedOrder.append(workspaceId)
                }
            }
            for workspace in workspaceById.values where workspace.projectId != workspaceProjectDefaultId {
                workspace.projectId = workspaceProjectDefaultId
                if !foldedOrder.contains(workspace.id) { foldedOrder.append(workspace.id) }
            }
            projectsById = [workspaceProjectDefaultId: WorkspaceProject(
                id: workspaceProjectDefaultId, name: "Default", order: 0, workspaceOrder: foldedOrder,
            )]
        }
        for (viewportId, viewport) in monitorViewportsById {
            var viewport = viewport
            if viewport.activeWorkspaceId.flatMap({ workspaceById[$0] }) == nil {
                viewport.activeWorkspaceId = nil
            }
            if viewport.previousWorkspaceId.flatMap({ workspaceById[$0] }) == nil {
                viewport.previousWorkspaceId = nil
            }
            viewport.lastActiveWorkspaceByProject = viewport.lastActiveWorkspaceByProject.filter { _, workspaceId in
                workspaceById[workspaceId] != nil
            }
            monitorViewportsById[viewportId] = viewport
        }

        let orderedWorkspaces = sortedWorkspaces()
        for (projectId, project) in projectsById {
            var project = project
            var seen: Set<WorkspaceId> = []
            project.workspaceOrder = project.workspaceOrder.filter { workspaceId in
                guard let workspace = workspaceById[workspaceId],
                      workspace.projectId == projectId,
                      !seen.contains(workspaceId)
                else {
                    return false
                }
                seen.insert(workspaceId)
                return true
            }
            for workspace in orderedWorkspaces where workspace.projectId == projectId && !seen.contains(workspace.id) {
                project.workspaceOrder.append(workspace.id)
                seen.insert(workspace.id)
            }
            projectsById[projectId] = project
        }
    }

    /// Puts `leading` first in the project's order; workspaces it leaves out keep their relative order after it.
    mutating func reorderProjectWorkspaces(_ projectId: WorkspaceProjectId, leading: [WorkspaceId]) {
        // A folded project's saved order appends after the existing flat
        // order instead of replacing it (see frozen-state restore).
        if projectId != workspaceProjectDefaultId {
            guard var project = projectsById[workspaceProjectDefaultId] else { return }
            for workspaceId in leading where !project.workspaceOrder.contains(workspaceId) {
                project.workspaceOrder.append(workspaceId)
            }
            projectsById[workspaceProjectDefaultId] = project
            return
        }
        guard var project = projectsById[projectId] else { return }
        let leadingSet = Set(leading)
        let newOrder = leading.filter { project.workspaceOrder.contains($0) }
            + project.workspaceOrder.filter { !leadingSet.contains($0) }
        project.workspaceOrder = newOrder
        projectsById[projectId] = project
    }

    private mutating func insertWorkspace(_ workspaceId: WorkspaceId, intoProject projectId: WorkspaceProjectId) {
        var project = projectsById[projectId].orDie()
        if !project.workspaceOrder.contains(workspaceId) {
            project.workspaceOrder.append(workspaceId)
        }
        projectsById[projectId] = project
    }

    private mutating func removeWorkspaceFromProjectIndexes(_ workspaceId: WorkspaceId) {
        for (projectId, project) in projectsById {
            var project = project
            project.workspaceOrder = project.workspaceOrder.filter { $0 != workspaceId }
            projectsById[projectId] = project
        }
    }
}
