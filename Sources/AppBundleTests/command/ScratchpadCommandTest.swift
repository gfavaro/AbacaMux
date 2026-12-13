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

    func testShortcutCatalogListsScratchpadCommands() {
        let section = buildShortcutSections().first { $0.id == "managed-scratchpad" }
        XCTAssertEqual(section?.actions.map(\.commandScript),
                       ["scratchpad stash", "scratchpad toggle", "scratchpad tile-here", "scratchpad return"])
    }
}
