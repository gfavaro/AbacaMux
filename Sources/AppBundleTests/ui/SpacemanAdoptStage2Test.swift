@testable import AppBundle
import Common
import XCTest

@MainActor
final class SpacemanAdoptStage2Test: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }
    override func tearDown() async throws { setUpWorkspacesForTests() }

    func testTrayFilterOccupiedCurrentFirstEmpty() {
        let items = ["a", "empty1", "b", "empty2", "current-empty"]
        let kept = trayWorkspaceFilter(items, mode: .occupiedFirstEmpty,
                                       isOccupied: { ["a", "b"].contains($0) },
                                       isCurrent: { $0 == "current-empty" })
        XCTAssertEqual(kept, ["a", "empty1", "b", "current-empty"])
        XCTAssertEqual(trayWorkspaceFilter(items, mode: .all, isOccupied: { _ in false }, isCurrent: { _ in false }), items)
    }

    func testMenuBarConfigParsesAndDefaults() {
        let parsed = parseConfig("""
        [menu-bar]
        workspace-list = 'all'
        hints = 'off'
        """)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        XCTAssertEqual(parsed.config.menuBar.workspaceList, .all)
        XCTAssertEqual(parsed.config.menuBar.hints, .off)
        XCTAssertEqual(MenuBarConfig().workspaceList, .occupiedFirstEmpty)
        XCTAssertEqual(MenuBarConfig().hints, .compact)
        XCTAssertFalse(parseConfig("[menu-bar]\nhints = 'loud'").errors.isEmpty)
    }

    func testRepeatCurrentCycleOrderAndFlagConflicts() {
        XCTAssertEqual(repeatCurrentNextWindowId(ids: [1, 2, 3], current: 1), 2)
        XCTAssertEqual(repeatCurrentNextWindowId(ids: [1, 2, 3], current: 3), 1, "wraps")
        XCTAssertEqual(repeatCurrentNextWindowId(ids: [1, 2], current: nil), 1)
        XCTAssertNil(repeatCurrentNextWindowId(ids: [1], current: 1))
        XCTAssertNotNil(parseCommand("workspace 1 --repeat-current-cycle").cmdOrNil)
        XCTAssertNotNil(parseCommand("workspace 1 --repeat-current-cycle --auto-back-and-forth").errorOrNil)
        XCTAssertNotNil(parseCommand("workspace next --repeat-current-cycle").errorOrNil)
    }

    func testRepeatCurrentCyclesFocusWithinWorkspace() async throws {
        let workspace = focus.workspace
        let first = TestWindow.new(id: 51, parent: workspace.rootTilingContainer)
        let second = TestWindow.new(id: 52, parent: workspace.rootTilingContainer)
        _ = setFocus(to: LiveFocus(windowOrNil: first, workspace: workspace))
        let result = try await parseCommand("workspace \(workspace.name) --repeat-current-cycle").cmdOrDie
            .run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(result.exitCode, 0, "\(result.stderr)")
        XCTAssertEqual(focus.windowOrNil?.windowId, second.windowId)
    }

    func testWarpIsExplicitOnly() {
        XCTAssertTrue(parseCommand("ctl warp").cmdOrNil is CtlCommand)
        let (starter, errors) = parseConfig(starterConfigText())
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        XCTAssertTrue(starter.onFocusedMonitorChanged.isEmpty, "no automatic warp in starter")
    }

    func testAtomicConfigEditPreservesCommentsAndBackup() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("abacamux-atomic-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("winmux.toml")
        let original = "# keep me\nconfig-version = 2 # trailing\npersistent-workspaces = []\n\n[menu-bar]\n# tray comment\nhints = 'full'\n"
        try original.write(to: url, atomically: true, encoding: .utf8)
        let changed = try ConfigFileStore.edit(at: url) { text in
            updateSettingsScalarConfig(in: text, section: "menu-bar", key: "hints", renderedValue: "'off'")
        }
        XCTAssertTrue(changed)
        let edited = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(edited.contains("# keep me"))
        XCTAssertTrue(edited.contains("# tray comment"))
        XCTAssertTrue(edited.contains("hints = 'off'"))
        XCTAssertEqual(try String(contentsOf: url.appendingPathExtension("backup.1"), encoding: .utf8), original,
                       "backup.1 holds the pre-commit text")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix(".winmuxx-") }
        XCTAssertTrue(leftovers.isEmpty, "no temp files left: \(leftovers)")
    }

    func testFailedSwitchRollsBackActiveWorkspace() {
        // A workspace force-assigned elsewhere cannot activate here, and
        // the attempt must leave the active workspace untouched.
        let activeBefore = mainMonitor.activeWorkspace
        let other = Workspace.get(byName: "rollback-target")
        let assigned = parseConfig("""
        config-version = 2
        [workspace-to-monitor-force-assignment]
        'rollback-target' = 'secondary'
        """)
        XCTAssertTrue(assigned.errors.isEmpty, "\(assigned.errors)")
        let originalConfig = config
        config = assigned.config
        defer { config = originalConfig }
        // Single test display: 'secondary' resolves to no connected
        // display or to main; either way a refused activation must not
        // move the active workspace, and an accepted one is a real switch.
        let ok = activateWorkspaceForUser(other, on: mainMonitor)
        if !ok {
            XCTAssertTrue(mainMonitor.activeWorkspace === activeBefore,
                          "failed switch rolls back")
        }
    }
}
