import AppKit

struct WorkspaceId: RawRepresentable, Hashable, Identifiable, Sendable, Codable, CustomStringConvertible, Comparable {
    let rawValue: String

    var id: String { rawValue }
    var description: String { rawValue }

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    static func < (lhs: WorkspaceId, rhs: WorkspaceId) -> Bool {
        lhs.rawValue.localizedStandardCompare(rhs.rawValue) == .orderedAscending
    }
}

struct WorkspaceProjectId: RawRepresentable, Hashable, Identifiable, Sendable, Codable, ExpressibleByStringLiteral, CustomStringConvertible, Comparable {
    static let defaultProject = WorkspaceProjectId(rawValue: "default")

    let rawValue: String

    var id: String { rawValue }
    var description: String { rawValue }

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    init(stringLiteral value: String) {
        self.rawValue = value
    }

    func hasPrefix(_ prefix: String) -> Bool {
        rawValue.hasPrefix(prefix)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        rawValue = try container.decode(String.self)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    static func < (lhs: WorkspaceProjectId, rhs: WorkspaceProjectId) -> Bool {
        lhs.rawValue.localizedStandardCompare(rhs.rawValue) == .orderedAscending
    }
}

struct MonitorViewportId: Hashable, Sendable, Codable, CustomStringConvertible {
    let topLeftCorner: CGPoint

    var description: String {
        "\(topLeftCorner.x),\(topLeftCorner.y)"
    }

    init(topLeftCorner: CGPoint) {
        self.topLeftCorner = topLeftCorner
    }

    @MainActor
    init(_ monitor: Monitor) {
        self.topLeftCorner = monitor.rect.topLeftCorner
    }
}

struct WorkspaceScope: Hashable, Sendable {
    let projectId: WorkspaceProjectId

    init(projectId: WorkspaceProjectId) {
        self.projectId = projectId
    }
}

enum WorkspaceLifecycle: String, Codable, Sendable {
    case durable
    case transient
    /// Created empty on purpose by the user (Mapa ghost, header button,
    /// Cmd+N). Unlike a transient blank slot, it is a real place in the
    /// list: it stays user-facing and survives reconciliation while
    /// empty, until the user closes it or a window joins (then it is an
    /// ordinary durable workspace). Not a configured persistent
    /// workspace: no fixed slot, nothing written to the config.
    case userCreated
    /// Emptied by closing its last window while focused. It stays alive
    /// and focused so the next window is born there; once the user
    /// leaves it, a short grace runs before reconciliation prunes it.
    /// A window joining makes it ordinary durable again.
    case emptiedByClosure
    case archived
}
