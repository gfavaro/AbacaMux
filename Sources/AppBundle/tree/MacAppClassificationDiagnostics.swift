import AppKit
import Common
import os

extension MacApp {
    func classificationWithFallback(_ windowId: UInt32, _ level: MacOsWindowLevel?) async throws -> (AxUiElementWindowType, Bool) {
        let result = try await withWindow(windowId) { [nsApp, axApp, appId, isAccessoryApp] window, _ in
            window.getWindowType(axApp: axApp.threadGuarded, appId, nsApp.activationPolicy, level, accessory: isAccessoryApp)
        }
        return (classifiedWindowType(result), result == nil)
    }

    /// Fixed diagnostic codes only: never retain titles or other arbitrary AX text.
    func classificationDiagnostics(_ windowId: UInt32) async throws -> String {
        try await withWindow(windowId) { [axApp] window, _ in
            func code(_ value: String?, allowed: Set<String>) -> String {
                guard let value else { return "nil" }
                return allowed.contains(value) ? value : "other"
            }
            let role = code(window.get(Ax.roleAttr), allowed: ["AXWindow", "AXHelpTag", "AXDialog"])
            let subrole = code(window.get(Ax.subroleAttr), allowed: ["AXStandardWindow", "AXDialog", "AXFloatingWindow", "AXUnknown"])
            let buttons = [window.get(Ax.closeButtonAttr) != nil, window.get(Ax.fullscreenButtonAttr) != nil,
                           window.get(Ax.zoomButtonAttr) != nil, window.get(Ax.minimizeButtonAttr) != nil]
                .map { $0 ? "1" : "0" }.joined()
            let focused = window.get(Ax.isFocused).map { $0 ? "1" : "0" } ?? "nil"
            let main = window.get(Ax.isMainAttr).map { $0 ? "1" : "0" } ?? "nil"
            let appFocused = axApp.threadGuarded.get(Ax.focusedWindowAttr)?.windowId == window.containingWindowId()
            let title = window.get(Ax.titleAttr).map { $0.isEmpty ? "empty" : $0 == "Window" ? "window" : "other" } ?? "nil"
            return "role=\(role),subrole=\(subrole),buttons=\(buttons),focused=\(focused),main=\(main),appFocused=\(appFocused),title=\(title)"
        } ?? "unavailable"
    }

    /// Press the window's green fullscreen button. AXFullScreen=false
    /// is silently refused for some windows even in their Space;
    /// the button press is the same action the user would take.
    /// The button comes from a fresh focused element, not the cached
    /// one: a cached element's button press is refused in the Space.
    func pressFullscreenButton(_ windowId: UInt32) async throws -> Bool {
        try await withWindow(windowId) { [axApp] window, job in
            let fresh = axApp.threadGuarded.freshAxWindow(windowId: windowId)
            let element = fresh?.ax ?? window
            guard let button = element.get(Ax.fullscreenButtonAttr) else {
                Logger(subsystem: winMuxAppId, category: "focus").error(
                    "pressFullscreenButton windowId=\(windowId) source=\(fresh?.source ?? "cached", privacy: .public) accepted=false reason=no-button")
                return false
            }
            let accepted = measuredAXOperation(.axAction, {
                AXUIElementPerformAction(button.cast, kAXPressAction as CFString)
            }) == .success
            Logger(subsystem: winMuxAppId, category: "focus").error(
                "pressFullscreenButton windowId=\(windowId) source=\(fresh?.source ?? "cached", privacy: .public) accepted=\(accepted)")
            return accepted
        } == true
    }
}
