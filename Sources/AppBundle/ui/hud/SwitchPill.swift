import AppKit
import Common
import SwiftUI

/// Where a workspace switch came from. The pill shows only for origins the
/// user did not already see happen: keyboard, horizontal gesture, CLI,
/// external app activation and move-workspace-to-monitor. Mapa, Tray menu
/// and HoverBar switches are already visible in the surface that made them,
/// and focus-within / window open-close / repeat-current produce no
/// per-monitor active-workspace diff at all, so they never reach the pill.
enum SwitchPillOrigin: Equatable, Sendable {
    case keyboard, gesture, cli, externalActivation, moveWorkspaceToMonitor
    case mapa, tray, hoverBar, other

    var showsPill: Bool {
        switch self {
            case .keyboard, .gesture, .cli, .externalActivation, .moveWorkspaceToMonitor: true
            case .mapa, .tray, .hoverBar, .other: false
        }
    }
}

/// Origin plumbing through refresh sessions: the session event names the
/// origin. Mapa, Tray and HoverBar all run as `.menuBarButton`, which is
/// suppressed as one class; AX/focus/startup/display events are `.other`.
func switchPillOrigin(for event: RefreshSessionEvent) -> SwitchPillOrigin {
    switch event {
        case .hotkeyBinding: .keyboard
        case .socketServer: .cli
        case .globalObserver("workspaceSwipe"): .gesture
        case .globalObserver(let name)
            where name == NSWorkspace.didActivateApplicationNotification.rawValue:
            .externalActivation
        case .menuBarButton: .tray
        default: .other
    }
}

/// Set by `move-workspace-to-monitor` when it actually moves a workspace, so
/// a Settings-driven move (a `.menuBarButton` session) still shows the pill
/// on the display it landed on. The Mapa's own show-on-display path does not
/// run that command, so Mapa moves stay suppressed. Consumed and cleared by
/// the session that ends next; cleared at every session start so a stale
/// value can never leak into an unrelated switch.
@MainActor var pendingSwitchPillOriginOverride: SwitchPillOrigin?

/// Per-monitor active workspace, keyed by the Mapa monitor key (display
/// top-left corner). Captured at session start, diffed at session end: only
/// a confirmed switch on a display produces a diff entry.
struct SwitchPillSnapshot: Equatable {
    var activeByMonitorKey: [String: WorkspaceId] = [:]

    /// Monitor keys whose active workspace changed. A display that appeared
    /// or vanished mid-session is topology, not a switch, and is skipped.
    func changedMonitorKeys(to after: SwitchPillSnapshot) -> [String] {
        activeByMonitorKey.keys.filter { key in
            guard let before = activeByMonitorKey[key], let now = after.activeByMonitorKey[key] else { return false }
            return before != now
        }.sorted()
    }
}

/// Which changed display the pill lands on when several changed (a
/// move-workspace-to-monitor changes source and target): the focused
/// workspace's display wins, otherwise the first changed key. Only that one
/// display shows a pill.
func switchPillTargetMonitorKey(changed: [String], focusedMonitorKey: String?) -> String? {
    if let focusedMonitorKey, changed.contains(focusedMonitorKey) { return focusedMonitorKey }
    return changed.first
}

/// One pill cell. App icons only — window titles never enter this model.
struct SwitchPillCell: Identifiable, Equatable {
    let id: String // workspace name (identity)
    let displayName: String
    let appBundleIds: [String] // distinct, in window order, for icon lookup
    let isCurrent: Bool
    let isEmptyPersistent: Bool

    static func == (lhs: SwitchPillCell, rhs: SwitchPillCell) -> Bool {
        lhs.id == rhs.id && lhs.displayName == rhs.displayName
            && lhs.appBundleIds == rhs.appBundleIds
            && lhs.isCurrent == rhs.isCurrent && lhs.isEmptyPersistent == rhs.isEmptyPersistent
    }
}

/// Overflow: at most `limit` cells, windowed so the current cell stays as
/// centred as the ends allow.
func switchPillWindowedCells(_ cells: [SwitchPillCell], limit: Int = 9) -> [SwitchPillCell] {
    guard cells.count > limit, limit > 0 else { return cells }
    let current = cells.firstIndex(where: \.isCurrent) ?? 0
    var start = current - limit / 2
    start = min(max(start, 0), cells.count - limit)
    return Array(cells[start ..< start + limit])
}

