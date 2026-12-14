@testable import AppBundle
import Common
import XCTest

@MainActor
final class ScratchpadCommandTest: XCTestCase {
    func testMenuAndBindingCommandsParse() throws {
        for action in ScratchpadCmdArgs.Action.allCases {
            let command = try XCTUnwrap(parseCommand("scratchpad \(action.rawValue)").cmdOrNil as? ScratchpadCommand)
            XCTAssertEqual(command.args.action.val.rawValue, action.rawValue)
        }
        XCTAssertNotNil(parseCommand("scratchpad").errorOrNil)
        XCTAssertNotNil(parseCommand("scratchpad invalid").errorOrNil)
        XCTAssertNotNil(parseCommand("scratchpad toggle --window-id 42").errorOrNil)
        XCTAssertNotNil(parseCommand("scratchpad return --window-id 42").errorOrNil)
    }

    func testDoctorWarnsWhenEnabledWithoutBindingOrBoundWhileDisabled() {
        let enabled = parseConfig("config-version = 2\nscratchpad-enabled = true")
        XCTAssertTrue(enabled.errors.isEmpty)
        XCTAssertTrue(configWarnings(enabled.config).contains { $0.contains("no binding runs a scratchpad") })

        let bound = parseConfig("config-version = 2\n[mode.main.binding]\n    alt-shift-s = 'scratchpad toggle'")
        XCTAssertTrue(bound.errors.isEmpty)
        XCTAssertTrue(configWarnings(bound.config).contains { $0.contains("scratchpad-enabled is off") })

        let wired = parseConfig("config-version = 2\nscratchpad-enabled = true\n[mode.main.binding]\n    alt-shift-s = 'scratchpad toggle'")
        XCTAssertTrue(wired.errors.isEmpty)
        XCTAssertFalse(configWarnings(wired.config).contains { $0.contains("scratchpad") })
    }

    func testDefaultBindingInjectedWhenEnabledUnboundAndChordFree() {
        let parsed = parseConfig("config-version = 2\nscratchpad-enabled = true\n[mode.main.binding]\n    alt-s = 'palette'")
        XCTAssertTrue(parsed.errors.isEmpty)
        let bindings = parsed.config.modes[mainModeId]?.bindings.values ?? [:].values
        let injected = bindings.first { $0.descriptionWithKeyNotation == "alt-shift-s" }
        XCTAssertTrue(injected?.commands.contains { $0 is ScratchpadCommand } == true)
        XCTAssertFalse(configWarnings(parsed.config).contains { $0.contains("scratchpad") })
    }

    func testDefaultBindingNeverOverridesTakenChord() {
        let parsed = parseConfig("config-version = 2\nscratchpad-enabled = true\n[mode.main.binding]\n    alt-shift-s = 'palette'")
        XCTAssertTrue(parsed.errors.isEmpty)
        let bindings = parsed.config.modes[mainModeId]?.bindings.values ?? [:].values
        XCTAssertFalse(bindings.contains { $0.commands.contains { $0 is ScratchpadCommand } })
        XCTAssertTrue(configWarnings(parsed.config).contains { $0.contains("alt-shift-s is already taken") })
    }

    func testDefaultBindingSkippedWhenBoundElsewhereOrDisabled() {
        let boundElsewhere = parseConfig("config-version = 2\nscratchpad-enabled = true\n[mode.main.binding]\n    alt-p = 'scratchpad stash'")
        XCTAssertTrue(boundElsewhere.errors.isEmpty)
        let boundBindings = boundElsewhere.config.modes[mainModeId]?.bindings.values ?? [:].values
        XCTAssertFalse(boundBindings.contains { $0.descriptionWithKeyNotation == "alt-shift-s" })

        let disabled = parseConfig("config-version = 2\n[mode.main.binding]\n    alt-s = 'palette'")
        XCTAssertTrue(disabled.errors.isEmpty)
        let disabledBindings = disabled.config.modes[mainModeId]?.bindings.values ?? [:].values
        XCTAssertFalse(disabledBindings.contains { $0.commands.contains { $0 is ScratchpadCommand } })
    }

    func testShortcutCatalogListsScratchpadCommands() {
        let section = buildShortcutSections().first { $0.id == "managed-scratchpad" }
        XCTAssertEqual(section?.actions.map(\.commandScript),
                       ["scratchpad stash", "scratchpad toggle", "scratchpad tile-here", "scratchpad return"])
    }
}
