@testable import AppBundle
import XCTest

/// ADR-021: the number is the slot address in the ordered workspace
/// array, never identity. Moving a workspace renumbers it and everyone
/// it passes; labels and windows travel with the workspace object.
@MainActor
final class WorkspaceSlotNumberingTest: WorkspaceTestCase {
    private func makeSpaces(_ names: [String]) -> [Workspace] {
        let setup = focus.workspace
        let spaces = names.enumerated().map { offset, name in
            let workspace = Workspace.get(byName: name)
            workspace.markAsAutomaticallyNamed()
            _ = TestWindow.new(id: UInt32(10_100 + offset), parent: workspace.rootTilingContainer)
            return workspace
        }
        if let first = spaces.first {
            _ = first.focusWorkspace()
            removeWorkspaceFromRegistry(setup, forgetLabel: false)
        }
        return spaces
    }

    private func slots(_ spaces: [Workspace]) -> [Int?] {
        let indices = workspaceSlotIndices(in: workspaceProjectDefaultId)
        return spaces.map { indices[$0.id] }
    }

    func testMovingSeventhWorkspaceToSlotTwoMakesWorkspaceTwoReachIt() async throws {
        let spaces = makeSpaces((1...7).map(String.init))
        let seventh = spaces[6]

        XCTAssertTrue(moveWorkspaceInOrder(seventh, before: spaces[1]))

        // Array is [1, 7, 2, 3, 4, 5, 6]: numbers derive from position.
        XCTAssertEqual(slots([spaces[0], seventh, spaces[1], spaces[5]]), [1, 2, 3, 7])
        XCTAssertEqual(workspaceDisplayName(seventh.name), "Workspace 2")
        XCTAssertTrue(findDirectWorkspaceTarget(named: "2", from: spaces[0]) === seventh)

        let went = try await parseCommand("workspace 2").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(went.exitCode, 0)
        XCTAssertTrue(focus.workspace === seventh)

        // Identity is still reachable explicitly, and only that way.
        let byName = try await parseCommand("workspace --name 2").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(byName.exitCode, 0)
        XCTAssertTrue(focus.workspace === spaces[1])
    }

    func testLabelTravelsWithWorkspaceAndResolvesByLabel() async throws {
        let spaces = makeSpaces(["1", "2", "3"])
        config.legacySidebar.workspaceLabels[spaces[2].name] = "Safari"

        XCTAssertTrue(moveWorkspaceInOrder(spaces[2], before: spaces[0]))

        XCTAssertEqual(workspaceDisplayName(spaces[2].name), "Safari")
        XCTAssertEqual(slots([spaces[2], spaces[0], spaces[1]]), [1, 2, 3])
        XCTAssertTrue(findDirectWorkspaceTarget(named: "Safari", from: spaces[0]) === spaces[2])
        XCTAssertTrue(findDirectWorkspaceTarget(named: "1", from: spaces[0]) === spaces[2])

        let summoned = try await parseCommand("summon-workspace Safari").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(summoned.exitCode, 0)
        XCTAssertTrue(focus.workspace === spaces[2])
    }

    func testNumericOnlyLabelNeverShadowsSlotAddress() {
        let spaces = makeSpaces(["1", "2", "3"])
        config.legacySidebar.workspaceLabels[spaces[0].name] = "3"

        // The numeric label is ignored at display and lookup: "3" is
        // slot 3, not the workspace carrying the stray label.
        XCTAssertEqual(workspaceDisplayName(spaces[0].name), "Workspace 1")
        XCTAssertTrue(findDirectWorkspaceTarget(named: "3", from: spaces[0]) === spaces[2])
    }

    func testParkedAndMinimizedWindowsFollowWorkspaceObjectOnReorder() {
        let spaces = makeSpaces(["1", "2", "3"])
        let parked = TestWindow.new(id: 10_200, parent: spaces[2].rootTilingContainer)
        let minimized = TestWindow.new(id: 10_201, parent: spaces[2].rootTilingContainer)
        minimized.rememberNativeMinimizeOrigin()
        minimized.bind(to: macosMinimizedWindowsContainer, adaptiveWeight: 1, index: INDEX_BIND_LAST)
        XCTAssertTrue(minimized.minimizedOriginWorkspace === spaces[2])

        XCTAssertTrue(moveWorkspaceInOrder(spaces[2], before: spaces[0]))

        XCTAssertTrue(parked.nodeWorkspace === spaces[2])
        XCTAssertTrue(minimized.minimizedOriginWorkspace === spaces[2])
        XCTAssertEqual(slots([spaces[2]]), [1])
    }