/// Pill frame inside a display's visible frame: centred horizontally,
/// anchored to the bottom (default) or top edge with a margin, so the Dock
/// and notch/menu bar — already excluded from the visible frame — are
/// cleared in both positions.
func switchPillFrame(visibleFrame: CGRect, size: CGSize, position: SwitchPillPosition,
                     margin: CGFloat = 16) -> CGRect {
    let width = min(size.width, max(0, visibleFrame.width - margin * 2))
    let x = visibleFrame.midX - width / 2
    let y = position == .bottom
        ? visibleFrame.minY + margin
        : visibleFrame.maxY - size.height - margin
    return CGRect(x: x, y: y, width: width, height: size.height)
}

/// Timing from the spec: 140ms in, 900ms hold after the last switch, 220ms
/// out. Rapid switches coalesce: the panel stays up, the marker slides to
/// the new current cell and the hold restarts.
enum SwitchPillTiming {
    static let fadeIn: Double = 0.14
    static let hold: Double = 0.9
    static let fadeOut: Double = 0.22
}

@MainActor
func captureSwitchPillSnapshot() -> SwitchPillSnapshot {
    var snapshot = SwitchPillSnapshot()
    for monitor in sortedMonitors {
        snapshot.activeByMonitorKey[mapaMonitorKey(monitor)] = monitor.activeWorkspace.id
    }
    return snapshot
}

/// Cells for one display in Mapa order: occupied workspaces, the current
/// one, and empty persistent slots. Empty transient workspaces are noise
/// here and stay out.
@MainActor
func switchPillCells(on monitor: Monitor) -> [SwitchPillCell] {
    let current = monitor.activeWorkspace
    var cells: [SwitchPillCell] = []
    var seen = Set<String>()
    for workspace in orderedWorkspacesForPresentation() {
        guard seen.insert(workspace.name).inserted else { continue }
        guard workspace.workspaceMonitor.rect == monitor.rect else { continue }
        let windows = workspace.allLeafWindowsRecursive + workspace.floatingWindows
        let isCurrent = workspace === current
        let isEmptyPersistent = windows.isEmpty && workspace.isConfiguredPersistent
        guard !windows.isEmpty || isCurrent || isEmptyPersistent else { continue }
        var bundleIds: [String] = []
        for window in windows {
            if let bundleId = window.app.rawAppBundleId, !bundleIds.contains(bundleId) {
                bundleIds.append(bundleId)
            }
        }
        cells.append(SwitchPillCell(
            id: workspace.name,
            displayName: workspaceDisplayName(workspace.name),
            appBundleIds: bundleIds,
            isCurrent: isCurrent,
            isEmptyPersistent: isEmptyPersistent,
        ))
    }
    return switchPillWindowedCells(cells)
}

/// Session-start capture. Only origins that can show the pill pay for the
/// snapshot; `.menuBarButton` is included because a Settings-driven
/// move-workspace-to-monitor runs there and sets the origin override.
@MainActor
func captureSwitchPillSnapshotIfNeeded(_ event: RefreshSessionEvent) -> SwitchPillSnapshot {
    pendingSwitchPillOriginOverride = nil
    guard config.switchPill == .icons else { return SwitchPillSnapshot() }
    let origin = switchPillOrigin(for: event)
    guard origin.showsPill || origin == .tray else { return SwitchPillSnapshot() }
    return captureSwitchPillSnapshot()
}

/// Session-end hook, called by both refresh session kinds after layout.
/// Shows the pill only on a confirmed per-monitor switch from a showing
/// origin; everything else is a no-op.
@MainActor
func presentSwitchPillIfNeeded(event: RefreshSessionEvent, before: SwitchPillSnapshot) {
    let override = pendingSwitchPillOriginOverride
    pendingSwitchPillOriginOverride = nil
    guard config.switchPill == .icons, TrayMenuModel.shared.isEnabled else { return }
    let origin = override ?? switchPillOrigin(for: event)
    guard origin.showsPill else { return }
    let after = captureSwitchPillSnapshot()
    let changed = before.changedMonitorKeys(to: after)
    guard let targetKey = switchPillTargetMonitorKey(
        changed: changed, focusedMonitorKey: mapaMonitorKey(focus.workspace.workspaceMonitor)),
        let monitor = sortedMonitors.first(where: { mapaMonitorKey($0) == targetKey })
    else { return }
    SwitchPillPanel.shared.present(cells: switchPillCells(on: monitor), monitor: monitor, origin: origin)
}

@MainActor
@Observable
final class SwitchPillModel {
    var cells: [SwitchPillCell] = []
    var currentId: String?
}

@MainActor
final class SwitchPillPanel {
    static let shared = SwitchPillPanel()
    private let panel = NSPanelHud()
    private let model = SwitchPillModel()
    private var dismissal: Task<Void, Never>?
    private var generationCounter = GenerationCounter()
    /// Last presentation, kept for tests, which never put a panel on screen.
    private(set) var lastPresented: (cells: [SwitchPillCell], origin: SwitchPillOrigin)?

