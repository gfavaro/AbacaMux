import Foundation

let sidebarDraftWorkspacePrefix = "__sidebar_draft_workspace_"
let workspaceProjectDefaultId = WorkspaceProjectId.defaultProject

/// The single implicit container holding the flat workspace order.
/// Projects are no longer a user-facing concept (ADR-018); this type
/// remains so ordering/restore plumbing keeps one registry.
struct WorkspaceProject: Hashable, Identifiable {
    let id: WorkspaceProjectId
    let name: String
    let order: Int
    var workspaceOrder: [WorkspaceId] = []
}

enum WorkspaceMutationError: LocalizedError {
    case workspaceNotFound(String)
    case workspaceCannotBeDeleted(String)
    case emptyName

    var errorDescription: String? {
        switch self {
            case .workspaceNotFound(let name):
                "Workspace '\(name)' no longer exists."
            case .workspaceCannotBeDeleted(let name):
                "Workspace '\(name)' cannot be deleted."
            case .emptyName:
                "Name cannot be empty."
        }
    }
}

enum WorkspaceNamingStyle: String, Codable, Sendable {
    case explicit
    case automatic
}
