@testable import AppBundle
import Common
import XCTest

@MainActor
final class PlacementRuleWarningsTest: XCTestCase {
    private func warnings(_ toml: String) -> [String] {
        let parsed = parseConfig("config-version = 2\n" + toml)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        return placementRuleWarnings(parsed.config)
    }

    func testWarnsWhenTargetIsNotPersistent() {
        let result = warnings("""
        [[on-window-detected]]
        if.app-id = 'com.meta.endo'
        run = 'move-node-to-workspace 1'
        """)
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].contains("com.meta.endo"))
        XCTAssertTrue(result[0].contains("persistent-workspaces"))
    }

    func testWarnsForNumericTargetEvenWhenPersistent() {
        // Numeric targets resolve positionally first (ADR-017), so pinning
        // the number in persistent-workspaces does not pin the rule.
        let result = warnings("""
        persistent-workspaces = ['1']
        [[on-window-detected]]
        if.app-id = 'com.meta.endo'
        run = 'move-node-to-workspace 1'
        """)
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].contains("display position"), result[0])
    }

    func testNoWarningWhenNamedTargetIsPersistent() {
        let result = warnings("""
        persistent-workspaces = ['Code']
        [[on-window-detected]]
        if.app-id = 'com.meta.endo'
        run = 'move-node-to-workspace Code'
        """)
        XCTAssertTrue(result.isEmpty)
    }

    func testWarnsForRelocationBeyondPlacement() {
        for command in ["move-node-to-project next", "move-node-to-monitor main", "workspace Code"] {
            let result = warnings("""
            persistent-workspaces = ['Code']
            [[on-window-detected]]
            run = '\(command)'
            """)
            XCTAssertEqual(result.count, 1, command)
            XCTAssertTrue(result[0].contains("restart restoration"), result[0])
        }
    }

    func testNoWarningForNonPlacementRule() {
        let result = warnings("""
        [[on-window-detected]]
        if.app-id = 'com.apple.findmy'
        run = 'layout floating'
        """)
        XCTAssertTrue(result.isEmpty)
    }

    func testWarnsForRelativeTarget() {
        let result = warnings("""
        persistent-workspaces = ['1', '2']
        [[on-window-detected]]
        run = 'move-node-to-workspace next'
        """)
        XCTAssertEqual(result.count, 1)
    }

    private func configWarningsFor(_ toml: String) -> [String] {
        let parsed = parseConfig("config-version = 2\n" + toml)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        return configWarnings(parsed.config)
    }

    func testWarnsForUnknownModeReferences() {
        let result = configWarningsFor("""
        [mode.main.binding]
        alt-x = 'mode nope'
        [mode.leader.binding]
        esc = 'mode main'
        [mode.leader.binding-tap]
        left-alt = 'mode alsnope'
        """)
        XCTAssertEqual(result.count, 2, "\(result)")
        XCTAssertTrue(result.contains { $0.contains("'nope'") && $0.contains("does not exist") })
        XCTAssertTrue(result.contains { $0.contains("'alsnope'") })
    }

    func testWarnsForModeWithNoExit() {
        let trapped = configWarningsFor("""
        [mode.main.binding]
        alt-x = 'mode leader'
        [mode.leader.binding]
        h = 'focus left'
        """)
        XCTAssertEqual(trapped.count, 1, "\(trapped)")
        XCTAssertTrue(trapped[0].contains("no exit"))
        for exit in ["timeout-ms = 1000", "exit-on-unbound-key = true"] {
            let result = configWarningsFor("""
            [mode.main.binding]
            alt-x = 'mode leader'
            [mode.leader]
            \(exit)
            [mode.leader.binding]
            h = 'focus left'
            """)
            XCTAssertTrue(result.isEmpty, "\(exit): \(result)")
        }
        let withBinding = configWarningsFor("""
        [mode.main.binding]
        alt-x = 'mode leader'
        [mode.leader.binding]
        esc = 'mode main'
        """)
        XCTAssertTrue(withBinding.isEmpty, "\(withBinding)")
    }

    func testWarnsForNumericWorkspaceLabel() {
        let result = configWarningsFor("""
        [workspace-sidebar.workspace-labels]
        Code = '7'
        Mail = 'Inbox'
        """)
        XCTAssertEqual(result.count, 1, "\(result)")
        XCTAssertTrue(result[0].contains("ignored"))
    }

    func testExecOnWorkspaceChangeArgvWarnings() {
        let relative = parseConfig("config-version = 2\nexec-on-workspace-change = ['sketchybar', '--trigger']")
        XCTAssertTrue(relative.errors.isEmpty)
        XCTAssertTrue(configWarnings(relative.config).contains { $0.contains("not an absolute executable") })

        let missing = parseConfig("config-version = 2\nexec-on-workspace-change = ['/nonexistent/winmuxx-hook']")
        XCTAssertTrue(configWarnings(missing.config).contains { $0.contains("does not exist") })

        let ok = parseConfig("config-version = 2\nexec-on-workspace-change = ['/bin/sh', '-c', 'true']")
        XCTAssertFalse(configWarnings(ok.config).contains { $0.contains("exec-on-workspace-change") })

        let empty = parseConfig("config-version = 2\nexec-on-workspace-change = []")
        XCTAssertFalse(configWarnings(empty.config).contains { $0.contains("exec-on-workspace-change") })
    }
}
