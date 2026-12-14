import AppKit
import Common
import SwiftUI

/// One thing AbacaMux needs from macOS, and how to fix it when it is missing.
struct SetupCheckItem: Equatable, Identifiable {
    let id: String
    let title: String
    let ok: Bool
    let detail: String
    var fixURL: String? = nil
}

/// What the checks read, so tests can supply it.
struct SetupCheckInput {
    var accessibilityGranted: Bool
    var otherWindowManagers: [String]
    var workspaceSwipe: Bool
    var workspaceSwipeAxis: WorkspaceSwipeAxis = .horizontal
    var mapaGesture: MapaGesture = .vertical
    /// macOS trackpad settings: 2 assigns the gesture to three fingers.
    var macThreeFingerVerticalSwipe: Bool
    var macThreeFingerHorizontalSwipe: Bool = true

    @MainActor static var current: Self {
        return Self(
            accessibilityGranted: AXIsProcessTrusted(),
            otherWindowManagers: runningOtherWindowManagers(),
            workspaceSwipe: config.labsScrollingMinimapEnabled && config.workspaceSwipe.enabled,
            workspaceSwipeAxis: config.workspaceSwipe.axis,
            mapaGesture: mapaEffectiveGesture(config),
            macThreeFingerVerticalSwipe: macTrackpadGesture("TrackpadThreeFingerVertSwipeGesture") == 2,
            macThreeFingerHorizontalSwipe: macTrackpadGesture("TrackpadThreeFingerHorizSwipeGesture") == 2,
        )
    }
}

private let accessibilitySettings = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
private let trackpadSettings = "x-apple.systempreferences:com.apple.Trackpad-Settings.extension"

func setupCheckItems(_ input: SetupCheckInput) -> [SetupCheckItem] {
    var items = [
        SetupCheckItem(id: "accessibility", title: "Accessibility permission", ok: input.accessibilityGranted,
                       detail: input.accessibilityGranted ? "Granted." : "AbacaMux cannot move or resize windows without it. Turn on AbacaMux in Privacy & Security › Accessibility.",
                       fixURL: input.accessibilityGranted ? nil : accessibilitySettings),
        SetupCheckItem(id: "other-window-managers", title: "No other window manager", ok: input.otherWindowManagers.isEmpty,
                       detail: input.otherWindowManagers.isEmpty ? "None running." : "\(input.otherWindowManagers.joined(separator: ", ")) also moves windows; quit it so the two do not fight."),
    ]
    // The swipes are macOS's own: each axis AbacaMux reads needs its
    // gesture on three fingers (Mission Control vertical, Swipe between
    // full-screen applications horizontal). Defaults: horizontal switches
    // workspaces, vertical bottom-to-top opens the Mapa.
    let needsVertical = input.mapaGesture == .vertical ||
        (input.workspaceSwipe && input.workspaceSwipeAxis == .vertical)
    let needsHorizontal = input.mapaGesture == .horizontal ||
        (input.workspaceSwipe && input.workspaceSwipeAxis == .horizontal)
    if needsVertical {
        let purpose = input.mapaGesture == .vertical
            ? "Three fingers bottom-to-top open the Mapa; top-to-bottom closes it."
            : "Three fingers up or down move to the workspace below or above."
        items.append(SetupCheckItem(id: "three-finger-swipe", title: "Three-finger swipe up and down", ok: input.macThreeFingerVerticalSwipe,
            detail: input.macThreeFingerVerticalSwipe
                ? "\(purpose) Mission Control stays on its keyboard shortcut."
                : "Set Trackpad › More Gestures › Mission Control to three fingers; \(purpose.prefix(1).lowercased() + purpose.dropFirst())",
            fixURL: input.macThreeFingerVerticalSwipe ? nil : trackpadSettings))
    }
    if needsHorizontal {
        let purpose = input.mapaGesture == .horizontal
            ? "Three fingers left open the Mapa; right closes it (in Scrolling, left/right pans columns)."
            : "Three fingers left or right switch workspaces, like macOS Spaces (in Scrolling, left/right pans columns)."
        items.append(SetupCheckItem(id: "three-finger-swipe-horizontal", title: "Three-finger swipe left and right", ok: input.macThreeFingerHorizontalSwipe,
            detail: input.macThreeFingerHorizontalSwipe
                ? purpose
                : "Set Trackpad › More Gestures › Swipe between full-screen applications to three fingers; \(purpose.prefix(1).lowercased() + purpose.dropFirst())",
            fixURL: input.macThreeFingerHorizontalSwipe ? nil : trackpadSettings))
    }
    return items
}

/// Healthy setup can collapse to a one-line summary; loading and failures
/// need the detailed checklist. Used by full Settings.
func setupCheckIsExpanded(_ items: [SetupCheckItem]) -> Bool {
    items.isEmpty || items.contains { !$0.ok }
}

