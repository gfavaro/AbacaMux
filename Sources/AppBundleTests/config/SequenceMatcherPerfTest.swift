@testable import AppBundle
import AppKit
import Common
import HotKey
import XCTest

/// The sequence matcher and the consuming taps run off a snapshot rebuilt by
/// `activateMode`; these pin the observable behaviour (arming, continuation,
/// invalid-step re-arm, direct-chord prefix, tap sync) to the pre-snapshot
/// semantics.
@MainActor final class SequenceMatcherPerfTest: XCTestCase {
    override func setUp() async throws {
        setUpWorkspacesForTests()
        let parsed = parseConfig("""
        [mode.main.binding]
        alt-space = 'mode leader'
        [mode.leader]
        exit-on-unbound-key = true
        [mode.leader.binding]
        esc = 'mode main'
        esc-h = 'focus left'
        g-w-1 = 'focus left'
        g-2 = 'focus right'
        h = 'focus left'
        """)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors.map(\.description))")
        config = parsed.config
        TrayMenuModel.shared.isEnabled = true
    }
    override func tearDown() async throws { resetHotKeys(); setUpWorkspacesForTests() }

    private func code(_ key: Key) -> Int64 { Int64(key.carbonKeyCode) }

    func testMatcherArmsAdvancesAndRearmsAfterInvalidStep() async throws {
        try await activateMode("leader")
        XCTAssertTrue(SideFilteredHotkeys.shared.isTapEnabled, "Sequences need the consuming tap")
        // Arm, then an invalid step is not consumed and forgets the prefix.
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.g), flags: [], isRepeat: false))
        XCTAssertFalse(handleSequenceKeyDown(keyCode: code(.x), flags: [], isRepeat: false))
        // The same invalid key re-arms when it is itself a prefix: g, then g
        // again (invalid continuation, valid new prefix), then 2 completes.
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.g), flags: [], isRepeat: false))
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.g), flags: [], isRepeat: false))
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.two), flags: [], isRepeat: false))
        // Multi-level continuation and Backspace stepping back.
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.g), flags: [], isRepeat: false))
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.w), flags: [], isRepeat: false))
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.delete), flags: [], isRepeat: false))
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.two), flags: [], isRepeat: false))
        // Modified keys and repeats never advance.
        XCTAssertFalse(handleSequenceKeyDown(keyCode: code(.g), flags: [.command], isRepeat: false))
        XCTAssertFalse(handleSequenceKeyDown(keyCode: code(.g), flags: [], isRepeat: true))
    }

    func testArmingPrefixWithDirectBindingIsLeftUnconsumed() async throws {
        try await activateMode("leader")
        // esc arms esc-h but also has a direct `esc = 'mode main'` chord, so
        // the tap must not eat it.
        XCTAssertFalse(handleSequenceKeyDown(keyCode: code(.escape), flags: [], isRepeat: false))
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.h), flags: [], isRepeat: false))
    }

    func testExitOnUnboundKeyKeepsBoundPrefixAndContinuationKeys() async throws {
        try await activateMode("leader")
        XCTAssertFalse(exitModeForUnboundKey(keyCode: code(.h), flags: []), "Bound key")
        XCTAssertFalse(exitModeForUnboundKey(keyCode: code(.g), flags: []), "Sequence prefix")
        XCTAssertTrue(handleSequenceKeyDown(keyCode: code(.g), flags: [], isRepeat: false))
        XCTAssertFalse(exitModeForUnboundKey(keyCode: code(.w), flags: []), "Valid continuation")
        XCTAssertFalse(exitModeForUnboundKey(keyCode: code(.delete), flags: []), "Backspace mid-sequence")
    }

    func testTapSyncsWithMode() async throws {
        try await activateMode("main")
        XCTAssertFalse(SideFilteredHotkeys.shared.isTapEnabled,
                       "Plain main mode needs no consuming tap")
        try await activateMode("leader")
        XCTAssertTrue(SideFilteredHotkeys.shared.isTapEnabled)
        try await activateMode("main")
        XCTAssertFalse(SideFilteredHotkeys.shared.isTapEnabled)
    }

    func testIdenticalConfigTextParsesToSameResult() {
        let text = "[mode.main.binding]\nalt-1 = 'workspace 1'\n"
        let first = parseConfig(text)
        var mutated = first.config
        mutated.modes = [:]
        let second = parseConfig(text)
        XCTAssertTrue(second.errors.isEmpty)
        XCTAssertEqual(Set(second.config.modes.keys), ["main"],
                       "Mutating a returned copy must not disturb the cached parse")
    }
}
