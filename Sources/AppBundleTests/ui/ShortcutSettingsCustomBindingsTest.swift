@testable import AppBundle
import Common
import XCTest

@MainActor
final class ShortcutSettingsCustomBindingsTest: WorkspaceTestCase {
    /// In-memory config file plus a model over it, like the go-shortcut
    /// fixture: edits transform the captured text, reloads reparse it
    /// into `config`.
    private struct Fixture {
        let model: ShortcutSettingsModel
        let text: () -> String
        let setText: (String) -> Void
        let editCount: () -> Int
        let setFailuresRemaining: (Int) -> Void
    }

    private func makeFixture(_ initialText: String) -> Fixture {
        var text = initialText
        var editCount = 0
        var failuresRemaining = 0
        config = parseConfig(text).config
        let model = ShortcutSettingsModel(configAccess: SettingsConfigAccess(edit: { transform in
            editCount += 1
            if failuresRemaining > 0 {
                failuresRemaining -= 1
                throw SettingsDisplayError("Test write failure")
            }
            text = try transform(text)
            return URL(filePath: "/unused-custom-bindings-test-config")
        }, reload: { _ in
            config = parseConfig(text).config
            return true
        }), drafts: SettingsDraftStore())
        return Fixture(
            model: model,
            text: { text },
            setText: { text = $0 },
            editCount: { editCount },
            setFailuresRemaining: { failuresRemaining = $0 },
        )
    }

    private func drain(_ fixture: Fixture) async {
        let done = expectation(description: "binding saves drained")
        fixture.model.saveQueue.enqueue { done.fulfill() }
        await fulfillment(of: [done], timeout: 5)
    }

    func testBackToBackCustomAddsBothSurvive() async {
        let fixture = makeFixture("[mode.main.binding]\nalt-1 = \"workspace 1\"\n")
        // No drain between the edits: the second must compose with the
        // first instead of writing a snapshot taken before it landed.
        fixture.model.addCustomBinding(notation: "alt-x", command: "palette", kind: .chord)
        fixture.model.addCustomBinding(notation: "alt-y", command: "focus left", kind: .chord)
        await drain(fixture)
        XCTAssertTrue(fixture.text().contains("alt-x = \"palette\""), fixture.text())
        XCTAssertTrue(fixture.text().contains("alt-y = \"focus left\""), fixture.text())
        XCTAssertNil(fixture.model.errorMessage)
    }

    func testBackToBackModeEditsBothSurvive() async throws {
        let fixture = makeFixture("""
            [mode.leader]
            timeout-ms = 1000
            [mode.leader.binding]
            q = "close"
            """)
        let quit = try XCTUnwrap(fixture.model.modeInfos().first?.chords.first)
        fixture.model.setModeBindingCommand(modeName: "leader", summary: quit, command: "focus left", kind: .chord)
        fixture.model.addModeBinding(modeName: "leader", notation: "alt-k", command: "focus up", kind: .chord)
        await drain(fixture)
        XCTAssertTrue(fixture.text().contains("q = \"focus left\""), fixture.text())
        XCTAssertTrue(fixture.text().contains("alt-k = \"focus up\""), fixture.text())
        XCTAssertNil(fixture.model.errorMessage)
    }

    func testAddCustomBindingRejectsCuratedAndWorkspaceChords() async {
        let fixture = makeFixture("""
            [mode.main.binding]
            alt-h = "focus left"
            alt-1 = "workspace 1"
            """)
        fixture.model.addCustomBinding(notation: "alt-h", command: "palette", kind: .chord)
        XCTAssertEqual(fixture.model.errorMessage, "'alt-h' is already used by Focus Left.")
        fixture.model.addCustomBinding(notation: "alt-1", command: "palette", kind: .chord)
        XCTAssertEqual(fixture.model.errorMessage, "'alt-1' is already used by 'workspace 1'.")
        await drain(fixture)
        XCTAssertFalse(fixture.text().contains("palette"), fixture.text())
    }

    func testAddCustomBindingRejectsEquivalentNotationSpellings() async {
        let fixture = makeFixture("""
            [mode.main.binding]
            hyper-a = "exec-and-forget open -a Safari"
            alt-shift-b = "exec-and-forget open -a Finder"
            """)
        fixture.model.addCustomBinding(notation: "alt-ctrl-cmd-shift-a", command: "focus right", kind: .chord)
        XCTAssertNotNil(fixture.model.errorMessage)
        fixture.model.addCustomBinding(notation: "shift-alt-b", command: "focus right", kind: .chord)
        XCTAssertNotNil(fixture.model.errorMessage)
        await drain(fixture)
        XCTAssertFalse(fixture.text().contains("focus right"), fixture.text())
        XCTAssertTrue(fixture.text().contains("hyper-a = \"exec-and-forget open -a Safari\""), fixture.text())
    }

