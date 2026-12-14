@testable import AppBundle
import AppKit
import XCTest

/// ADR-020 in Settings: Cmd+W and Esc close the window like a Mac
/// window, without stealing Esc from search/text editing, a sheet, or
/// shortcut recording.
@MainActor
final class SettingsWindowCloseTest: WorkspaceTestCase {

    private func action(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        character: String? = nil,
        context: SettingsCloseKeyContext = SettingsCloseKeyContext()
    ) -> SettingsCloseKeyAction {
        settingsCloseKeyAction(
            keyCode: keyCode, modifierFlags: modifiers,
            character: character, context: context)
    }

    func testCmdWClosesEvenWhileEditing() {
        XCTAssertEqual(action(keyCode: 13, modifiers: [.command], character: "w"), .closeWindow)
        XCTAssertEqual(action(keyCode: 13, modifiers: [.command, .capsLock], character: "W"), .closeWindow)
        var editing = SettingsCloseKeyContext()
        editing.editing = .fieldEditor(hasText: true, hasMarkedText: false)
        XCTAssertEqual(action(keyCode: 13, modifiers: [.command], character: "w", context: editing),
                       .closeWindow, "Cmd+W is not text editing input")
        var recording = SettingsCloseKeyContext()
        recording.isRecordingShortcut = true
        XCTAssertEqual(action(keyCode: 13, modifiers: [.command], character: "w", context: recording),
                       .closeWindow, "MASShortcut passes Cmd+W through so the window closes")
    }

    func testCmdWVariantsPassThrough() {
        XCTAssertEqual(action(keyCode: 13, character: "w"), .passThrough, "plain w types")
        XCTAssertEqual(action(keyCode: 13, modifiers: [.command, .shift], character: "W"),
                       .passThrough, "Cmd+Shift+W is not Close")
        XCTAssertEqual(action(keyCode: 13, modifiers: [.command, .option], character: "w"), .passThrough)
        var sheet = SettingsCloseKeyContext()
        sheet.hasAttachedSheet = true
        XCTAssertEqual(action(keyCode: 13, modifiers: [.command], character: "w", context: sheet),
                       .passThrough, "a sheet owns the window until dismissed")
    }

    func testEscClosesWhenNothingElseClaimsIt() {
        XCTAssertEqual(action(keyCode: 53), .closeWindow)
        XCTAssertEqual(action(keyCode: 53, modifiers: [.capsLock]), .closeWindow)
        var emptyField = SettingsCloseKeyContext()
        emptyField.editing = .fieldEditor(hasText: false, hasMarkedText: false)
        XCTAssertEqual(action(keyCode: 53, context: emptyField), .closeWindow,
                       "second Esc, after the search cleared, closes")
        var document = SettingsCloseKeyContext()
        document.editing = .documentText(hasMarkedText: false)
        XCTAssertEqual(action(keyCode: 53, context: document), .closeWindow,
                       "the raw TOML editor never clears, so Esc closes")
    }

    func testEscDefersToEditingSheetAndRecording() {
        var searchWithText = SettingsCloseKeyContext()
        searchWithText.editing = .fieldEditor(hasText: true, hasMarkedText: false)
        XCTAssertEqual(action(keyCode: 53, context: searchWithText), .passThrough,
                       "first Esc clears the search field")
        var composing = SettingsCloseKeyContext()
        composing.editing = .fieldEditor(hasText: false, hasMarkedText: true)
        XCTAssertEqual(action(keyCode: 53, context: composing), .passThrough,
                       "Esc cancels IME composition first")
        var documentComposing = SettingsCloseKeyContext()
        documentComposing.editing = .documentText(hasMarkedText: true)
        XCTAssertEqual(action(keyCode: 53, context: documentComposing), .passThrough)
        var sheet = SettingsCloseKeyContext()
        sheet.hasAttachedSheet = true
        XCTAssertEqual(action(keyCode: 53, context: sheet), .passThrough)
        var recording = SettingsCloseKeyContext()
        recording.isRecordingShortcut = true
        XCTAssertEqual(action(keyCode: 53, context: recording), .passThrough,
                       "Esc cancels shortcut recording, it does not close Settings")
    }

