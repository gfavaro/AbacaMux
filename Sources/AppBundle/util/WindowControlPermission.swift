import AppKit
import Darwin

/// macOS 27.3 splits the old Accessibility grant in two. Accessibility is
/// for assistive technology; an app that controls other apps' windows —
/// which is what a tiling window manager does — is governed by System &
/// App Protection Override instead, either per target app (Choose Apps,
/// Ask First or At Any Time) or for every app at once (Bypass System
/// Protections). Grants made before 27.3 carry over. Before 27.3 there
/// is only the binary Accessibility grant.
///
/// This type is that state, in the words each macOS uses. The result is
/// advisory and can change at any time (the user can revoke per app), so
/// it is read fresh wherever it is shown and never cached.
enum WindowControlPermission: Equatable, Sendable {
    /// Pre-27.3: the binary Accessibility grant is on.
    case legacyGranted
    /// Pre-27.3: the binary Accessibility grant is off.
    case legacyMissing
    /// 27.3: Bypass System Protections — every app may be controlled,
    /// including ones installed later.
    case allApps
    /// 27.3: Choose Apps. Only the allowed running apps can be tiled;
    /// the denied ones are left alone. Either list can be empty: a grant
    /// for an app that is not running still makes this scoped, not none.
    case scoped(allowed: [PermissionApp], denied: [PermissionApp])
    /// 27.3: no app may be controlled at all.
    case none

    /// Whether this macOS has the 27.3 split (and its names).
    var supportsScopedGrant: Bool {
        switch self {
            case .legacyGranted, .legacyMissing: false
            case .allApps, .scoped, .none: true
        }
    }

    /// Every app can be tiled, present and future.
    var isFullyGranted: Bool {
        switch self {
            case .legacyGranted, .allApps: true
            case .legacyMissing, .scoped, .none: false
        }
    }

    /// At least one app can be tiled.
    var isUsable: Bool {
        switch self {
            case .legacyGranted, .allApps, .scoped: true
            case .legacyMissing, .none: false
        }
    }

    /// Ask macOS for access only when there is none at all. A scoped
    /// grant is a choice the user already made; re-asking for Bypass on
    /// every launch would fight that choice, so Setup Check explains
    /// the state instead and the prompt stays silent.
    var shouldPrompt: Bool {
        switch self {
            case .legacyMissing, .none: true
            case .legacyGranted, .allApps, .scoped: false
        }
    }

    /// Where the user changes this, in that macOS's own names.
    var settingsPath: String {
        supportsScopedGrant
            ? "Privacy & Security › System & App Protection Override"
            : "Privacy & Security › Accessibility"
    }

    /// Deep link to that pane. The 27.3 anchor is the one the system's
    /// privacy extension registers for the controlling-apps list; the
    /// pre-27.3 anchor is the long-standing Accessibility one.
    var settingsURL: String {
        supportsScopedGrant
            ? "x-apple.systempreferences:com.apple.preference.security?Privacy_AccessibilityApps"
            : "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    }

    /// Menu-bar warning, only when something the user can see is not
    /// being tiled. Scoped with every running app allowed stays quiet:
    /// that is the user's choice working as intended. (macOS shows its
    /// own indicator while an app controls others; this is about what
    /// AbacaMux itself cannot do.)
    var menuWarning: String? {
        switch self {
            case .legacyGranted, .allApps: nil
            case .legacyMissing: "⚠ Accessibility permission needed"
            case .none: "⚠ Window control permission needed"
            case .scoped(_, let denied):
                denied.isEmpty ? nil
                    : "⚠ Scoped permission: \(denied.count) running \(denied.count == 1 ? "app" : "apps") not tiled"
        }
    }

    /// One-line state for Setup Check and doctor. App names only, never
    /// window titles.
    var detail: String {
        switch self {
            case .legacyGranted:
                "Granted. AbacaMux can move and resize windows."
            case .legacyMissing:
                "AbacaMux cannot move or resize windows without it. Turn on AbacaMux in \(settingsPath)."
            case .allApps:
                "Bypass System Protections is on: AbacaMux can tile every app, including ones you install later."
            case .scoped(let allowed, let denied):
                scopedDetail(allowed: allowed, denied: denied)
            case .none:
                "AbacaMux cannot move or resize windows without it. In \(settingsPath), choose Bypass System Protections to tile every app, or Choose Apps to allow only some."
        }
    }

    private func scopedDetail(allowed: [PermissionApp], denied: [PermissionApp]) -> String {
        var parts = ["Scoped by Choose Apps: AbacaMux tiles only the apps you allowed and leaves the rest alone — it does not move, park or focus them, and it will not keep asking."]
        if !denied.isEmpty {
            parts.append("Not allowed right now: \(denied.map(\.name).joined(separator: ", ")).")
        }
        if denied.isEmpty && !allowed.isEmpty {
            parts.append("Every running app is allowed; a newly installed app may still need your OK (Ask First) or a place in Choose Apps.")
        }
        parts.append("For tiling everything, including future apps, switch AbacaMux to Bypass System Protections in \(settingsPath).")
        return parts.joined(separator: " ")
    }
}

/// A running app in a permission report: name and bundle ID, no titles.
struct PermissionApp: Equatable, Sendable {
    let name: String
    let bundleId: String
}

/// Pure classification so the state logic is testable without a live
/// desktop. `allApps` is nil when the 27.3 check is unavailable.
/// `trusted` is the plain AXIsProcessTrusted answer, which on 27.3 is
/// true when *any* app is allowed — so it can only separate "none"
/// from "scoped", never prove full access on its own.
func classifyWindowControlPermission(
    supportsScopedGrant: Bool,
    trusted: Bool,
    allApps: Bool?,
    perApp: [(app: PermissionApp, allowed: Bool)],
) -> WindowControlPermission {
    guard supportsScopedGrant, let allApps else {
        return trusted ? .legacyGranted : .legacyMissing
    }
    if allApps { return .allApps }
    let allowed = perApp.filter(\.allowed).map(\.app)
    let denied = perApp.filter { !$0.allowed }.map(\.app)
    if !trusted && allowed.isEmpty { return .none }
    return .scoped(allowed: allowed, denied: denied)
}

/// Why a window manager asks for Bypass, what it never does, and how it
/// degrades under Choose Apps. One wording, shared by the setup tour
/// and Setup Check, so the promise cannot drift between surfaces.
enum WindowControlPermissionCopy {
    static let whyBypass = "A tiling window manager has to move, resize, focus and park windows in every app you use — including apps you install later. That is what Bypass System Protections allows, and why macOS guards it with strong warnings and your password. Choose Apps also works: AbacaMux then tiles only the apps you allow (Ask First asks you per app; At Any Time allows the ones you picked) and leaves the rest completely alone."
    static let whatItNeverDoes = "AbacaMux does not capture your screen (the Mapa is geometry, icons and titles only, so no Screen Recording), does not type or click inside your apps, makes no network requests, and keeps its diagnostics on this Mac."
    static let legacy = "Grant Accessibility below so AbacaMux can move windows; it is the only permission needed."
}

/// The 27.3 option key and all-applications value. The SDK header
/// declares them (API_AVAILABLE macos 27.3) but the Swift importer does
/// not surface them, and a direct reference would not link on the
/// macOS 26 deployment target — so they are resolved by symbol at
/// runtime, exactly as the header insists the constants (not their
/// values) be used. Absent symbols are the pre-27.3 fallback.
private struct ScopedGrantSymbols {
    let targetKey: String
    let allApplications: String

