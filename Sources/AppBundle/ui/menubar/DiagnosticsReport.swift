import AppKit
import Common

/// The doctor report text plus whether it contains an error. Errors are
/// the failure class that makes `winmuxx doctor` exit non-zero: an invalid
/// or unreadable config file, a recorded config reload failure, and
/// no window-control permission at all (without which window
/// management cannot work). Warnings — a scoped Choose Apps grant, a
/// missing config file, config warnings,
/// conflicting window managers, unavailable shortcuts — are reported in
/// the text but do not set `hasError`.
struct DiagnosticsReport {
    let text: String
    let hasError: Bool
    /// Structured form of the same verdict for `doctor --json`.
    /// Title-free by construction: counts, flags and warnings only.
    let summary: DoctorSummary
}

/// Machine-readable doctor verdict (schema 1). `ok` mirrors the exit
/// code: warnings alone keep it true. Additive fields only; clients
/// ignore unknown keys, as with the state snapshot.
struct DoctorSummary: Encodable {
    let schemaVersion: Int
    let ok: Bool
    let git: String
    let configPath: String
    /// Legacy plain-trust answer: on macOS 27.3 true when any app is
    /// allowed. `permission` carries the real state.
    let accessibilityTrusted: Bool
    /// legacyGranted | legacyMissing | allApps | scoped | none
    let permission: String
    /// Bundle IDs of running apps AbacaMux may not control (scoped
    /// only). App identity only, never window titles.
    let scopedDeniedAppBundleIds: [String]
    let findings: DoctorFindingsSummary
    let configWarnings: [String]
    let otherWindowManagers: [String]
    let hints: [String]
    let workspaceCount: Int
    let windowCount: Int
    let focusedWorkspace: String
    /// Slot address of the focused workspace (ADR-021), additive in schema 1.
    let focusedWorkspaceSlot: Int?
    let focusedWindowId: UInt32?
}

struct DoctorFindingsSummary: Encodable {
    let configFileMissing: Bool
    let configFileInvalid: Bool
    let lastReloadFailed: Bool
    let shortcutsUnavailable: Bool
    let previousSessionEndedUncleanly: Bool
    let wrongMarkerCount: Int
}

/// What doctor found, distilled for cause hints. Pure input so the
/// hint wording is testable without a live desktop.
struct DoctorFindings {
    var permission: WindowControlPermission = .allApps
    var configFileMissing = false
    var configFileInvalid = false
    var lastReloadFailed = false
    var shortcutsUnavailable = false
    var otherWindowManagers: [String] = []
    var previousSessionEndedUncleanly = false
    var wrongMarkerCount = 0
    var lastWrongMarker: String?
}

/// Likely causes and next steps for the failures doctor already
/// detects, in the order a user should fix them. Empty when healthy:
/// doctor stays quiet instead of inventing advice.
func doctorCauseHints(_ findings: DoctorFindings) -> [String] {
    var hints: [String] = []
    if !findings.permission.isUsable {
        hints.append("Window control permission is missing, so AbacaMux cannot read or move windows. Turn on AbacaMux in \(findings.permission.settingsPath)\(findings.permission.supportsScopedGrant ? " (Bypass System Protections tiles every app; Choose Apps tiles only the apps you allow)" : ""). Screen Recording is never required. If AbacaMux is already listed and enabled, the grant is stale (signing identity changed): remove it, relaunch AbacaMux, and grant again.")
    }
    if case .scoped = findings.permission {
        hints.append("\(findings.permission.detail) Scoped is a warning, not an error: authorized apps tile normally.")
    }
    if findings.configFileInvalid {
        hints.append("The config file on disk does not parse, so the running config was retained and your edits are not live. Fix the errors above, or restore the newest backup beside the config (winmux.toml.backup.1), then reload.")
    }
    if findings.lastReloadFailed {
        hints.append("The last config reload failed and the previous config is still running. If you have since fixed the file, the next successful reload clears this; otherwise the reload error above names the offending line.")
    }
    if findings.configFileMissing {
        hints.append("The config file is missing; the running config is retained in memory. Relaunching AbacaMux writes a starter config at the loaded path above, or restore your file there.")
    }
    if findings.shortcutsUnavailable {
        hints.append("Side-filtered shortcuts, sequences or mode exit may be unavailable: the keyboard event tap could not be installed or was disabled (Secure Input from a password dialog, a stale binding, or another app holding the tap). Dismiss any password/auth dialog, check per-binding registration in Settings → Shortcuts, and reload the config.")
    }
    if !findings.otherWindowManagers.isEmpty {
        hints.append("\(findings.otherWindowManagers.joined(separator: ", ")) is also moving windows; two managers fight over the same frames. Quit it (or AbacaMux) so only one manages windows.")
    }
    if findings.wrongMarkerCount > 0 {
        hints.append("You marked \(pluralizedCount(findings.wrongMarkerCount, "moment")) wrong with 'ctl wrong' (newest \(findings.lastWrongMarker ?? "unknown")); each title-free snapshot is in the local diagnostic log above — attach the 'wrong' lines when reporting what looked off.")
    }
    if findings.previousSessionEndedUncleanly {
        hints.append("The previous AbacaMux session ended without a clean exit (crash, kill, or power loss); see the local diagnostic log above. Window recovery entries were kept, and the menu can restore original frames.")
    }
    return hints
}

