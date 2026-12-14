@testable import AppBundle
import Foundation
import XCTest

@MainActor
final class AgentCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testParse() {
        XCTAssertTrue(parseCommand("agent query").cmdOrNil is AgentCommand)
        XCTAssertTrue(parseCommand("agent query --path /tmp/winmux-agent.json").cmdOrNil is AgentCommand)
        XCTAssertEqual(parseCommand("agent apply").errorOrNil, "--path is mandatory for 'check' and 'apply'")
        XCTAssertEqual(parseCommand("agent skill --path /tmp/winmux-agent.json").errorOrNil, "--path is incompatible with 'skill'")
        XCTAssertTrue(parseCommand("agent query --no-titles --json").cmdOrNil is AgentCommand)
        XCTAssertTrue(parseCommand("agent apply --path /tmp/winmux-agent.json --dry-run --json").cmdOrNil is AgentCommand)
        XCTAssertEqual(parseCommand("agent check --path /tmp/winmux-agent.json --no-titles").errorOrNil, "--no-titles is only valid for 'query'")
        XCTAssertEqual(parseCommand("agent check --path /tmp/winmux-agent.json --dry-run").errorOrNil, "--dry-run is only valid for 'apply' (check is already a dry run)")
        XCTAssertEqual(parseCommand("agent skill --json").errorOrNil, "--json is incompatible with 'skill'")
    }

    func testSkill() async throws {
        let result = try await parseCommand("agent skill").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("name: winmux-agent"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("setWinMuxFullscreen"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("\"swapPanes\""))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("All `edit.operations` commands"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("addWindowToTabGroup"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("setPaneSize"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("setWorkspaceLayout"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("Full layout mode"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("Use `0.8` for 80%"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("\"axis\": \"vertical\""))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("replace the entire `edit.operations` array"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("`windows` is accepted as an alias"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("--no-titles"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("--dry-run"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("doctor --json"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("subscribe state-changed --once"))
        XCTAssertTrue(result.stdout.joined(separator: "\n").contains("error[stale-world]:"))
    }

    func testQueryIncludesPanesAndTabGroups() async throws {
        let workspace = Workspace.get(byName: "a")
        let root = workspace.rootTilingContainer
        _ = TestWindow.new(id: 1, parent: root)
        let group = TilingContainer(parent: root, adaptiveWeight: WEIGHT_AUTO, .v, .tabGroup, index: INDEX_BIND_LAST)
        _ = TestWindow.new(id: 2, parent: group)
        _ = TestWindow.new(id: 3, parent: group)

        let result = try await parseCommand("agent query").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 0)
        let out = result.stdout.joined(separator: "\n")
        XCTAssertTrue(out.contains("\"tabGroupId\" : \"tabgroup-2\""))
        XCTAssertTrue(out.contains("\"paneId\" : \"pane-tabgroup-2\""))
        XCTAssertTrue(out.contains("\"size\" : 0.5"))
        XCTAssertTrue(out.contains("\"sizeAxis\" : \"horizontal\""))
        XCTAssertTrue(out.contains("\"operations\" : ["))
        XCTAssertTrue(out.contains("\"worldId\" : "))
    }

    func testCheckRejectsStaleWorldId() async throws {
        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "snapshotId": "old",
              "worldId": "stale",
              "edit": { "operations": [] }
            }
            """)

        let result = try await parseCommand("agent check --path \(path.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 1)
        XCTAssertTrue(result.stderr.joined(separator: "\n").contains("Agent JSON is stale"))
    }

    func testStaleWorldIdStopsBeforeOperationValidation() async throws {
        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "snapshotId": "old",
              "worldId": "stale",
              "edit": {
                "operations": [
                  { "type": "placePane", "pane": { "tabGroupId": "tabgroup-missing" }, "relation": "leftOf", "target": { "tabGroupId": "tabgroup-also-missing" } }
                ]
              }
            }
            """)

        let result = try await parseCommand("agent check --path \(path.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)

        let stderr = result.stderr.joined(separator: "\n")
        XCTAssertEqual(result.exitCode, 1)
        XCTAssertTrue(stderr.contains("Agent JSON is stale"))
        XCTAssertFalse(stderr.contains("placePane"))
    }

    func testWorldIdIgnoresFocusChanges() async throws {
        let root = Workspace.get(byName: "a").rootTilingContainer
        let first = TestWindow.new(id: 1, parent: root)
        let second = TestWindow.new(id: 2, parent: root)

        _ = first.focusWindow()
        let firstWorldId = try await queryWorldId()
        _ = second.focusWindow()
        let secondWorldId = try await queryWorldId()

        XCTAssertEqual(firstWorldId, secondWorldId)
    }

    func testMoveTabGroupToWorkspaceMovesWholeGroup() async throws {
        let source = Workspace.get(byName: "a")
        let group = TilingContainer(parent: source.rootTilingContainer, adaptiveWeight: WEIGHT_AUTO, .v, .tabGroup, index: INDEX_BIND_LAST)
        _ = TestWindow.new(id: 2, parent: group)
        _ = TestWindow.new(id: 3, parent: group)

        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "edit": {
                "operations": [
                  { "type": "moveTabGroupToWorkspace", "tabGroupId": "tabgroup-2", "workspace": "b" }
                ]
              }
            }
            """)

        let result = try await parseCommand("agent apply --path \(path.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 0)
        let targetRoot = Workspace.get(byName: "b").rootTilingContainer
        let movedGroup = targetRoot.allAgentTabGroupsForTests.singleOrNil()
        XCTAssertTrue(movedGroup === group)
        XCTAssertEqual(movedGroup?.agentWindowIdsForTests, [2, 3])
    }

    func testSwapPanesAcceptsPaneIdAliases() async throws {
        let root = Workspace.get(byName: "a").rootTilingContainer
        _ = TestWindow.new(id: 1, parent: root)
        _ = TestWindow.new(id: 2, parent: root)

        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "edit": {
                "operations": [
                  { "type": "swapPanes", "paneId1": "pane-1", "paneId2": "pane-2" }
                ]
              }
            }
            """)

        let result = try await parseCommand("agent apply --path \(path.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(root.children.compactMap { ($0 as? Window)?.windowId }, [2, 1])
    }

    func testSwapPanesAcceptsSnakeCaseAndWindowIdAliases() async throws {
        let root = Workspace.get(byName: "a").rootTilingContainer
        _ = TestWindow.new(id: 1, parent: root)
        _ = TestWindow.new(id: 2, parent: root)

        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "edit": {
                "operations": [
                  { "type": "swap_windows", "windowId1": 1, "windowId2": 2 }
                ]
              }
            }
            """)

        let result = try await parseCommand("agent apply --path \(path.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(root.children.compactMap { ($0 as? Window)?.windowId }, [2, 1])
    }

    func testPlacePaneAndSetWinMuxFullscreen() async throws {
        let root = Workspace.get(byName: "a").rootTilingContainer
        _ = TestWindow.new(id: 1, parent: root)
        let editor = TestWindow.new(id: 2, parent: root)

        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "edit": {
                "operations": [
                  { "type": "placePane", "pane": { "windowId": 2 }, "relation": "leftOf", "target": { "windowId": 1 } },
                  { "type": "setWinMuxFullscreen", "windowId": 2, "value": true, "noOuterGaps": true }
                ]
              }
            }
            """)

        let result = try await parseCommand("agent apply --path \(path.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(root.children.compactMap { ($0 as? Window)?.windowId }, [2, 1])
        XCTAssertTrue(editor.isFullscreen)
        XCTAssertTrue(editor.noOuterGapsInFullscreen)
    }

    func testCreateTabGroupAcceptsWindowsAliasAndInfersWorkspace() async throws {
        let root = Workspace.get(byName: "a").rootTilingContainer
        _ = TestWindow.new(id: 1, parent: root)
        _ = TestWindow.new(id: 2, parent: root)
        _ = TestWindow.new(id: 3, parent: root)

        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "edit": {
                "operations": [
                  {
                    "type": "createTabGroup",
                    "tabGroupId": "tabgroup-new-all",
                    "windows": [1, 2, 3],
                    "activeWindowId": 2
                  }
                ]
              }
            }
            """)

        let result = try await parseCommand("agent apply --path \(path.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 0)
        let group = root.allAgentTabGroupsForTests.singleOrNil()
        XCTAssertEqual(group?.agentWindowIdsForTests, [1, 2, 3])
        XCTAssertEqual(group?.tabActiveWindow?.windowId, 2)
    }

    func testCreateTabGroupSeedsNewWorkspaceToSourceMonitor() async throws {
        let main = TestMonitor(
            monitorAppKitNsScreenScreensId: 1,
            name: "Main",
            rect: Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080),
            visibleRect: Rect(topLeftX: 0, topLeftY: 0, width: 1920, height: 1080),
            isMain: true,
        )
        let secondary = TestMonitor(
            monitorAppKitNsScreenScreensId: 2,
            name: "Secondary",
            rect: Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080),
            visibleRect: Rect(topLeftX: 1920, topLeftY: 0, width: 1920, height: 1080),
            isMain: false,
        )
        setMonitorsForTests([main, secondary])
        let source = Workspace.get(byName: "source")
        source.seedMonitorIfNeeded(secondary)
        _ = TestWindow.new(id: 11, parent: source.rootTilingContainer)
        _ = TestWindow.new(id: 12, parent: source.rootTilingContainer)

        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "edit": {
                "operations": [
                  {
                    "type": "createTabGroup",
                    "workspace": "tabs",
                    "windows": [11, 12]
                  }
                ]
              }
            }
            """)

        let result = try await parseCommand("agent apply --path \(path.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 0)
        let target = Workspace.get(byName: "tabs")
        XCTAssertEqual(target.preferredMonitorPointForTesting, secondary.rect.topLeftCorner)
        XCTAssertEqual(target.workspaceMonitor.rect.topLeftCorner, secondary.rect.topLeftCorner)
    }

    func testCreateTabGroupRejectsDuplicateWindows() async throws {
        let root = Workspace.get(byName: "a").rootTilingContainer
        _ = TestWindow.new(id: 1, parent: root)
        _ = TestWindow.new(id: 2, parent: root)

        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "edit": {
                "operations": [
                  { "type": "createTabGroup", "tabs": [1, 2, 1] }
                ]
              }
            }
            """)

        let result = try await parseCommand("agent check --path \(path.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)

        XCTAssertEqual(result.exitCode, 1)
        XCTAssertTrue(result.stderr.joined(separator: "\n").contains("createTabGroup: window 1 appears more than once"))
    }

    func testQueryNoTitlesOmitsTitles() async throws {
        let root = Workspace.get(byName: "a").rootTilingContainer
        _ = TestWindow.new(id: 1, parent: root)

        let titled = try await parseCommand("agent query").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertTrue(titled.stdout.joined(separator: "\n").contains("\"titlesIncluded\" : true"))
        XCTAssertTrue(titled.stdout.joined(separator: "\n").contains("\"title\"" ))

        let untitled = try await parseCommand("agent query --no-titles").cmdOrDie.run(.defaultEnv, .emptyStdin)
        let out = untitled.stdout.joined(separator: "\n")
        XCTAssertEqual(untitled.exitCode, 0)
        XCTAssertTrue(out.contains("\"titlesIncluded\" : false"))
        XCTAssertFalse(out.contains("\"title\""))
        XCTAssertFalse(out.contains("tabTitles"))
    }

    func testCheckRejectsMissingEditAndUnsupportedSchema() async throws {
        let empty = try writeAgentJson("{}")
        let emptyResult = try await parseCommand("agent check --path \(empty.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(emptyResult.exitCode, 1)
        XCTAssertTrue(emptyResult.stderr.joined(separator: "\n").contains("error[missing-edit]:"))

        let future = try writeAgentJson("""
            { "schemaVersion": 99, "edit": { "operations": [] } }
            """)
        let futureResult = try await parseCommand("agent check --path \(future.path)").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(futureResult.exitCode, 1)
        XCTAssertTrue(futureResult.stderr.joined(separator: "\n").contains("error[unsupported-schema]:"))
    }

    func testCheckAndDryRunJsonReceiptsDoNotApply() async throws {
        let root = Workspace.get(byName: "a").rootTilingContainer
        _ = TestWindow.new(id: 1, parent: root)
        _ = TestWindow.new(id: 2, parent: root)
        let path = try writeAgentJson("""
            {
              "schemaVersion": 1,
              "edit": {
                "operations": [
                  { "type": "swapPanes", "paneId1": "pane-1", "paneId2": "pane-2" }
                ]
              }
            }
            """)

        let check = try await parseCommand("agent check --path \(path.path) --json").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(check.exitCode, 0)
        XCTAssertTrue(check.stdout.joined(separator: "\n").contains("\"action\" : \"check\""))
        XCTAssertTrue(check.stdout.joined(separator: "\n").contains("\"operations\" : 1"))

        let dryRun = try await parseCommand("agent apply --path \(path.path) --dry-run --json").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(dryRun.exitCode, 0)
        XCTAssertTrue(dryRun.stdout.joined(separator: "\n").contains("\"dryRun\" : true"))
        XCTAssertEqual(root.children.compactMap { ($0 as? Window)?.windowId }, [1, 2])

        let applied = try await parseCommand("agent apply --path \(path.path) --json").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(applied.exitCode, 0)
        XCTAssertTrue(applied.stdout.joined(separator: "\n").contains("\"ok\" : true"))
        XCTAssertEqual(root.children.compactMap { ($0 as? Window)?.windowId }, [2, 1])
    }

    func testJsonFailureShapeGoesToStderr() async throws {
        let path = try writeAgentJson("""
            { "schemaVersion": 1, "snapshotId": "old", "worldId": "stale", "edit": { "operations": [] } }
            """)
        let result = try await parseCommand("agent check --path \(path.path) --json").cmdOrDie.run(.defaultEnv, .emptyStdin)
        XCTAssertEqual(result.exitCode, 1)
        XCTAssertTrue(result.stdout.isEmpty)
        let stderr = result.stderr.joined(separator: "\n")
        XCTAssertTrue(stderr.contains("\"ok\" : false"))
        XCTAssertTrue(stderr.contains("error[stale-world]:"))
    }

}


func writeAgentJson(_ json: String) throws -> URL {
    let url = URL(filePath: NSTemporaryDirectory())
        .appending(path: "winmux-agent-\(UUID().uuidString).json")
    try json.write(to: url, atomically: true, encoding: .utf8)
    return url
}

@MainActor
func queryWorldId() async throws -> String {
    let result = try await parseCommand("agent query").cmdOrDie.run(.defaultEnv, .emptyStdin)
    let data = try XCTUnwrap(result.stdout.joined(separator: "\n").data(using: .utf8))
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    return try XCTUnwrap(json["worldId"] as? String)
}

extension TilingContainer {
    @MainActor
    var allAgentTabGroupsForTests: [TilingContainer] {
        var result: [TilingContainer] = []
        func visit(_ node: TreeNode) {
            guard let container = node as? TilingContainer else { return }
            if container.layout == .tabGroup, container.children.count > 1 {
                result.append(container)
                return
            }
            for child in container.children {
                visit(child)
            }
        }
        visit(self)
        return result
    }

    @MainActor
    var agentWindowIdsForTests: [UInt32] {
        children.compactMap { $0.anyLeafWindowRecursive?.windowId }
    }
}