    func testSnapshotAndRestartEnvelopePreserveSlotOrder() throws {
        let spaces = makeSpaces(["6", "3", "4", "5", "7"])
        config.legacySidebar.workspaceLabels[spaces[4].name] = "Safari"
        XCTAssertTrue(moveWorkspaceInOrder(spaces[4], before: spaces[1]))
        let expectedNames = ["6", "7", "3", "4", "5"]

        let snapshot = snapshotCurrentFrozenWorld()
        XCTAssertEqual(snapshot.workspaces.map(\.name), expectedNames)
        XCTAssertEqual(snapshot.workspaces.map(\.displayIndex), [1, 2, 3, 4, 5])

        let envelope = try JSONDecoder().decode(
            PersistedFrozenWorldEnvelope.self,
            from: JSONEncoder().encode(makeRestartEnvelope()),
        )
        XCTAssertEqual(envelope.world.workspaces.map(\.name), expectedNames)
        // Scramble the live order, then restore: the saved array wins,
        // so Safari comes back in slot 2, not appended at the end.
        runtime.workspaces.reorderProjectWorkspaces(
            workspaceProjectDefaultId,
            leading: Array(spaces.map(\.id).reversed()),
        )
        preparePersistedFrozenWorldForStartup(envelope)
        XCTAssertEqual(
            orderedUserFacingWorkspaces(in: workspaceProjectDefaultId).map(\.name),
            expectedNames,
        )
        XCTAssertEqual(slots([spaces[4]]), [2])
        XCTAssertEqual(workspaceDisplayName(spaces[4].name), "Safari")
    }

    func testUndoInverseMoveRestoresOrderSlotsLabelsAndWindows() {
        let spaces = makeSpaces(["1", "2", "3"])
        config.legacySidebar.workspaceLabels[spaces[2].name] = "Safari"
        let window = spaces[2].allLeafWindowsRecursive.first

        // The Mapa undo entry is the inverse move before the old neighbor.
        XCTAssertTrue(moveWorkspaceInOrder(spaces[2], before: spaces[0]))
        XCTAssertEqual(slots([spaces[2], spaces[0], spaces[1]]), [1, 2, 3])
        XCTAssertTrue(moveWorkspaceInOrder(spaces[2], before: nil))

        XCTAssertEqual(slots(spaces), [1, 2, 3])
        XCTAssertEqual(workspaceDisplayName(spaces[2].name), "Safari")
        XCTAssertTrue(window?.nodeWorkspace === spaces[2])
    }

    func testSwapDisplaysKeepsSlotOrder() throws {
        let main = TestMonitor(
            monitorAppKitNsScreenScreensId: 1, name: "Main",
            rect: Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080),
            visibleRect: Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080),
            isMain: true,
        )
        let secondary = TestMonitor(
            monitorAppKitNsScreenScreensId: 2, name: "Secondary",
            rect: Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080),
            visibleRect: Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080),
            isMain: false,
        )
        setMonitorsForTests([main, secondary])
        defer { setMonitorsForTests(nil) }
        let spaces = makeSpaces(["1", "2"])
        spaces[0].seedMonitorIfNeeded(main)
        spaces[1].seedMonitorIfNeeded(secondary)
        XCTAssertTrue(main.setActiveWorkspace(spaces[0]))
        XCTAssertTrue(secondary.setActiveWorkspace(spaces[1]))
        _ = spaces[0].focusWorkspace()

        guard case .swapped = mapaSwapWorkspacesBetweenMonitors(spaces[0], spaces[1]) else {
            return XCTFail("swap should land")
        }

        XCTAssertTrue(secondary.activeWorkspace === spaces[0])
        XCTAssertTrue(main.activeWorkspace === spaces[1])
        // Display ownership changed; the array and its numbers did not.
        XCTAssertEqual(slots(spaces), [1, 2])
        XCTAssertTrue(findDirectWorkspaceTarget(named: "1", from: spaces[1]) === spaces[0])
    }

    func testPruneAndAdjacentBlankRenumberByPosition() throws {
        let spaces = makeSpaces(["1", "2", "3"])
        try deleteWorkspaceByName(workspaceName: spaces[1].name)

        XCTAssertEqual(slots([spaces[0], spaces[2]]), [1, 2])
        XCTAssertEqual(workspaceDisplayName(spaces[2].name), "Workspace 2")
        XCTAssertEqual(nextAdjacentWorkspaceDisplayIndex(current: spaces[0]), 3)
        let blank = try XCTUnwrap(createAdjacentTransientBlankWorkspaceIfAllowed(named: "3", from: spaces[0]))
        _ = blank.focusWorkspace()
        XCTAssertEqual(workspaceDisplayName(blank.name), "Workspace 3")
    }
}
