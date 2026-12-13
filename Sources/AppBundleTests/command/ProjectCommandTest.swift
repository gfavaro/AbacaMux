@testable import AppBundle
import Common
import XCTest

/// Projects were removed (ADR-018): the commands remain as legacy stubs
/// that parse and fail clearly, and old project state folds into the
/// single flat workspace list without dropping workspaces or windows.
@MainActor
final class ProjectCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testProjectCommandsParseButFailWithLegacyMessage() async throws {
        for command in ["project 1", "project default", "project next", "move-node-to-project 1", "move-node-to-project default"] {
            let result = try await parseCommand(command).cmdOrDie.run(.defaultEnv, .emptyStdin)
            XCTAssertEqual(result.exitCode, 1, command)
            XCTAssertTrue(result.stderr.joined().contains("Projects were removed"), "\(command): \(result.stderr)")
        }
    }

    func testParseProjectTargetsStillValidates() {
        for (command, expected) in [
            ("project 1", ProjectTarget.index(1)),
            ("project default", .defaultProject),
            ("project next", .relative(.next)),
            ("project prev", .relative(.prev)),
        ] {
            let args = parseCommand(command).cmdOrDie.args as? ProjectCmdArgs
            XCTAssertEqual(args?.target.val, expected, command)
        }
        XCTAssertNotNil(parseCommand("project 0").errorOrNil)
        XCTAssertNotNil(parseCommand("project bogus").errorOrNil)
    }

    /// A workspace arriving with a legacy project id (frozen state, old
    /// config) keeps its name, windows and relative order in the flat list.
    func testLegacyProjectWorkspacesFoldIntoFlatList() {
        let first = Workspace.get(byName: "fold-first")
        let second = Workspace.get(byName: "fold-second")
        _ = TestWindow.new(id: 981, parent: first.rootTilingContainer)
        _ = TestWindow.new(id: 982, parent: second.rootTilingContainer)
        // Simulate pre-removal state directly in the registry.
        let legacyId = WorkspaceProjectId("project-legacy")
        first.projectId = legacyId
        second.projectId = legacyId
        runtime.workspaces.projectsById[legacyId] = WorkspaceProject(
            id: legacyId, name: "Legacy", order: 1, workspaceOrder: [second.id, first.id],
        )
        // As in frozen state, the folded workspaces are not yet in the
        // flat list's order.
        if var flat = runtime.workspaces.projectsById[workspaceProjectDefaultId] {
            flat.workspaceOrder.removeAll { $0 == first.id || $0 == second.id }
            runtime.workspaces.projectsById[workspaceProjectDefaultId] = flat
        }

        Workspace.reconcileWorkspaceState()

        XCTAssertEqual(Set(runtime.workspaces.projectsById.keys), [workspaceProjectDefaultId])
        XCTAssertEqual(first.projectId, workspaceProjectDefaultId)
        XCTAssertEqual(second.projectId, workspaceProjectDefaultId)
        let order = runtime.workspaces.projectsById[workspaceProjectDefaultId]?.workspaceOrder ?? []
        XCTAssertLessThan(order.firstIndex(of: second.id) ?? .max, order.firstIndex(of: first.id) ?? .max)
        XCTAssertEqual(first.allLeafWindowsRecursive.count, 1)
        XCTAssertEqual(second.allLeafWindowsRecursive.count, 1)
    }

    func testAssigningLegacyProjectIdIsNoOp() {
        let workspace = Workspace.get(byName: "fold-noop")
        workspace.stableWorkspaceNumber = 3
        workspace.assignProject(WorkspaceProjectId("project-legacy"))
        XCTAssertEqual(workspace.projectId, workspaceProjectDefaultId)
        XCTAssertEqual(workspace.stableWorkspaceNumber, 3)
        XCTAssertEqual(Set(runtime.workspaces.projectsById.keys), [workspaceProjectDefaultId])
    }

    func testLegacyProjectBindingWarnsInDoctor() {
        let parsed = parseConfig("""
            [mode.main.binding]
            alt-cmd-1 = 'project 1'
            alt-cmd-shift-1 = 'move-node-to-project 1'
            """)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors.map(\.description))")
        let warnings = configWarnings(parsed.config)
        XCTAssertTrue(warnings.contains { $0.contains("'project'") }, "\(warnings)")
        XCTAssertTrue(warnings.contains { $0.contains("'move-node-to-project'") }, "\(warnings)")
    }
}