@MainActor
func buildDiagnosticsReport(permission: WindowControlPermission? = nil, diagnosticLogLines: [String]? = nil) async -> DiagnosticsReport {
    var hasError = false
    let permission = permission ?? currentWindowControlPermission()
    var findings = DoctorFindings(permission: permission)
    let io = CmdIo(stdin: .emptyStdin)
    io.out("AbacaMux doctor — git \(gitShortHash)")
    io.out("")

    io.out("Configuration:")
    io.out("  loaded: \(configUrl.path)")
    io.out("  active mode: \(activeMode ?? "none")")
    findings.shortcutsUnavailable = TrayMenuModel.shared.shortcutHealth != .available
    io.out("  keyboard shortcuts: \(TrayMenuModel.shared.shortcutHealth == .available ? "available" : "WARNING — side-filtered shortcuts or mode exit may be unavailable")")
    io.out("  default root layout: \(config.defaultRootContainerLayout)")
    io.out("  enabled: \(TrayMenuModel.shared.isEnabled)")
    io.out("  crash recovery: \(WindowRecoveryController.shared.diagnosticSummary)")
    io.out("  local diagnostic log: \(LocalDiagnosticLog.standardUrl.path) (local only, no telemetry)")
    let wrongMarkers = diagnosticWrongMarkers(lines: diagnosticLogLines ?? (isUnitTest ? [] : LocalDiagnosticLog(url: LocalDiagnosticLog.standardUrl).lines()))
    findings.wrongMarkerCount = wrongMarkers.count
    findings.lastWrongMarker = wrongMarkers.lastTimestamp
    io.out("  marked wrong (ctl wrong): \(wrongMarkers.count)\(wrongMarkers.lastTimestamp.map { ", newest \($0)" } ?? "")")
    findings.previousSessionEndedUncleanly = DiagnosticLogRecorder.previousSessionEndedUncleanly == true
    io.out("  previous session: \(DiagnosticLogRecorder.previousSessionEndedUncleanly.map { $0 ? "did not exit cleanly (crash, kill, or power loss)" : "ended cleanly" } ?? "unknown (no earlier session recorded)")")
    io.out("  workspace restoration: \(pluralizedCount(pendingRestartWindowCount, "saved window")) awaiting a unique match")
    pendingRestartSummaryLines().forEach { io.out($0) }
    let learned = MacWindow.allWindows.filter { !$0.learnedMinimum.isEmpty }
    io.out("  learned minimum sizes: \(pluralizedCount(learned.count, "window")) (persisted observations used by layout fitting)")
    for window in learned.sorted(by: { $0.windowId < $1.windowId }) {
        let minimum = window.learnedMinimum.size
        io.out("    window \(window.windowId): width=\(minimum.width) height=\(minimum.height)pt (0 = unknown)")
    }
    let work = runtime.workMetrics.snapshot()
    io.out("Runtime work measurements: \(runtime.workMetrics.isRecording ? "recording" : "off (winmuxx debug-windows --events-start records AX queue waits)")")
    io.out("  Instrumented AX calls: \(work.operations.values.reduce(0, +)) (reads/writes only; direct AX paths are not all counted)")
    io.out("  AX failures: \(work.failures); bounded samples dropped: \(work.droppedSamples)")
    for (kind, samples) in work.durationsMilliseconds.sorted(by: { $0.key < $1.key }) where !samples.isEmpty {
        let sorted = samples.sorted()
        let p50 = sorted[(sorted.count - 1) / 2]
        let p95 = sorted[min(sorted.count - 1, Int(ceil(Double(sorted.count) * 0.95)) - 1)]
        let max = sorted.last ?? 0
        io.out(String(format: "  %@: n=%d p50=%.2fms p95=%.2fms max=%.2fms", kind, sorted.count, p50, p95, max))
    }
    if !FileManager.default.fileExists(atPath: configUrl.path) {
        findings.configFileMissing = true
        io.out("  file validation: WARNING — file is missing; running config retained")
    } else {
        do {
            let text = try String(contentsOf: configUrl, encoding: .utf8)
            let (_, errors) = parseConfig(text)
            if !errors.isEmpty { hasError = true; findings.configFileInvalid = true }
            io.out(errors.isEmpty ? "  file validation: valid" : "  file validation: ERROR (running config retained)\n" + errors.map(\.description).joined(separator: "\n"))
        } catch {
            hasError = true
            findings.configFileInvalid = true
            io.out("  file validation: ERROR — unable to read file (running config retained): \(error.localizedDescription)")
        }
    }
    let warnings = configWarnings(config)
    for warning in warnings {
        io.out("  WARNING: \(warning)")
    }
    if let error = lastConfigReloadError {
        // Same failure class as an invalid file: the config on disk was
        // rejected and the running config retained, even if the file has
        // since been fixed (the next successful reload clears this).
        hasError = true
        findings.lastReloadFailed = true
        io.out("  last reload error: \(error)")
    }
    io.out("")

    let conflicts = runningOtherWindowManagers()
    findings.otherWindowManagers = conflicts
    io.out("Other window managers:")
    io.out(conflicts.isEmpty ? "  none detected" : conflicts.map { "  WARNING: \($0) is running; window management may conflict" }.joined(separator: "\n"))
    io.out("  macOS automatically rearranges Spaces: \(dockDiagnosticSetting("mru-spaces"))")
    io.out("  macOS switches to an app's Space on activation: \(dockDiagnosticSetting("workspaces-auto-swoosh"))")
    io.out("  macOS displays have separate Spaces: \(separateSpacesDiagnosticSetting())")
    io.out("  These settings are informational; AbacaMux does not change them.")
    io.out("")
    io.out("Private API paths:")
    io.out("  WindowServer frame read: \(MacWindow.allWindows.first.map { String(describing: privateWindowFrameDiagnostic($0.windowId)) } ?? "inconclusive (no tracked window)")")
    io.out("  Borders: \(WindowBorderController.shared.backendDiagnosticSummary)")
    io.out("")

    let dock = DockWorkspaceSwipeSource.shared
    io.out("Workspace swipes: enabled=\(config.workspaceSwipe.enabled) vertical=\(dock.readsVertical ? "macos-swipe" : "off") scrolling=\(dock.readsHorizontal ? "macos-swipe" : "off") macOS=\(dock.status) tapTimeouts=\(dock.tapTimeouts)")
    for (axis, swipe) in [("up/down", dock.verticalSummary), ("left/right", dock.horizontalSummary)] {
        io.out(String(format: "Last macOS %@ swipe: %@ samples=%d maxProgress=%.3f finalProgress=%.3f velocity=%.2f endVelocity=%.2f",
                      axis, swipe.outcome, swipe.samples, swipe.maximumProgress, swipe.finalProgress, swipe.velocity, swipe.endVelocity))
    }
    let scrolling = focus.workspace
    if scrolling.arrangement == .scrolling {
        let shares = scrolling.scrollingColumns.map { $0.scrollingColumnWidth.map { String(format: "%.3f", $0) } ?? "default" }
        io.out("Scrolling: offset=\(Int(scrolling.scrollingState.offset)) columns=[\(shares.joined(separator: ", "))] pinned=\(scrolling.pinnedScrollingColumn != nil)")
        // Each column's windows, top to bottom, so a stack shows as one entry.
        let windows = scrolling.scrollingColumns.map { $0.allLeafWindowsRecursive.map { String($0.windowId) }.joined(separator: "/") }
        io.out("Scrolling columns: \(windows.joined(separator: " | "))")
    }
    io.out("Last Scrolling edge drag: \(lastScrollingMouseResize)")
    for (stage, samples) in WorkspaceMotionDiagnostics.samples.sorted(by: { $0.key < $1.key }) where !samples.isEmpty {
        io.out("\(stage): \(percentileSummary(samples)) (submission/layout, not screen presentation)")
    }
    if !permission.isUsable { hasError = true }
    diagnosticsPermissionLines(permission: permission).forEach { io.out($0) }
    io.out("")

    io.out("Monitors (system window corner radius: \(systemWindowCornerRadius())pt):")
    for monitor in sortedMonitors {
        let active = monitor.activeWorkspace.name
        io.out("  [\(monitor.monitorAppKitNsScreenScreensId)] \(monitor.name) \(Int(monitor.rect.width))x\(Int(monitor.rect.height))\(monitor.isMain ? " (main)" : "") activeWorkspace=\(active)")
    }
    io.out("")

    let workspaces = Workspace.all
    io.out("State: \(pluralizedCount(workspaces.count, "workspace")), \(pluralizedCount(MacWindow.allWindows.count, "window")), focus=\(focus.windowOrNil?.windowId.description ?? "none") (workspace \(focus.workspace.name))")
    io.out("")

    // Per-app AX latency: time a trivial round-trip to each app's AX thread. Apps near the
    // 1s messaging timeout are the ones that make the whole system feel slow.
    io.out("Per-app AX latency (slowest first):")
    var rows: [(name: String, ms: Double, windows: Int)] = []
    for (_, app) in MacApp.allAppsMap {
        let name = app.nsApp.localizedName ?? app.rawAppBundleId ?? String(app.pid)
        let start = ContinuousClock.now
        let windowCount = (try? await app.getAxWindowsCount()) ?? -1
        let elapsed = start.duration(to: ContinuousClock.now)
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        rows.append((name, ms, windowCount))
    }
    for row in rows.sorted(by: { $0.ms > $1.ms }) {
        let flag = row.ms > 100 ? "  <-- SLOW" : ""
        let windows = row.windows >= 0 ? "\(row.windows)" : "error"
        io.out("  \(String(format: "%7.1f", row.ms))ms  \(row.name) (\(windows) ax windows)\(flag)")
    }
    io.out("")

    io.out("Window reachability:")
    let tracked = MacWindow.allWindows.sorted { $0.windowId < $1.windowId }
    var reachabilityFindings: [WindowReachabilityFinding] = []
    var probedPids: [pid_t] = []
    var unresponsivePids: Set<pid_t> = []
    for window in tracked {
        let pid = window.app.pid
        // One unanswered app costs its timeout once, not once per window.
        let reachability = unresponsivePids.contains(pid)
            ? .unknown("the app did not answer earlier in this report")
            : await window.macApp.axWindowReachability(window.windowId)
        if case .unknown = reachability { unresponsivePids.insert(pid) }
        guard reachability != .reachable else { continue }
        reachabilityFindings.append(WindowReachabilityFinding(windowId: window.windowId,
            appName: window.macApp.name ?? window.app.rawAppBundleId ?? String(pid),
            workspace: window.nodeWorkspace?.name, windowServerFrame: windowServerFrame(window.windowId),
            reachability: reachability, liveAppRegistered: MacApp.allAppsMap[pid].map { !$0.isRetired } ?? false))
        if !probedPids.contains(pid) { probedPids.append(pid) }
    }
    let serverWindows = probedPids.isEmpty ? [] : windowServerWindows()
    var details: [AppReachabilityDetail] = []
    for pid in probedPids {
        // Probe the live registration: a retired object has no AX thread to ask.
        let app = MacApp.allAppsMap[pid] ?? MacWindow.allWindows.first { $0.app.pid == pid }?.macApp
        details.append(AppReachabilityDetail(appName: app?.name ?? String(pid),
            axWindows: unresponsivePids.contains(pid) ? nil : ((try? await app?.probeAxWindows(limit: 12)) ?? []),
            windowServerWindows: serverWindows.filter { $0.pid == pid }.map(\.summary)))
    }
    for line in windowReachabilityReport(trackedCount: tracked.count, findings: reachabilityFindings, details: details) { io.out(line) }
    let hints = doctorCauseHints(findings)
    if !hints.isEmpty {
        io.out("")
        io.out("Likely causes / next steps:")
        for hint in hints { io.out("  - \(hint)") }
    }
    let summary = DoctorSummary(
        schemaVersion: 1,
        ok: !hasError,
        git: gitShortHash,
        configPath: configUrl.path,
        accessibilityTrusted: permission.isUsable,
        permission: permission.jsonName,
        scopedDeniedAppBundleIds: permission.scopedDeniedAppBundleIds,
        findings: DoctorFindingsSummary(
            configFileMissing: findings.configFileMissing,
            configFileInvalid: findings.configFileInvalid,
            lastReloadFailed: findings.lastReloadFailed,
            shortcutsUnavailable: findings.shortcutsUnavailable,
            previousSessionEndedUncleanly: findings.previousSessionEndedUncleanly,
            wrongMarkerCount: findings.wrongMarkerCount,
        ),
        configWarnings: warnings,
        otherWindowManagers: conflicts,
        hints: hints,
        workspaceCount: workspaces.count,
        windowCount: MacWindow.allWindows.count,
        focusedWorkspace: focus.workspace.name,
        focusedWorkspaceSlot: workspaceSlotIndex(focus.workspace, focusedWorkspace: focus.workspace),
        focusedWindowId: focus.windowOrNil?.windowId,
    )
    return DiagnosticsReport(text: io.stdout.joined(separator: "\n"), hasError: hasError, summary: summary)
}