    func testChordCannotTakeASequencePrefix() async throws {
        let fixture = makeFixture("""
            [mode.main.binding]
            g-w = "workspace 1"
            [mode.leader]
            timeout-ms = 1000
            [mode.leader.binding]
            g-w = "close"
            q = "close"
            """)
        fixture.model.addCustomBinding(notation: "g", command: "palette", kind: .chord)
        XCTAssertEqual(fixture.model.errorMessage, "'g' starts the sequence 'g-w'.")
        fixture.model.addModeBinding(modeName: "leader", notation: "g", command: "palette", kind: .chord)
        XCTAssertEqual(fixture.model.errorMessage, "'g' starts the sequence 'g-w' in mode leader.")
        let quit = try XCTUnwrap(fixture.model.modeInfos().first?.chords.first { $0.notation == "q" })
        fixture.model.setModeBindingNotation(modeName: "leader", summary: quit, newNotation: "g", kind: .chord)
        XCTAssertEqual(fixture.model.errorMessage, "'g' starts the sequence 'g-w' in mode leader.")
        await drain(fixture)
        XCTAssertFalse(fixture.text().contains("palette"), fixture.text())
    }

    func testOnSavedRunsOnlyAfterTheSaveLands() async {
        let fixture = makeFixture("[mode.main.binding]\n")
        var savedCount = 0
        fixture.model.addCustomBinding(notation: "alt-x", command: "not-a-command", kind: .chord) { savedCount += 1 }
        XCTAssertNotNil(fixture.model.errorMessage)
        await drain(fixture)
        XCTAssertEqual(savedCount, 0, "validation failure must not clear the add fields")

        fixture.setFailuresRemaining(1)
        fixture.model.addCustomBinding(notation: "alt-x", command: "palette", kind: .chord) { savedCount += 1 }
        await drain(fixture)
        XCTAssertEqual(savedCount, 0, "a failed write must not clear the add fields")
        XCTAssertNotNil(fixture.model.errorMessage)

        fixture.model.retrySettingsSave?()
        await drain(fixture)
        XCTAssertEqual(savedCount, 1, "the retry landing is the save succeeding")
        XCTAssertTrue(fixture.text().contains("alt-x = \"palette\""), fixture.text())
    }

    func testRetryReappliesToCurrentStateInsteadOfStaleSnapshot() async {
        let fixture = makeFixture("[mode.main.binding]\nalt-y = \"exec-and-forget echo a\"\n")
        fixture.setFailuresRemaining(1)
        fixture.model.addCustomBinding(notation: "alt-x", command: "palette", kind: .chord)
        await drain(fixture)
        XCTAssertNotNil(fixture.model.retrySettingsSave)
        // The config changes underneath the failed save before the retry.
        fixture.setText("[mode.main.binding]\nalt-y = \"exec-and-forget echo b\"\nalt-z = \"exec-and-forget echo c\"\n")
        config = parseConfig(fixture.text()).config
        fixture.model.reload()
        fixture.model.retrySettingsSave?()
        await drain(fixture)
        XCTAssertTrue(fixture.text().contains("alt-x = \"palette\""), fixture.text())
        XCTAssertTrue(fixture.text().contains("alt-y = \"exec-and-forget echo b\""), fixture.text())
        XCTAssertTrue(fixture.text().contains("alt-z = \"exec-and-forget echo c\""), fixture.text())
    }

    func testEditingOneBindingLeavesOtherRowsVerbatim() async throws {
        let fixture = makeFixture("""
            [mode.main.binding]
            cmd-x = ["exec-and-forget echo a; palette", "mode main"]
            alt-y = "exec-and-forget open -a Safari"
            """)
        let row = try XCTUnwrap(fixture.model.customBindings(kind: .chord).first { $0.notation == "alt-y" })
        fixture.model.setCustomBindingCommand("focus left", for: row, kind: .chord)
        await drain(fixture)
        XCTAssertTrue(
            fixture.text().contains("cmd-x = [\"exec-and-forget echo a; palette\", \"mode main\"]"),
            fixture.text(),
        )
        XCTAssertTrue(fixture.text().contains("alt-y = \"focus left\""), fixture.text())
    }

    func testResubmittingUnchangedCommandWritesNothing() async throws {
        let fixture = makeFixture("""
            [mode.main.binding]
            cmd-x = "exec-and-forget echo a; palette"
            """)
        let row = try XCTUnwrap(fixture.model.customBindings(kind: .chord).first)
        fixture.model.setCustomBindingCommand(row.command, for: row, kind: .chord)
        await drain(fixture)
        XCTAssertEqual(fixture.editCount(), 0, "an unchanged command must not rewrite the table")
        XCTAssertTrue(fixture.text().contains("cmd-x = \"exec-and-forget echo a; palette\""), fixture.text())
        XCTAssertNil(fixture.model.errorMessage)
    }

    func testSearchHelperSeesCustomAndModeMatches() {
        let fixture = makeFixture("""
            [mode.main.binding]
            alt-x = "exec-and-forget open -a Safari"
            [mode.leader]
            timeout-ms = 1000
            [mode.leader.binding]
            g-w = "close"
            """)
        XCTAssertTrue(shortcutSearchHasCustomOrModeMatches(query: "safari", model: fixture.model))
        XCTAssertTrue(shortcutSearchHasCustomOrModeMatches(query: "g-w", model: fixture.model))
        XCTAssertFalse(shortcutSearchHasCustomOrModeMatches(query: "zzz-no-match", model: fixture.model))
        XCTAssertFalse(shortcutSearchHasCustomOrModeMatches(query: "", model: fixture.model))
    }
}