func setupCheckSummary(_ items: [SetupCheckItem]) -> String {
    if items.isEmpty { return "Checking setup…" }
    let attentionCount = items.count { !$0.ok }
    if attentionCount == 0 { return "All checks passed" }
    return attentionCount == 1 ? "1 check needs attention" : "\(attentionCount) checks need attention"
}

private let setupCheckDismissedKey = "setupCheck.shown.virtual"

/// First-run guidance state. `pending` is set only when bootstrap just
/// wrote a starter config (genuinely new user — never for existing or
/// imported configs), so existing installs are never nagged. The
/// welcome card stays in Settings › General until dismissed; Settings
/// auto-opens only on that first launch.
enum FirstRunOnboarding {
    static let pendingKey = "onboarding.firstRun.pending"
    static let dismissedKey = "onboarding.firstRun.dismissed"

    static func shouldShow(pending: Bool, dismissed: Bool) -> Bool {
        pending && !dismissed
    }

    @MainActor static var shouldShow: Bool {
        shouldShow(pending: UserDefaults.standard.bool(forKey: pendingKey),
                   dismissed: UserDefaults.standard.bool(forKey: dismissedKey))
    }

    @MainActor static func markPending() {
        guard !isUnitTest else { return }
        UserDefaults.standard.set(true, forKey: pendingKey)
    }

    @MainActor static func dismiss() {
        UserDefaults.standard.set(true, forKey: dismissedKey)
        UserDefaults.standard.set(false, forKey: pendingKey)
    }
}

@MainActor func openSettingsPage(_ item: SettingsSidebarItem) {
    UserDefaults.standard.set(item.rawValue, forKey: "settings.selectedPage")
    ShortcutSettingsModel.shared.requestWindowOpen()
}

@MainActor func openSettingsGeneralPage() {
    openSettingsPage(.general)
}

/// Opens Settings › General on a genuine first run (welcome card plus
/// Setup Check), and afterwards only while something needs attention,
/// until the user dismisses it or every check passes. Existing users
/// with a healthy setup see no change.
@MainActor func showSetupCheckIfNeeded(firstRun: Bool = false) {
    guard !isUnitTest else { return }
    if firstRun {
        openSettingsGeneralPage()
        return
    }
    let items = setupCheckItems(.current)
    guard items.contains(where: { !$0.ok }) else {
        UserDefaults.standard.set(true, forKey: setupCheckDismissedKey)
        return
    }
    guard !UserDefaults.standard.bool(forKey: setupCheckDismissedKey) else { return }
    openSettingsGeneralPage()
}

struct SetupCheckView: View {
    @State private var items: [SetupCheckItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingToken.s) {
            if setupCheckIsExpanded(items) {
                ForEach(items) { item in
                    HStack(alignment: .top, spacing: SpacingToken.s) {
                        Image(systemName: item.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(item.ok ? .green : .orange)
                            .accessibilityLabel(item.ok ? "OK" : "Needs attention")
                        VStack(alignment: .leading, spacing: SpacingToken.xxs) {
                            Text(item.title)
                            Text(item.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if let fix = item.fixURL.flatMap(URL.init(string:)) {
                            Button("Open Settings") { NSWorkspace.shared.open(fix) }
                        }
                    }
                }
            } else {
                HStack(spacing: SpacingToken.s) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text(setupCheckSummary(items))
                    Spacer()
                }
                .accessibilityElement(children: .combine)
            }
            HStack {
                Spacer()
                Button("Dismiss") { UserDefaults.standard.set(true, forKey: setupCheckDismissedKey) }
                Button("Check Again") { items = setupCheckItems(.current) }
            }
        }
        .onAppear { items = setupCheckItems(.current) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            items = setupCheckItems(.current)
        }
    }
}


/// Minimal first-run guidance, shown above Setup Check until dismissed:
/// the one permission, how to open the Mapa, and where config lives.
struct FirstRunWelcomeView: View {
    @State private var visible = FirstRunOnboarding.shouldShow

    var body: some View {
        if visible {
            VStack(alignment: .leading, spacing: SpacingToken.s) {
                Text("Welcome to AbacaMux").font(.headline)
                Text("AbacaMux tiles your windows into workspaces. The Mapa is its map of everything: press ctrl-f (or swipe three fingers bottom-to-top) to open it, type to filter, Enter to enter a space, Esc to close. It draws geometry, icons and titles only — never screen capture, so no Screen Recording permission.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Grant Accessibility below so AbacaMux can move windows; it is the only permission needed. Your config lives at \(configUrl.path) — Settings edits that same file. Tip: bind a tap-only modifier such as right-alt to 'palette' in Settings → Shortcuts to open the Mapa with one tap.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Got it") {
                        FirstRunOnboarding.dismiss()
                        visible = false
                    }
                }
            }
        }
    }
}