    func testOtherKeysPassThrough() {
        XCTAssertEqual(action(keyCode: 36), .passThrough, "Return")
        XCTAssertEqual(action(keyCode: 53, modifiers: [.command]), .passThrough, "Cmd+Esc is not plain Esc")
        XCTAssertEqual(action(keyCode: 53, modifiers: [.option]), .passThrough)
        XCTAssertEqual(action(keyCode: 8, modifiers: [.command], character: "c"), .passThrough, "Cmd+C stays Edit menu")
    }

    func testFocusReturnDecision() {
        func decide(
            wasShown: Bool = true, appIsActive: Bool = true,
            recordedExists: Bool = true, recordedInFocused: Bool = true,
            currentExists: Bool = true, recordedApp: Bool = true
        ) -> SettingsFocusReturn {
            settingsFocusReturn(
                wasShown: wasShown, appIsActive: appIsActive,
                recordedWindowExists: recordedExists,
                recordedWindowInFocusedWorkspace: recordedInFocused,
                currentWindowExists: currentExists,
                recordedAppAvailable: recordedApp)
        }
        XCTAssertEqual(decide(), .recordedWindow, "back to who had focus before Settings")
        XCTAssertEqual(decide(recordedInFocused: false), .currentWindow,
                       "workspace moved on while Settings was open: stay in the current context")
        XCTAssertEqual(decide(recordedExists: false), .currentWindow)
        XCTAssertEqual(decide(recordedExists: false, currentExists: false), .recordedApp)
        XCTAssertEqual(decide(recordedExists: false, currentExists: false, recordedApp: false), .none)
        XCTAssertEqual(decide(wasShown: false), .none, "launch-suppression close never steals focus")
        XCTAssertEqual(decide(appIsActive: false), .none, "user already switched apps: do not fight it")
    }

    /// End to end against a real window: the controller consumes Cmd+W
    /// and Esc and closes; Esc first defers to a search field with text.
    func testControllerClosesRealSettingsWindow() throws {
        let window = NSWindow(
            contentRect: CGRect(x: -20000, y: -20000, width: 400, height: 300),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier(shortcutSettingsWindowId)
        window.isReleasedWhenClosed = false
        let search = NSSearchField(frame: CGRect(x: 20, y: 240, width: 200, height: 28))
        window.contentView?.addSubview(search)
        window.orderFront(nil)
        defer {
            window.close()
            ShortcutSettingsModel.shared.isWindowShown = false
            SettingsWindowCloseController.shared.resetRecordedReturnTargetForTests()
        }
        ShortcutSettingsModel.shared.isWindowShown = true
        let controller = SettingsWindowCloseController.shared

        func keyEvent(_ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags,
                      _ characters: String) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: keyCode))
        }

        // Search field with text: first Esc is the field's, not ours.
        XCTAssertTrue(window.makeFirstResponder(search))
        search.stringValue = "border"
        if let editor = window.firstResponder as? NSTextView {
            editor.string = "border"
        }
        XCTAssertEqual(settingsCloseKeyContext(window: window).editing,
                       .fieldEditor(hasText: true, hasMarkedText: false))
        XCTAssertFalse(controller.handleKeyDown(try keyEvent(53, [], "\u{1b}")))
        XCTAssertTrue(window.isVisible)

        // Cleared search: Esc closes.
        if let editor = window.firstResponder as? NSTextView {
            editor.string = ""
        }
        search.stringValue = ""
        XCTAssertTrue(controller.handleKeyDown(try keyEvent(53, [], "\u{1b}")))
        XCTAssertFalse(window.isVisible, "Esc closes Settings once the search is empty")

        // Reopen: Cmd+W closes, and the red-button path (performClose)
        // is enabled on a closable window.
        window.orderFront(nil)
        ShortcutSettingsModel.shared.isWindowShown = true
        XCTAssertTrue(window.styleMask.contains(.closable))
        XCTAssertTrue(controller.handleKeyDown(try keyEvent(13, [.command], "w")))
        XCTAssertFalse(window.isVisible, "Cmd+W closes Settings")

        // Keys for other windows are never consumed.
        let other = NSWindow(
            contentRect: CGRect(x: -20000, y: -20000, width: 100, height: 100),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        defer { other.close() }
        let otherEvent = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command],
            timestamp: 0, windowNumber: other.windowNumber, context: nil,
            characters: "w", charactersIgnoringModifiers: "w",
            isARepeat: false, keyCode: 13))
        ShortcutSettingsModel.shared.isWindowShown = true
        XCTAssertFalse(controller.handleKeyDown(otherEvent))
    }
}