/// Normal-layer windows WindowServer holds, on screen or not, read once per report.
/// Nearest-rank percentiles; p99 shows the rare stalls p95 hides.
func percentileSummary(_ samples: [Double]) -> String {
    let sorted = samples.sorted()
    func rank(_ p: Double) -> Double { sorted[max(0, Int(ceil(Double(sorted.count) * p)) - 1)] }
    return String(format: "count=%d p50=%.1fms p95=%.1fms p99=%.1fms", sorted.count, sorted[(sorted.count - 1) / 2], rank(0.95), rank(0.99))
}

private func windowServerWindows() -> [(pid: pid_t, summary: WindowServerWindowSummary)] {
    let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return info.compactMap { entry in
        guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t, (entry[kCGWindowLayer as String] as? Int) == 0,
              let id = entry[kCGWindowNumber as String] as? UInt32,
              let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return (pid, WindowServerWindowSummary(id: id, frame: frame, onScreen: (entry[kCGWindowIsOnscreen as String] as? Bool) ?? false))
    }
}

func otherTilingManagers(_ bundleIds: [String]) -> [String] {
    let names = [
        "com.knollsoft.Rectangle": "Rectangle", "com.knollsoft.RectanglePro": "Rectangle Pro",
        "com.amethyst.Amethyst": "Amethyst", "bobko.aerospace": "AeroSpace", "com.nikitabobko.AeroSpace": "AeroSpace",
        "com.brnbw.dinky": "Dinky",
        "com.hegenberg.BetterTouchTool": "BetterTouchTool",
        "com.hegenberg.BetterSnapTool": "BetterSnapTool", "com.crowdcafe.windowmagnet": "Magnet",
    ]
    return Set(bundleIds.compactMap { names[$0] }).sorted()
}

