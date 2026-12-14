@testable import AppBundle
import Common
import XCTest

@MainActor
final class WindowRuleDeclarativeTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }
    override func tearDown() async throws { setUpWorkspacesForTests() }

    func testDeclarativeKeysParseWithoutRun() {
        let parsed = parseConfig("""
        config-version = 2
        persistent-workspaces = ['mail']
        [[on-window-detected]]
        if.app-id = 'com.example.chat'
        sticky = true
        [[on-window-detected]]
        if.app-id = 'com.example.junk'
        ignore = true
        [[on-window-detected]]
        if.app-id = 'com.example.mail'
        workspace = 'mail'
        float = true
        """)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        XCTAssertEqual(parsed.config.onWindowDetected.count, 3)
        XCTAssertEqual(parsed.config.onWindowDetected[0].declarativeSummary, ["sticky"])
        XCTAssertEqual(parsed.config.onWindowDetected[1].declarativeSummary, ["ignore"])
        XCTAssertEqual(parsed.config.onWindowDetected[2].declarativeSummary, ["workspace mail", "float"])
        XCTAssertTrue(placementRuleWarnings(parsed.config).isEmpty,
                      "routing to a named persistent workspace is the fixed target")
    }

    func testRoutingToNonPersistentWarnsAndLegacyRunStillParses() {
        let parsed = parseConfig("""
        [[on-window-detected]]
        workspace = 'dynamic'
        [[on-window-detected]]
        workspace = '3'
        [[on-window-detected]]
        run = 'layout floating'
        """)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        let warnings = placementRuleWarnings(parsed.config)
        XCTAssertEqual(warnings.count, 2)
        XCTAssertTrue(warnings[0].contains("persistent-workspaces"))
        XCTAssertTrue(warnings[1].contains("numeric display position"))
    }

    func testIgnoreCombinationAndEmptyRuleRejected() {
        XCTAssertFalse(parseConfig("[[on-window-detected]]\nignore = true\nfloat = true").errors.isEmpty)
        XCTAssertFalse(parseConfig("[[on-window-detected]]\nif.app-id = 'x'").errors.isEmpty)
    }

    func testStickyCarriesAcrossWorkspaceSwitchAndIgnoreParks() async throws {
        let first = focus.workspace
        let sticky = TestWindow.new(id: 41, parent: first.rootTilingContainer)
        var callback = WindowDetectedCallback()
        callback.sticky = true
        let ignored = try await applyDeclarativeWindowRule(callback, to: sticky, isDialog: false)
        XCTAssertFalse(ignored)
        XCTAssertTrue(sticky.isSticky)
        XCTAssertTrue(sticky.isFloating)

        let second = Workspace.get(byName: "second-sticky-test")
        carryStickyWindows(from: first, to: second)
        XCTAssertTrue(sticky.nodeWorkspace === second, "sticky float follows the switch")
        XCTAssertFalse(first.floatingWindows.contains { $0 === sticky })

        let junk = TestWindow.new(id: 42, parent: second.rootTilingContainer)
        var ignoreCallback = WindowDetectedCallback()
        ignoreCallback.ignore = true
        let becameIgnored = try await applyDeclarativeWindowRule(ignoreCallback, to: junk, isDialog: false)
        XCTAssertTrue(becameIgnored)
        XCTAssertTrue(junk.isIgnoredByRule)
        XCTAssertTrue(junk.parent is MacosPopupWindowsContainer)

        // A dialog is never ignored or routed.
        let dialog = TestWindow.new(id: 43, parent: second.rootTilingContainer)
        let dialogIgnored = try await applyDeclarativeWindowRule(ignoreCallback, to: dialog, isDialog: true)
        XCTAssertFalse(dialogIgnored)
        XCTAssertFalse(dialog.isIgnoredByRule)
    }

    func testCtlStickyIgnoreParse() {
        XCTAssertTrue(parseCommand("ctl sticky").cmdOrNil is CtlCommand)
        XCTAssertTrue(parseCommand("ctl ignore").cmdOrNil is CtlCommand)
    }
}
