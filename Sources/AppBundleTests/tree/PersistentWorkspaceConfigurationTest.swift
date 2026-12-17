@testable import AppBundle
import Common
import XCTest

@MainActor
final class PersistentWorkspaceConfigurationTest: WorkspaceTestCase {
    func testPersistentArrayOrderAndNamesIgnoreOldNamingMetadata() async throws {
        config.persistentWorkspaces = ["7", "1", "Code", "3"]
        materializePersistedWorkspaces()
        _ = Workspace.get(byName: "7").focusWorkspace()
        Workspace.reconcileWorkspaceState()
        for name in config.persistentWorkspaces {
            let workspace = try XCTUnwrap(Workspace.existing(byName: name))
            workspace.markAsAutomaticallyNamed()
            workspace.restoredDisplayIndex = 99
        }
        let spaces = orderedUserFacingWorkspaces(in: workspaceProjectDefaultId)
        XCTAssertEqual(spaces.count, 4)
        XCTAssertEqual(spaces.prefix(4).map(\.name), ["7", "1", "Code", "3"])
        // Display follows the array position, not the persistent name:
        // ["7", "1", "Code", "3"] displays 1, 2, Code, 4 (ADR-021).
        XCTAssertEqual(spaces.map { workspaceDisplayName($0.name) },
            ["Workspace 1", "Workspace 2", "Code", "Workspace 4"])
        let cards = await buildMapaCards()
        XCTAssertEqual(cards.map(\.displayName),
            ["Workspace 1", "Workspace 2", "Code", "Workspace 4"])
        for _ in 0..<3 { Workspace.reconcileWorkspaceState() }
        XCTAssertEqual(orderedUserFacingWorkspaces(in: workspaceProjectDefaultId).map(\.id), spaces.map(\.id))
        try renameWorkspaceLabel(workspaceName: "1", displayName: "Browser")
        try renameWorkspaceLabel(workspaceName: "Code", displayName: "IDE")
        XCTAssertEqual(workspaceDisplayName("1"), "Browser")
        XCTAssertEqual(workspaceDefaultDisplayName("1"), "Workspace 2")
        XCTAssertEqual(workspaceDisplayName("Code"), "IDE")
        try resetWorkspaceLabel(workspaceName: "Code")
        XCTAssertEqual(workspaceDisplayName("Code"), "Code")
    }

    func testAdjacentBlankSlotIsAfterTheLastWorkspace() throws {
        config.persistentWorkspaces = ["1", "3", "5", "7"]
        Workspace.reconcileWorkspaceState()
        let current = try XCTUnwrap(Workspace.existing(byName: "1"))
        _ = current.focusWorkspace()
        // Four persistent workspaces occupy slots 1-4; the adjacent
        // blank is slot 5, whatever internal name it gets.
        XCTAssertEqual(nextAdjacentWorkspaceDisplayIndex(current: current), 5)
        let automatic = try XCTUnwrap(createAdjacentTransientBlankWorkspaceIfAllowed(named: "5", from: current))
        _ = automatic.focusWorkspace()
        XCTAssertEqual(workspaceDisplayName(automatic.name), "Workspace 5")
    }

    func testNumericTargetsResolveSlotsNotPersistentNames() async throws {
        config.persistentWorkspaces = ["1", "3", "5", "7"]
        Workspace.reconcileWorkspaceState()
        _ = Workspace.get(byName: "1").focusWorkspace()
        let added = createBlankWorkspace(projectId: workspaceProjectDefaultId, monitor: mainMonitor)
        _ = TestWindow.new(id: 9819, parent: added.rootTilingContainer)
        // Array is ["1", "3", "5", "7", added]: numeric targets are
        // slots, so 3 reaches the workspace named "5" and 5 reaches
        // the added one (ADR-021).
        let slotExpectations: [(Int, Workspace)] = [
            (1, try XCTUnwrap(Workspace.existing(byName: "1"))),
            (3, try XCTUnwrap(Workspace.existing(byName: "5"))),
            (5, added),
        ]
        for (number, expected) in slotExpectations {
            let result = try await parseCommand("workspace \(number)").cmdOrDie.run(.defaultEnv, .emptyStdin)
            XCTAssertEqual(result.exitCode, 0)
            XCTAssertTrue(focus.workspace === expected)
        }
        let dynamic = added
        let source = try XCTUnwrap(Workspace.existing(byName: "7"))
        let window = TestWindow.new(id: 9820, parent: source.rootTilingContainer)
        _ = source.focusWorkspace()
        let moved = try await parseCommand("move-node-to-workspace 5").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(moved.exitCode, 0)
        XCTAssertTrue(window.nodeWorkspace === dynamic)
        Workspace.reconcileWorkspaceState()
        XCTAssertTrue(config.persistentWorkspaces.allSatisfy { Workspace.existing(byName: $0)?.isConfiguredPersistent == true })
        XCTAssertTrue(window.nodeWorkspace === dynamic)
    }

    func testPersistentEmptySlotsSurviveWithoutAMinimum() {
        config.persistentWorkspaces = ["Browser", "Code"]
        materializePersistedWorkspaces()
        _ = Workspace.get(byName: "Browser").focusWorkspace()
        Workspace.reconcileWorkspaceState()
        XCTAssertEqual(orderedUserFacingWorkspaces(in: workspaceProjectDefaultId).map(\.name), ["Browser", "Code"])
        XCTAssertTrue(Workspace.all.allSatisfy(\.isEffectivelyEmpty))
    }

    func testNewPersistentSlotsSeedMainWhileUserFocusesSecondary() {
        let fixture = WorkspaceNavigationFixture()
        defer { fixture.cleanUp() }
        _ = fixture.spaces[1].focusWorkspace()
        config.persistentWorkspaces = ["Code"]
        materializePersistedWorkspaces()
        XCTAssertEqual(Workspace.existing(byName: "Code")?.assignedMonitor?.rect.topLeftCorner,
            fixture.displays[0].rect.topLeftCorner)
        XCTAssertTrue(focus.workspace === fixture.spaces[1])
    }

    func testSavingAppearancePreservesPersistentArrayAndComments() {
        let original = """
        config-version = 2
        persistent-workspaces = [
            "7", # primary task
            "Code"
        ]
        """
        let updated = applyingSettingsConfigEdits([.init(section: "menu-bar", key: "indicator", renderedValue: "'workspace'")], to: original)
        let parsed = parseConfig(updated)
        XCTAssertTrue(parsed.errors.isEmpty)
        XCTAssertEqual(Array(parsed.config.persistentWorkspaces), ["7", "Code"])
        XCTAssertEqual(parsed.config.menuBar.indicator, .workspace)
        XCTAssertTrue(updated.contains("# primary task"))
    }
}
