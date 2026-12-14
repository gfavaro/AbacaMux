import AppKit
import MASShortcut

/// What a key press inside the Settings window should do (ADR-020: as
/// Mac-like as possible). `passThrough` leaves the event for whoever owns
/// it — the search field clearing itself, a sheet, the shortcut recorder.
enum SettingsCloseKeyAction: Equatable {
    case closeWindow
    case passThrough
}

/// The editing state Esc has to respect. A field editor (search or text
/// field) with text clears/cancels on the first Esc, as in System
/// Settings; the second Esc, with the field empty or no longer editing,
/// closes. A document editor (the raw TOML `TextEditor`) never clears, so
/// only IME composition defers Esc there.
enum SettingsEditingState: Equatable {
    case none
    case fieldEditor(hasText: Bool, hasMarkedText: Bool)
    case documentText(hasMarkedText: Bool)
}

struct SettingsCloseKeyContext: Equatable {
    var editing: SettingsEditingState = .none
    /// A shortcut recorder is capturing: plain Esc cancels recording
    /// (MASShortcut consumes it), while Cmd+W cancels recording and is
    /// deliberately passed through by MASShortcut so the window closes.
    var isRecordingShortcut = false
    /// A sheet or alert is attached: it owns Esc (and Cmd+W cannot close
    /// a window behind its sheet anyway).
    var hasAttachedSheet = false
}

/// Cmd+W closes like any Mac window, even while editing text. Esc closes
/// too, unless something inside the window has a prior claim on it (see
/// `SettingsCloseKeyContext`). Everything else passes through untouched.
func settingsCloseKeyAction(
    keyCode: UInt16,
    modifierFlags: NSEvent.ModifierFlags,
    character: String?,
    context: SettingsCloseKeyContext
) -> SettingsCloseKeyAction {
    if mapaCloseKey(keyCode: keyCode, modifierFlags: modifierFlags, character: character) {
        return context.hasAttachedSheet ? .passThrough : .closeWindow
    }
    let flags = modifierFlags.intersection([.command, .option, .control, .shift])
    guard keyCode == 53, flags.isEmpty || flags == [.shift] else { return .passThrough }
    if context.hasAttachedSheet || context.isRecordingShortcut { return .passThrough }
    switch context.editing {
        case .none:
            return .closeWindow
        case .fieldEditor(let hasText, let hasMarkedText):
            return hasText || hasMarkedText ? .passThrough : .closeWindow
        case .documentText(let hasMarkedText):
            return hasMarkedText ? .passThrough : .closeWindow
    }
}

/// Where keyboard focus goes when Settings closes. Settings is opened
/// from the tray, from Cmd+, in the Mapa, or at first run; in every case
/// the sensible return is the window that had focus before, falling back
/// to the currently focused window if workspaces moved on while Settings
/// was open, then to the previously frontmost app.
enum SettingsFocusReturn: Equatable {
    case recordedWindow
    case currentWindow
    case recordedApp
    case none
}

func settingsFocusReturn(
    wasShown: Bool,
    appIsActive: Bool,
    recordedWindowExists: Bool,
    recordedWindowInFocusedWorkspace: Bool,
    currentWindowExists: Bool,
    recordedAppAvailable: Bool
) -> SettingsFocusReturn {
    // The launch-suppression close (Settings was never shown) and a close
    // after the user already switched to another app must not steal focus.
    guard wasShown, appIsActive else { return .none }
    if recordedWindowExists, recordedWindowInFocusedWorkspace { return .recordedWindow }
    if currentWindowExists { return .currentWindow }
    if recordedAppAvailable { return .recordedApp }
    return .none
}

/// Owns the Settings window's close keys and focus return.
///
/// The window is a SwiftUI `Window` scene in an accessory app, so there
/// is no NSWindow subclass to override `keyDown`/`performKeyEquivalent`
/// on (the Mapa panel does exactly that). A local monitor scoped to the
/// Settings window is the AppKit equivalent: it sees keys before the
/// responder chain, which is what lets Esc close the window while still
/// deferring to a search field, sheet or shortcut recorder that has a
/// prior claim on it. The standard menu commands (restored in
/// `getShortcutSettingsWindow`) remain the visible, discoverable path;
/// this monitor makes the keys deterministic even when the accessory
/// app's menu bar is not on screen.
@MainActor
final class SettingsWindowCloseController {
    static let shared = SettingsWindowCloseController()

