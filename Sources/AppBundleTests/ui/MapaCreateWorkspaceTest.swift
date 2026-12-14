@testable import AppBundle
import AppKit
import Common
import XCTest

/// Mapa create (ghost / header button / Cmd+N) against the live tree.
/// Regression: creation used the transient-blank path, so the light
/// session's post-mutation reconciliation pruned the new empty
/// workspace before the Mapa reloaded — banner shown, no card, no
/// selection, no rename. Every entry point must land a real, empty,
/// user-facing card on its display and survive reconciliation.
@MainActor
final class MapaCreateWorkspaceTest: WorkspaceTestCase {
    func testCreateTargetDisplaySelection() {
        // Ghost click carries its (main) display and wins over selection.
        XCTAssertEqual(mapaCreateTargetMonitorKey(entry: .ghost(monitorKey: "0,0"),
                                                  selectedCardMonitorKey: "1512,0",
                                                  mainMonitorKey: "0,0"), "0,0")
        // Header button is a global create: born on main, even when the
        // selected card lives on the external display.
        XCTAssertEqual(mapaCreateTargetMonitorKey(entry: .headerButton,
                                                  selectedCardMonitorKey: "1512,0",
                                                  mainMonitorKey: "0,0"), "0,0")
        // Cmd+N is contextual: the selected card's display.
        XCTAssertEqual(mapaCreateTargetMonitorKey(entry: .keyboard,
                                                  selectedCardMonitorKey: "1512,0",
                                                  mainMonitorKey: "0,0"), "1512,0")
        XCTAssertNil(mapaCreateTargetMonitorKey(entry: .keyboard,
                                                selectedCardMonitorKey: nil,
                                                mainMonitorKey: "0,0"))
        XCTAssertNil(mapaCreateTargetMonitorKey(entry: .headerButton,
                                                selectedCardMonitorKey: "1512,0",
                                                mainMonitorKey: nil))
    }


    private func twoDisplays() -> (main: TestMonitor, external: TestMonitor) {
        let main = TestMonitor(monitorAppKitNsScreenScreensId: 1, name: "Built-in",
                               rect: Rect(topLeftX: 0, topLeftY: 0, width: 1512, height: 982),
                               visibleRect: Rect(topLeftX: 0, topLeftY: 38, width: 1512, height: 944),
                               isMain: true)
        let external = TestMonitor(monitorAppKitNsScreenScreensId: 2, name: "External",
                                   rect: Rect(topLeftX: 1512, topLeftY: 0, width: 2560, height: 1440),
                                   visibleRect: Rect(topLeftX: 1512, topLeftY: 25, width: 2560, height: 1415),
                                   isMain: false)
        setMonitorsForTests([main, external])
        return (main, external)
    }

    /// Occupied spaces showing on both displays, like the reported
    /// screenshot: anchors everywhere, no retained empty slot to reuse.
    private func occupiedDisplays() -> (main: TestMonitor, external: TestMonitor,
                                        mainSpace: Workspace, externalSpace: Workspace) {
        let (main, external) = twoDisplays()
        let mainSpace = Workspace.get(byName: "mapa-create-main")
        _ = TestWindow.new(id: 7201, parent: mainSpace.rootTilingContainer)
        XCTAssertTrue(main.setActiveWorkspace(mainSpace))
        let externalSpace = Workspace.get(byName: "mapa-create-external")
        _ = TestWindow.new(id: 7202, parent: externalSpace.rootTilingContainer)
        XCTAssertTrue(external.setActiveWorkspace(externalSpace))
        _ = mainSpace.focusWorkspace()
        Workspace.reconcileWorkspaceState()
        return (main, external, mainSpace, externalSpace)
    }

    private func assertCreated(_ created: MapaCreatedWorkspace,
                               on monitor: TestMonitor,
                               main: TestMonitor, external: TestMonitor,
                               mainSpace: Workspace, externalSpace: Workspace) async throws {
        // The light session reconciles right after the mutation; that
        // pass used to prune the new workspace before the reload.
        Workspace.reconcileWorkspaceState()
        let workspace = try XCTUnwrap(Workspace.existing(byName: created.name),
                                      "created workspace survives reconciliation")
        XCTAssertTrue(workspace.isUserCreatedEmpty)
        XCTAssertTrue(workspace.allLeafWindowsRecursive.isEmpty)
        XCTAssertFalse(workspace.isVisible, "creating does not switch any display")
        XCTAssertTrue(isUserFacingWorkspace(workspace),
                      "the new empty space is a real place in the list")
        XCTAssertEqual(workspace.workspaceMonitor.rect.topLeftCorner, monitor.rect.topLeftCorner)
        XCTAssertTrue(main.activeWorkspace === mainSpace)
        XCTAssertTrue(external.activeWorkspace === externalSpace)
        // And it is a card in the Mapa snapshot, in its display group.
        let cards = await buildMapaCards()
        let card = try XCTUnwrap(cards.first { $0.id == created.name },
                                 "new card is visible in the Mapa")
        XCTAssertEqual(card.monitorKey, mapaMonitorKey(monitor))
        XCTAssertTrue(card.tiles.isEmpty)
    }

