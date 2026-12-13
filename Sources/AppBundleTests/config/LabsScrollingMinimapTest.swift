@testable import AppBundle
import Common
import XCTest

@MainActor
final class LabsScrollingMinimapTest: WorkspaceTestCase {
    private func parsed(_ toml: String) -> Config {
        let result = parseConfig("config-version = 2\n" + toml)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
        return result.config
    }

    func testOffByDefaultAndSwipeAloneDoesNotEnableIt() {
        XCTAssertFalse(parsed("").labsScrollingMinimapEnabled)
        // The starter ships workspace-swipe on; counting it would enable
        // Labs for every new config.
        XCTAssertFalse(parsed("[workspace-swipe]\nenabled = true\n").labsScrollingMinimapEnabled)
    }

    func testExistingScrollingUseKeepsItOn() {
        let bindings = """
        [mode.main.binding]
            alt-r = 'scrolling-width next'
            alt-ctrl-m = 'scrolling-minimap'
            w-l-s = 'workspace-layout scrolling'
        [workspace-swipe]
        enabled = true
        """
        XCTAssertTrue(parsed(bindings).labsScrollingMinimapEnabled)
        XCTAssertTrue(parsed("default-root-container-layout = 'scrolling'").labsScrollingMinimapEnabled)
        XCTAssertTrue(parsed("[scrolling]\ncolumn-width = 0.5").labsScrollingMinimapEnabled)
        XCTAssertTrue(parsed("[workspace.Code]\nlayout = 'scrolling'").labsScrollingMinimapEnabled)
    }

    func testExplicitKeyWinsBothWays() {
        XCTAssertTrue(parsed("[labs]\nscrolling-minimap = true").labsScrollingMinimapEnabled)
        let off = parsed("""
        [labs]
        scrolling-minimap = false
        [mode.main.binding]
            alt-r = 'scrolling-width next'
        """)
        XCTAssertFalse(off.labsScrollingMinimapEnabled)
        let warnings = configWarnings(off)
        XCTAssertTrue(warnings.contains { $0.contains("[labs] scrolling-minimap is off") }, "\(warnings)")
    }

    func testCommandsFailClearlyWhenOff() async throws {
        config.labsScrollingMinimapEnabled = false
        for text in ["workspace-layout scrolling", "scrolling-minimap", "scrolling-pan left"] {
            let result = try await XCTUnwrap(parseCommand(text).cmdOrDie).run(.defaultEnv, .emptyStdin)
            XCTAssertNotEqual(result.exitCode, 0, text)
            XCTAssertTrue(result.stderr.joined().contains("Labs"), "\(text): \(result.stderr)")
        }
        XCTAssertFalse(workspaceSwipeGestureEnabled)
    }
}
