import Foundation

/// The workspace switch pill: a brief, non-interactive strip shown only on a
/// confirmed workspace switch (keyboard, horizontal gesture, CLI, external
/// app activation, move-workspace-to-monitor). It never shows window titles,
/// only workspace names and app icons, and needs no Screen Recording.
/// `switch-pill = 'icons'` (default) or `'off'`;
/// `switch-pill-position = 'bottom'` (default) or `'top'`, both anchored to
/// the changed display's visible frame so the notch and Dock are cleared.
enum SwitchPillMode: String, CaseIterable, Identifiable, Sendable {
    case icons, off
    var id: String { rawValue }
}

enum SwitchPillPosition: String, CaseIterable, Identifiable, Sendable {
    case bottom, top
    var id: String { rawValue }
}