    private var keyMonitor: Any?
    private var closeObserver: NSObjectProtocol?
    private var recordedWindowId: UInt32?
    private var recordedAppPid: pid_t?

    /// Idempotent. Called on every explicit open request, before the
    /// window is presented, so the return target is who had focus
    /// before Settings took it. Re-opening an already shown window
    /// (Cmd+, again, tray while open) keeps the original target.
    func prepareForOpen(alreadyShown: Bool) {
        installIfNeeded()
        guard !alreadyShown else { return }
        recordedWindowId = focus.windowOrNil?.windowId
        let frontmostPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // From the Mapa, AbacaMux itself is frontmost; the recorded
        // window above is the return target then, not our own app.
        recordedAppPid = frontmostPid == NSRunningApplication.current.processIdentifier
            ? nil : frontmostPid
    }

    private func installIfNeeded() {
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                // Local monitors run on the main thread.
                let consumed = MainActor.assumeIsolated {
                    SettingsWindowCloseController.shared.handleKeyDown(event)
                }
                return consumed ? nil : event
            }
        }
        if closeObserver == nil {
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: nil, queue: .main
            ) { note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated {
                    guard window?.identifier?.rawValue == shortcutSettingsWindowId else { return }
                    SettingsWindowCloseController.shared.settingsWindowWillClose()
                }
            }
        }
    }

    /// Returns true when the event was consumed to close Settings.
    /// Internal (not private) so tests can drive it with synthetic
    /// events against a real window, like `MapaPanel.sendEvent`.
    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard let window = event.window,
              window.identifier?.rawValue == shortcutSettingsWindowId,
              ShortcutSettingsModel.shared.isWindowShown
        else { return false }
        let action = settingsCloseKeyAction(
            keyCode: event.keyCode,
            modifierFlags: event.modifierFlags,
            character: event.charactersIgnoringModifiers,
            context: settingsCloseKeyContext(window: window))
        guard action == .closeWindow else { return false }
        window.performClose(nil)
        return true
    }

    /// Every close path — red traffic light, Cmd+W, Esc, menu Close —
    /// lands here. Releasing the pages (SwiftUI keeps the closed scene)
    /// and returning focus share this one hook.
    private func settingsWindowWillClose() {
        let wasShown = ShortcutSettingsModel.shared.isWindowShown
        ShortcutSettingsModel.shared.isWindowShown = false
        let recordedWindow = recordedWindowId.flatMap { Window.get(byId: $0) }
        let currentWindow = focus.windowOrNil
        let recordedApp = recordedAppPid.flatMap { NSRunningApplication(processIdentifier: $0) }
        let decision = settingsFocusReturn(
            wasShown: wasShown,
            appIsActive: NSApp.isActive,
            recordedWindowExists: recordedWindow != nil,
            recordedWindowInFocusedWorkspace: recordedWindow?.nodeWorkspace === focus.workspace,
            currentWindowExists: currentWindow != nil,
            recordedAppAvailable: recordedApp.map {
                !$0.isTerminated && $0.processIdentifier != NSRunningApplication.current.processIdentifier
            } ?? false)
        recordedWindowId = nil
        recordedAppPid = nil
        switch decision {
            case .recordedWindow: recordedWindow?.nativeFocus()
            case .currentWindow: currentWindow?.nativeFocus()
            case .recordedApp: recordedApp?.activate()
            case .none: break
        }
    }

    /// Test seam: forget the recorded return target without closing.
    func resetRecordedReturnTargetForTests() {
        recordedWindowId = nil
        recordedAppPid = nil
    }
}

/// Reads the prior-claim state off the window's first responder.
@MainActor
func settingsCloseKeyContext(window: NSWindow) -> SettingsCloseKeyContext {
    var context = SettingsCloseKeyContext(hasAttachedSheet: window.attachedSheet != nil)
    if let recorder = window.firstResponder as? MASShortcutView, recorder.isRecording {
        context.isRecordingShortcut = true
    }
    if let textView = window.firstResponder as? NSTextView {
        if textView.isFieldEditor {
            context.editing = .fieldEditor(
                hasText: !textView.string.isEmpty,
                hasMarkedText: textView.hasMarkedText())
        } else {
            context.editing = .documentText(hasMarkedText: textView.hasMarkedText())
        }
    }
    return context
}