    func testGhostCreateLandsEmptyCardOnMainAndSurvivesReconcile() async throws {
        let (main, external, mainSpace, externalSpace) = occupiedDisplays()
        let created = mapaCreateWorkspace(entry: .ghost(monitorKey: mapaMonitorKey(main)),
                                          selectedCardMonitorKey: mapaMonitorKey(external),
                                          monitors: [main, external])
        try await assertCreated(created, on: main, main: main, external: external,
                                mainSpace: mainSpace, externalSpace: externalSpace)
        XCTAssertTrue(created.undoEntry.undo(), "Cmd+Z removes the created empty space")
        XCTAssertNil(Workspace.existing(byName: created.name))
    }

    func testHeaderButtonCreateLandsEmptyCardOnMainAndSurvivesReconcile() async throws {
        let (main, external, mainSpace, externalSpace) = occupiedDisplays()
        // Selected card on the external display: the button still
        // creates on main.
        let created = mapaCreateWorkspace(entry: .headerButton,
                                          selectedCardMonitorKey: mapaMonitorKey(external),
                                          monitors: [main, external])
        try await assertCreated(created, on: main, main: main, external: external,
                                mainSpace: mainSpace, externalSpace: externalSpace)
        XCTAssertTrue(created.undoEntry.undo())
        XCTAssertNil(Workspace.existing(byName: created.name))
    }

    func testKeyboardCreateLandsEmptyCardOnSelectedDisplayAndSurvivesReconcile() async throws {
        let (main, external, mainSpace, externalSpace) = occupiedDisplays()
        let created = mapaCreateWorkspace(entry: .keyboard,
                                          selectedCardMonitorKey: mapaMonitorKey(external),
                                          monitors: [main, external])
        try await assertCreated(created, on: external, main: main, external: external,
                                mainSpace: mainSpace, externalSpace: externalSpace)
        XCTAssertTrue(created.undoEntry.undo())
        XCTAssertNil(Workspace.existing(byName: created.name))
    }

    func testRepeatedCreateMakesDistinctEmptyWorkspaces() {
        let (main, external, _, _) = occupiedDisplays()
        let first = mapaCreateWorkspace(entry: .headerButton,
                                        selectedCardMonitorKey: nil,
                                        monitors: [main, external])
        let second = mapaCreateWorkspace(entry: .headerButton,
                                         selectedCardMonitorKey: nil,
                                         monitors: [main, external])
        XCTAssertNotEqual(first.name, second.name,
                          "create never reuses an existing empty space")
        Workspace.reconcileWorkspaceState()
        XCTAssertNotNil(Workspace.existing(byName: first.name))
        XCTAssertNotNil(Workspace.existing(byName: second.name),
                        "several user-created empty spaces coexist")
        // Navigation plumbing must not adopt either as its blank slot.
        let adjacent = getOrCreateAdjacentBlankWorkspace(
            projectId: workspaceProjectDefaultId, monitor: main)
        XCTAssertNotEqual(adjacent.name, first.name)
        XCTAssertNotEqual(adjacent.name, second.name)
    }

    func testRenamedCreatedWorkspaceKeepsLabelAndSurvivesReconcile() throws {
        let (main, external, _, _) = occupiedDisplays()
        let created = mapaCreateWorkspace(entry: .keyboard,
                                          selectedCardMonitorKey: mapaMonitorKey(main),
                                          monitors: [main, external])
        try renameWorkspaceLabel(workspaceName: created.name, displayName: "Projetos")
        Workspace.reconcileWorkspaceState()
        XCTAssertNotNil(Workspace.existing(byName: created.name))
        XCTAssertEqual(workspaceDisplayName(created.name), "Projetos")
    }

    func testCreatedWorkspaceBecomesOrdinaryOnceFilledThenEmptied() throws {
        let (main, external, mainSpace, _) = occupiedDisplays()
        let created = mapaCreateWorkspace(entry: .headerButton,
                                          selectedCardMonitorKey: nil,
                                          monitors: [main, external])
        let workspace = try XCTUnwrap(Workspace.existing(byName: created.name))
        let window = TestWindow.new(id: 7203, parent: workspace.rootTilingContainer)
        Workspace.reconcileWorkspaceState()
        XCTAssertEqual(workspace.lifecycle, .durable,
                       "a window joining makes it an ordinary workspace")
        window.unbindFromParent()
        _ = mainSpace.focusWorkspace()
        Workspace.reconcileWorkspaceState()
        XCTAssertNil(Workspace.existing(byName: created.name),
                     "emptied and hidden again, it collects like any other")
    }

    func testCreatedEmptyWorkspaceIsMarkedInFrozenSnapshot() throws {
        let (main, external, _, _) = occupiedDisplays()
        let created = mapaCreateWorkspace(entry: .headerButton,
                                          selectedCardMonitorKey: nil,
                                          monitors: [main, external])
        let workspace = try XCTUnwrap(Workspace.existing(byName: created.name))
        let frozen = FrozenWorkspace(workspace)
        XCTAssertEqual(frozen.userCreatedEmpty, true,
                       "restart restore must bring the empty space back")
        let decoded = try JSONDecoder().decode(
            FrozenWorkspace.self, from: JSONEncoder().encode(frozen))
        XCTAssertEqual(decoded.userCreatedEmpty, true)
        let occupied = try XCTUnwrap(Workspace.existing(byName: "mapa-create-main"))
        XCTAssertNil(FrozenWorkspace(occupied).userCreatedEmpty)
    }
}
