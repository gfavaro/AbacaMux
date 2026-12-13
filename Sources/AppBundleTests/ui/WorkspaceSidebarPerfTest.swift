@testable import AppBundle
import HotKey
import XCTest

/// Regression coverage for the sidebar/HUD performance work: shared
/// shared move destinations, precomputed lowercase search text,
/// flattened drop-target caching, and single-pass HUD cluster titles.
/// Each test pins the pre-optimisation behaviour, not the mechanism.
@MainActor
final class WorkspaceSidebarPerfTest: WorkspaceTestCase {
    func testMoveDestinationsAreSharedAndFilterToPreviousSemantics() async {
        let projectId = workspaceProjectDefaultId
        let names = ["perf-alpha", "perf-beta", "perf-gamma"]
        for (offset, name) in names.enumerated() {
            let workspace = Workspace.get(byName: name)
            workspace.assignProject(projectId)
            _ = TestWindow.new(id: UInt32(9901 + offset), parent: workspace.rootTilingContainer)
        }
        let other = Workspace.get(byName: "perf-other")
        _ = TestWindow.new(id: 9910, parent: other.rootTilingContainer)

        let rows = await buildWorkspaceSidebarWorkspaceViewModels(
            currentFocus: focus, workspaceLabels: [:], availableMonitors: monitors)
        let expected = orderedUserFacingWorkspaces(in: projectId, focusedWorkspace: focus.workspace).map(\.name)

        for name in names {
            let row = rows.first { $0.name == name }
            XCTAssertNotNil(row, name)
            // Full flat list, in presentation order, identical for
            // every workspace...
            XCTAssertEqual(row?.moveDestinationNames, expected, name)
            // ...and filtering out the row's own name (what the use site
            // does) reproduces the destinations shown before sharing.
            XCTAssertEqual(
                row?.moveDestinationNames.filter { $0 != name },
                expected.filter { $0 != name },
                name,
            )
        }
        let otherRow = rows.first { $0.name == "perf-other" }
        XCTAssertEqual(otherRow?.moveDestinationNames, expected)
    }

    func testSearchUsesPrecomputedTextWithSameMatches() {
        let window = WorkspaceSidebarWindowViewModel(
            windowId: 401,
            workspaceName: "coding",
            appName: "Xcode",
            appBundleId: "com.apple.dt.Xcode",
            appBundlePath: "/Applications/Xcode.app",
            title: "ReleaseNotes.swift",
            isFocused: false,
        )
        let workspace = WorkspaceSidebarWorkspaceViewModel(
            name: "coding",
            projectId: workspaceProjectDefaultId,
            displayName: "Coding",
            sidebarLabel: "Deep Work",
            isGeneratedName: false,
            monitorScopeId: workspaceSidebarDefaultScopeId,
            monitorName: "Studio Display",
            isFocused: false,
            isVisible: true,
            items: [WorkspaceSidebarItemViewModel(kind: .window(window))],
            moveDestinationNames: ["coding", "research"],
        )
        func results(_ query: String) -> [WorkspaceSidebarWorkspaceViewModel] {
            workspaceSidebarFilteredWorkspaces([workspace], query: query)
        }

        // Window title, case-insensitively.
        XCTAssertEqual(results("RELEASE").map(\.name), ["coding"])
        // Sidebar label and monitor name match at workspace level.
        XCTAssertEqual(results("deep").map(\.name), ["coding"])
        XCTAssertEqual(results("studio").map(\.name), ["coding"])
        // Bundle id still matches the window.
        XCTAssertEqual(results("com.apple.dt").first?.items.map(\.id), ["window:401"])
        XCTAssertTrue(results("nonexistent-term").isEmpty)
        // Filtered rows keep their move destinations.
        XCTAssertEqual(results("release").first?.moveDestinationNames, ["coding", "research"])
    }

    func testDropTargetsFlattenedCacheInvalidatesOnPublishAndClear() {
        let saved = workspaceSidebarDropTargetsByPanelScopeId
        defer { workspaceSidebarDropTargetsByPanelScopeId = saved }
        func target(_ name: String, scope: String) -> WorkspaceSidebarDropTarget {
            WorkspaceSidebarDropTarget(
                kind: .workspace(name),
                rect: Rect(topLeftX: 0, topLeftY: 0, width: 100, height: 50),
                monitorScopeId: scope,
            )
        }
        workspaceSidebarDropTargetsByPanelScopeId = [
            "scope-a": [target("one", scope: "scope-a")],
            "scope-b": [target("two", scope: "scope-b")],
        ]
        XCTAssertEqual(workspaceSidebarDropTargets.count, 2)
        // Second read is the cached flattening; a republish must replace it.
        XCTAssertEqual(workspaceSidebarDropTargets.count, 2)
        workspaceSidebarDropTargetsByPanelScopeId["scope-a"] = [
            target("one", scope: "scope-a"), target("three", scope: "scope-a"),
        ]
        XCTAssertEqual(workspaceSidebarDropTargets.count, 3)
        workspaceSidebarDropTargetsByPanelScopeId.removeValue(forKey: "scope-b")
        XCTAssertEqual(workspaceSidebarDropTargets.count, 2)
    }

    func testHintClusterTitlesAndLayersMatchPreviousDerivation() throws {
        let parsed = parseConfig("""
            [mode.main.binding]
            alt-1 = 'workspace 1'
            [mode.leader.binding]
            w-left = 'focus left'
            w-t = 'layout floating tiling'
            m-1 = 'move-node-to-workspace 1'
            m-2 = 'move-node-to-workspace 2'
            x-1 = 'workspace 1'
            x-t = 'layout floating tiling'
            g-w-1 = 'workspace 1'
            g-w-2 = 'workspace 2'
            g-1 = 'workspace 1'
            """)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors.map(\.description))")
        let leader = try XCTUnwrap(parsed.config.modes["leader"])
        func prefix(_ notation: String) throws -> Key {
            try XCTUnwrap(leader.sequenceBindings.values.compactMap(\.prefix).first { $0.toString() == notation })
        }
        XCTAssertEqual(ModeHintPanel.clusterTitle(for: leader, path: [try prefix("w")]), "Window")
        XCTAssertEqual(ModeHintPanel.clusterTitle(for: leader, path: [try prefix("m")]), "Move window")
        XCTAssertNil(ModeHintPanel.clusterTitle(for: leader, path: [try prefix("x")]))
        XCTAssertEqual(ModeHintPanel.clusterTitle(for: leader, path: [try prefix("g")]), "Go to workspace")

        let rootRows = ModeHintPanel.hintGroups(for: leader).flatMap(\.rows)
        XCTAssertEqual(rootRows.map { $0.notation }, ["G", "M", "W", "X"], "\(rootRows)")
        XCTAssertEqual(
            rootRows.map { $0.command },
            ["Go to workspace ›", "Move window ›", "Window ›", "X ›"],
            "\(rootRows)",
        )

        // Deeper branch under G derives its title from the bindings below it.
        let gLayer = ModeHintPanel.nextLayerRows(for: leader, path: [try prefix("g")])
        XCTAssertEqual(gLayer.map { $0.notation }, ["1", "W ›"], "\(gLayer)")
        XCTAssertTrue(gLayer.contains { $0.notation == "W ›" && $0.command == "Go to workspace" }, "\(gLayer)")

        // Exact bindings in a layer show their own command.
        let wLayer = ModeHintPanel.nextLayerRows(for: leader, path: [try prefix("w")])
        XCTAssertTrue(
            wLayer.contains { $0.notation == "T" && $0.command == "layout floating tiling" },
            "\(wLayer)",
        )
    }
}
