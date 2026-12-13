@testable import AppBundle
import XCTest
import Common

final class ShortcutSettingsConfigEditsTest: XCTestCase {
    @MainActor
    func testSidebarDisplayModesSaveBothFlagsTogether() {
        for mode in [SettingsSidebarDisplayMode.compact, .autoHide, .expanded] {
            let text = applyingSettingsConfigEdits(mode.edits, to: "[workspace-sidebar]\nalways-expanded = true\nauto-hide = true\n")
            let parsed = parseConfig(text)
            XCTAssertTrue(parsed.errors.isEmpty)
            XCTAssertEqual(parsed.config.workspaceSidebar.alwaysExpanded, mode == .expanded)
            XCTAssertEqual(parsed.config.workspaceSidebar.autoHide, mode == .autoHide)
            XCTAssertEqual(SettingsSidebarDisplayMode(parsed.config.workspaceSidebar), mode)
        }
    }

    @MainActor
    func testGapEditsPreservePerMonitorOverrides() {
        let overrides: [PerMonitorValue<Int>] = [
            .init(description: .main, value: 12), .init(description: .secondary, value: 20),
            .init(description: .sequenceNumber(3), value: 24),
            .init(description: parseMonitorDescription("External \"Panel\"").getOrNil()!, value: 30),
        ]
        let rendered = settingsGapValue(.perMonitor(overrides, default: 8), replacingDefaultWith: 16)
        let parsed = parseConfig("[gaps]\ninner.horizontal = \(rendered)\n")
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        XCTAssertEqual(parsed.config.gaps.inner.horizontal, .perMonitor(overrides, default: 16))
        XCTAssertEqual(settingsGapValue(.constant(8), replacingDefaultWith: 16), "16")
    }

    func testCommaSeparatedListsIgnoreEmptyItemsAndAcceptNewlines() {
        XCTAssertEqual(tomlCommaSeparatedStringArray("1, 2,\n 3,, "), "[\"1\", \"2\", \"3\"]")
        XCTAssertEqual(tomlCommaSeparatedStringArray(""), "[]")
    }

    func testColorValidationMatchesConfigParser() {
        for value in ["#E1E3E4", "#E1E3E480", "#abcdef", "abcdef", "#XYZXYZ", "#123", "", "accent", "Accent", "accents"] {
            XCTAssertEqual(settingsHexColorError(value) == nil, normalizedWindowBorderColor(value) != nil, value)
        }
    }

    func testCommandArraysPreserveCommasAndEscapeQuotes() {
        XCTAssertEqual(tomlStringArray("exec-and-forget echo a,b\nworkspace \"two\""),
            "[\"exec-and-forget echo a,b\", \"workspace \\\"two\\\"\"]")
    }

    func testUpdateModeBindingConfigAddsMissingSection() {
        let updated = updateModeBindingConfig(
            in: """
            start-at-login = true
            """,
            modeName: "main",
            tableKey: "binding",
            managedCommands: ["focus left"],
            assignments: ["alt-h": "focus left"]
        )

        XCTAssertTrue(updated.contains("[mode.main.binding]"))
        XCTAssertTrue(updated.contains("alt-h = \"focus left\""))
    }

    func testUpdateModeBindingConfigReplacesManagedBindingsAndPreservesCustomOnes() {
        let updated = updateModeBindingConfig(
            in: """
            [mode.main.binding]
            alt-h = "focus left"
            alt-l = "focus right"
            cmd-shift-x = "exec-and-forget open -a Xcode"
            """,
            modeName: "main",
            tableKey: "binding",
            managedCommands: ["focus left", "focus right"],
            assignments: ["alt-left": "focus left"]
        )

        XCTAssertTrue(updated.contains("alt-left = \"focus left\""))
        XCTAssertFalse(updated.contains("alt-h = \"focus left\""))
        XCTAssertFalse(updated.contains("alt-l = \"focus right\""))
        XCTAssertTrue(updated.contains("cmd-shift-x = \"exec-and-forget open -a Xcode\""))
    }

    @MainActor
    func testUpdateCustomBindingConfigReplacesArrayEntriesWithoutDuplication() {
        let updated = updateCustomBindingConfig(
            in: """
            [mode.main.binding]
            alt-h = "focus left"
            cmd-x = ["focus left", "mode main"]
            """,
            tableKey: "binding",
            assignments: ["cmd-x": "focus left; mode main", "cmd-y": "palette"]
        )

        XCTAssertEqual(updated.components(separatedBy: "cmd-x").count - 1, 1)
        XCTAssertTrue(updated.contains("cmd-x = [\"focus left\", \"mode main\"]"))
        XCTAssertTrue(updated.contains("cmd-y = \"palette\""))
        XCTAssertTrue(updated.contains("alt-h = \"focus left\""))
        let parsed = parseConfig(updated)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
    }