    static let current: ScopedGrantSymbols? = {
        guard let key = cfStringSymbol("kAXTrustedCheckOptionTargetBundleIdentifier"),
              let all = cfStringSymbol("kAXTrustedCheckTargetAllApplications") else { return nil }
        return ScopedGrantSymbols(targetKey: key, allApplications: all)
    }()

    private static func cfStringSymbol(_ name: String) -> String? {
        // ApplicationServices is already linked for the AX calls; dlopen
        // with RTLD_NOLOAD just takes a handle on the loaded image.
        let path = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        guard let handle = dlopen(path, RTLD_NOW | RTLD_NOLOAD),
              let symbol = dlsym(handle, name) else { return nil }
        return symbol.assumingMemoryBound(to: CFString?.self).pointee as String?
    }
}

/// Whether this macOS knows the scoped check at all, without probing
/// any app. Used for wording before a full snapshot is worth taking.
var supportsScopedWindowControlGrant: Bool { ScopedGrantSymbols.current != nil }

/// Fresh snapshot: full-access check plus, when scoped, one advisory
/// check per running regular app. No prompt is ever shown here, and no
/// AX message is sent to the target apps — this is a local trust query,
/// so checking a denied app does not fight the user's choice.
@MainActor
func currentWindowControlPermission() -> WindowControlPermission {
    let trusted = AXIsProcessTrusted()
    guard let symbols = ScopedGrantSymbols.current else {
        return classifyWindowControlPermission(supportsScopedGrant: false, trusted: trusted, allApps: nil, perApp: [])
    }
    let allApps = AXIsProcessTrustedWithOptions([symbols.targetKey: symbols.allApplications] as CFDictionary)
    guard !allApps else {
        return classifyWindowControlPermission(supportsScopedGrant: true, trusted: trusted, allApps: true, perApp: [])
    }
    var seen: Set<String> = []
    let perApp: [(app: PermissionApp, allowed: Bool)] = NSWorkspace.shared.runningApplications
        .filter { $0.activationPolicy == .regular && $0.processIdentifier != myPid }
        .compactMap { app -> (app: PermissionApp, allowed: Bool)? in
            guard let bundleId = app.bundleIdentifier, seen.insert(bundleId).inserted else { return nil }
            let allowed = AXIsProcessTrustedWithOptions([symbols.targetKey: bundleId] as CFDictionary)
            return (PermissionApp(name: app.localizedName ?? bundleId, bundleId: bundleId), allowed)
        }
        .sorted { $0.app.name < $1.app.name }
    return classifyWindowControlPermission(supportsScopedGrant: true, trusted: trusted, allApps: false, perApp: perApp)
}

/// Ask macOS once per launch, and only when there is no access at all.
/// On 27.3 the ask is for every application (Bypass); macOS shows its
/// own warnings and password prompt, and the user can pick Choose Apps
/// in Settings instead — after which this stays silent (see
/// `shouldPrompt`). Without any grant the app keeps running and Setup
/// Check explains the fix; terminating would make that unreachable.
@MainActor
func requestWindowControlPermissionIfNeeded() {
    let permission = currentWindowControlPermission()
    guard permission.shouldPrompt else { return }
    if let symbols = ScopedGrantSymbols.current {
        _ = AXIsProcessTrustedWithOptions(
            [axTrustedCheckOptionPrompt: true, symbols.targetKey: symbols.allApplications] as CFDictionary,
        )
    } else {
        _ = AXIsProcessTrustedWithOptions([axTrustedCheckOptionPrompt: true] as CFDictionary)
    }
}