    private init() {
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
    }

    func present(cells: [SwitchPillCell], monitor: Monitor, origin: SwitchPillOrigin) {
        guard !cells.isEmpty else { return }
        lastPresented = (cells, origin)
        if isUnitTest { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let wasVisible = panel.isVisible
        model.cells = cells
        model.currentId = cells.first(where: \.isCurrent)?.id

        let hosting = NSHostingView(rootView: SwitchPillView(model: model, reduceMotion: reduceMotion))
        let fitting = hosting.fittingSize
        let screen = NSScreen.screens.getOrNil(atIndex: monitor.monitorAppKitNsScreenScreensId - 1)
            ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 800, height: 600)
        let frame = switchPillFrame(visibleFrame: visible, size: fitting, position: config.switchPillPosition)
        hosting.frame = CGRect(origin: .zero, size: frame.size)
        panel.contentView = hosting
        panel.setFrame(frame, display: true)

        let generation = generationCounter.advance()
        dismissal?.cancel()
        if !wasVisible {
            panel.alphaValue = reduceMotion ? 1 : 0
            panel.orderFrontRegardless()
            if !reduceMotion {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = SwitchPillTiming.fadeIn
                    panel.animator().alphaValue = 1
                }
            }
        } else {
            panel.alphaValue = 1
        }
        if let current = cells.first(where: \.isCurrent) {
            // Announce without stealing focus: the panel is non-activating
            // and ignores the mouse; VoiceOver hears the workspace name.
            NSAccessibility.post(
                element: panel,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: "Workspace \(current.displayName)",
                    .priority: NSNumber(value: NSAccessibilityPriorityLevel.medium.rawValue),
                ],
            )
        }
        dismissal = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(SwitchPillTiming.hold))
            guard let self, self.generationCounter.current == generation else { return }
            if reduceMotion {
                self.panel.orderOut(nil)
                return
            }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = SwitchPillTiming.fadeOut
                self.panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.generationCounter.current == generation else { return }
                    self.panel.orderOut(nil)
                    self.panel.alphaValue = 1
                }
            })
        }
    }
}

/// Everforest green, matching the app icon foreground: the marker that
/// travels to the current cell.
private let switchPillMarkerColor = Color(red: 0xA7 / 255, green: 0xC0 / 255, blue: 0x80 / 255)

struct SwitchPillView: View {
    var model: SwitchPillModel
    var reduceMotion: Bool
    @Namespace private var markerNamespace

    var body: some View {
        HStack(alignment: .center, spacing: SpacingToken.xs) {
            ForEach(model.cells) { cell in
                cellView(cell)
            }
        }
        .padding(.horizontal, SpacingToken.m)
        .padding(.vertical, SpacingToken.s)
        .background { OverlaySurface(cornerRadius: 22) }
        .modifier(ChromeResolvedAppearance())
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .animation(reduceMotion ? nil : .easeInOut(duration: SwitchPillTiming.fadeIn), value: model.currentId)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.cells.first(where: \.isCurrent).map { "Workspace \($0.displayName)" } ?? "Workspace")
    }

    @ViewBuilder
    private func cellView(_ cell: SwitchPillCell) -> some View {
        VStack(spacing: SpacingToken.xxs) {
            HStack(spacing: SpacingToken.xxs) {
                if cell.appBundleIds.isEmpty {
                    Image(systemName: "square.dashed")
                        .font(.system(size: cell.isCurrent ? 18 : 14))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(cell.appBundleIds.prefix(cell.isCurrent ? 4 : 3)), id: \.self) { bundleId in
                        if let icon = appIcon(bundleId: bundleId) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: cell.isCurrent ? 22 : 16, height: cell.isCurrent ? 22 : 16)
                        }
                    }
                }
                if cell.isCurrent {
                    Text(cell.displayName)
                        .font(.system(size: TypographyToken.headline, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, cell.isCurrent ? SpacingToken.s : SpacingToken.xs)
            .padding(.vertical, SpacingToken.xs)
            .background {
                if cell.isCurrent {
                    RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                        .fill(Color.primary.opacity(GlassToken.fillActive))
                }
            }
            // The marker travels between cells on rapid switches.
            if cell.isCurrent {
                Capsule()
                    .fill(switchPillMarkerColor)
                    .frame(width: 18, height: 3)
                    .matchedGeometryEffect(id: "switch-pill-marker", in: markerNamespace)
            } else {
                Color.clear.frame(width: 18, height: 3)
            }
        }
        .opacity(cell.isEmptyPersistent && !cell.isCurrent ? 0.55 : 1)
    }

    private func appIcon(bundleId: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
    }
}