    @MainActor
    func testUpdateCustomBindingConfigCreatesTapTableAndRemovesEmptyCustomRows() {
        let created = updateCustomBindingConfig(
            in: "start-at-login = true\n",
            tableKey: "binding-tap",
            assignments: ["right-cmd": "palette"]
        )
        XCTAssertTrue(created.contains("[mode.main.binding-tap]"))
        XCTAssertTrue(created.contains("right-cmd = \"palette\""))

        let emptied = updateCustomBindingConfig(
            in: created,
            tableKey: "binding-tap",
            assignments: [:],
            removingNotations: ["right-cmd"]
        )
        XCTAssertFalse(emptied.contains("right-cmd"))
        XCTAssertTrue(parseConfig(emptied).errors.isEmpty)
    }

    func testSplitConfigCommandScriptKeepsQuotedSemicolons() {
        XCTAssertEqual(splitConfigCommandScript("palette; mode main"), ["palette", "mode main"])
        XCTAssertEqual(splitConfigCommandScript("exec-and-forget echo 'a; b'"),
            ["exec-and-forget echo 'a; b'"])
        XCTAssertEqual(splitConfigCommandScript("exec-and-forget echo \"a; b\"; palette"),
            ["exec-and-forget echo \"a; b\"", "palette"])
        XCTAssertEqual(splitConfigCommandScript("exec-and-forget open -a 'Visual Studio Code'"),
            ["exec-and-forget open -a 'Visual Studio Code'"])
        XCTAssertTrue(configCommandScriptParses("exec-and-forget echo 'a; b'; palette"))
        XCTAssertFalse(configCommandScriptParses("palette; not-a-command"))
    }

    @MainActor
    func testUpdateCustomBindingConfigKeepsQuotedSemicolonInOneCommand() {
        let updated = updateCustomBindingConfig(
            in: "[mode.main.binding]\n",
            tableKey: "binding",
            assignments: ["cmd-x": "exec-and-forget echo 'a; b'"]
        )
        XCTAssertTrue(updated.contains("cmd-x = \"exec-and-forget echo 'a; b'\""), updated)
        let parsed = parseConfig(updated)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        XCTAssertEqual(parsed.config.modes[mainModeId]?.bindings.values.first?.commands.count, 1)
    }

    @MainActor
    func testUpdateCustomBindingConfigLeavesUntouchedRowsVerbatim() {
        // Only the changed row is passed in; the array entry with shell
        // syntax in its script must survive byte-for-byte instead of being
        // re-rendered from its display text.
        let original = """
            [mode.main.binding]
            cmd-x = ["exec-and-forget echo a; palette", "mode main"]
            alt-y = "palette"
            """
        let updated = updateCustomBindingConfig(
            in: original,
            tableKey: "binding",
            assignments: ["alt-y": "focus left"]
        )
        XCTAssertTrue(updated.contains("cmd-x = [\"exec-and-forget echo a; palette\", \"mode main\"]"), updated)
        XCTAssertTrue(updated.contains("alt-y = \"focus left\""), updated)
        XCTAssertTrue(parseConfig(updated).errors.isEmpty)
    }

    func testCanonicalBindingNotationCollapsesEquivalentSpellings() {
        XCTAssertEqual(canonicalBindingNotation("hyper-a"), "alt-ctrl-cmd-shift-a")
        XCTAssertEqual(canonicalBindingNotation("alt-ctrl-cmd-shift-a"), "alt-ctrl-cmd-shift-a")
        XCTAssertEqual(canonicalBindingNotation("meh-a"), "alt-ctrl-shift-a")
        XCTAssertEqual(canonicalBindingNotation("shift-alt-a"), canonicalBindingNotation("alt-shift-a"))
        // Taps and sequences are not chords and keep their spelling.
        XCTAssertEqual(canonicalBindingNotation("right-cmd"), "right-cmd")
        XCTAssertEqual(canonicalBindingNotation("g-w"), "g-w")
    }

    func testInferWorkspaceShortcutStatePrefersPatternAndExtractsOverrides() {
        let state = inferWorkspaceShortcutState(
            from: [
                "alt-1": "workspace 1",
                "alt-2": "workspace 2",
                "cmd-3": "workspace 3",
                "alt-shift-1": "move-node-to-workspace 1",
                "alt-shift-2": "move-node-to-workspace 2",
                "cmd-shift-3": "move-node-to-workspace 3",
            ],
            workspaceNumbers: ["1", "2", "3"]
        )

        XCTAssertEqual(state.switchModifiers, [.option])
        XCTAssertEqual(state.moveModifiers, [.option, .shift])
        XCTAssertEqual(state.switchOverrides, ["3": "cmd-3"])
        XCTAssertEqual(state.moveOverrides, ["3": "cmd-shift-3"])
    }
}