private func dockDiagnosticSetting(_ key: String) -> String {
    guard let value = CFPreferencesCopyAppValue(key as CFString, "com.apple.dock" as CFString) as? Bool else {
        return "not explicitly set (macOS default)"
    }
    return value ? "on" : "off"
}

private func separateSpacesDiagnosticSetting() -> String {
    guard let spans = CFPreferencesCopyAppValue("spans-displays" as CFString, "com.apple.spaces" as CFString) as? Bool else {
        return "not explicitly set (macOS default)"
    }
    return spans ? "off" : "on"
}

extension WindowControlPermission {
    var jsonName: String {
        switch self {
            case .legacyGranted: "legacyGranted"
            case .legacyMissing: "legacyMissing"
            case .allApps: "allApps"
            case .scoped: "scoped"
            case .none: "none"
        }
    }

    var scopedDeniedAppBundleIds: [String] {
        if case .scoped(_, let denied) = self { return denied.map(\.bundleId) }
        return []
    }
}

/// The doctor report prints these; the fork installer checks the
/// accessibility line (granted, or scoped by the user's choice).
/// App names and bundle IDs only — never window titles.
func diagnosticsPermissionLines(permission: WindowControlPermission) -> [String] {
    var lines = ["Permissions:"]
    switch permission {
        case .legacyGranted:
            lines.append("  accessibility: granted")
        case .legacyMissing:
            lines.append("  accessibility: MISSING (required)")
        case .allApps:
            lines.append("  window control: Bypass System Protections (all apps)")
            lines.append("  accessibility: granted")
        case .scoped(let allowed, let denied):
            lines.append("  window control: scoped (Choose Apps) — tiles only authorized apps")
            lines.append("  accessibility: scoped (Choose Apps)")
            if !allowed.isEmpty {
                lines.append("  authorized running apps: \(allowed.map { "\($0.name) (\($0.bundleId))" }.joined(separator: ", "))")
            }
            if !denied.isEmpty {
                lines.append("  not authorized running apps: \(denied.map { "\($0.name) (\($0.bundleId))" }.joined(separator: ", "))")
            }
            if allowed.isEmpty && denied.isEmpty {
                lines.append("  no running regular apps to probe; the grant covers apps that are not running")
            }
        case .none:
            lines.append("  window control: none (System & App Protection Override)")
            lines.append("  accessibility: MISSING (required)")
    }
    lines.append("  screen recording: never required (Mapa is schematic)")
    return lines
}
