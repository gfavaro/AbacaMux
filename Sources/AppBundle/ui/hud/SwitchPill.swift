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

/// Labs swipe scrub: while a horizontal workspace swipe is in flight the
/// pill previews the target and follows the fingers. Progress is macOS's
/// own 0...1 travel; swiping back lowers it, so the preview retreats with
/// the fingers and a release that does not commit cancels it outright.
/// Nothing here switches a workspace — only release can, as before.
enum SwitchPillScrub {
    /// How far the pill travels with the fingers at full progress.
    static let maxOffset: CGFloat = 28

    static func clampedProgress(_ progress: Double) -> Double {
        min(1, max(0, progress))
    }

    /// Fingers move left toward the next workspace and right toward the
    /// previous one, so the pill travels the same way.
    static func offset(progress: Double, isNext: Bool) -> CGFloat {
        (isNext ? -1 : 1) * maxOffset * CGFloat(clampedProgress(progress))
    }

    /// The preview firms up as the swipe approaches the commit point.
    static func alpha(progress: Double) -> CGFloat {
        0.45 + 0.55 * CGFloat(clampedProgress(progress))
    }

    /// Scrub is Labs-only and horizontal-only, and respects the pill's own
    /// off switch.
    static func isEnabled(labsSwipeScrub: Bool, axis: WorkspaceSwipeAxis,
                          pillMode: SwitchPillMode) -> Bool {
        labsSwipeScrub && axis == .horizontal && pillMode == .icons
    }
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
    /// Labs swipe scrub preview: the workspace the fingers are heading to
    /// and how far they have travelled. Nil outside a scrub.
    var scrubTargetId: String?
    var scrubProgress: Double = 0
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
    /// Scrub preview state: the frame the pill rests at, so finger travel
    /// offsets from there, and the direction of travel. Kept for tests.
    private(set) var scrubState: (targetId: String, progress: Double, isNext: Bool)?
    private var scrubBaseFrame: CGRect?

    private init() {
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
    }

    func present(cells: [SwitchPillCell], monitor: Monitor, origin: SwitchPillOrigin) {
        guard !cells.isEmpty else { return }
        // A confirmed switch supersedes any scrub preview in flight.
        scrubState = nil
        scrubBaseFrame = nil
        model.scrubTargetId = nil
        model.scrubProgress = 0
        lastPresented = (cells, origin)
        if isUnitTest { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let wasVisible = panel.isVisible
        model.cells = cells
        model.currentId = cells.first(where: \.isCurrent)?.id

        let hosting = NSHostingView(rootView: SwitchPillView(model: model, reduceMotion: reduceMotion, size: config.switchPillSize))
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

    /// Labs swipe scrub preview: shows the pill for the display being
    /// swiped, offset with the fingers, with the target cell warming up.
    /// No dismissal timer and no VoiceOver announcement — nothing has
    /// switched yet. A committing release hands over to `present`, which
    /// replaces this preview with the confirmed pill; a cancelled release
    /// calls `cancelScrub`.
    func presentScrub(cells: [SwitchPillCell], monitor: Monitor, targetId: String,
                      progress: Double, isNext: Bool) {
        guard !cells.isEmpty else { return }
        let progress = SwitchPillScrub.clampedProgress(progress)
        scrubState = (targetId, progress, isNext)
        if isUnitTest { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        dismissal?.cancel()
        _ = generationCounter.advance()
        model.cells = cells
        model.currentId = cells.first(where: \.isCurrent)?.id
        model.scrubTargetId = targetId
        model.scrubProgress = progress
        let hosting = NSHostingView(rootView: SwitchPillView(model: model, reduceMotion: reduceMotion, size: config.switchPillSize))
        let fitting = hosting.fittingSize
        let screen = NSScreen.screens.getOrNil(atIndex: monitor.monitorAppKitNsScreenScreensId - 1)
            ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 800, height: 600)
        let frame = switchPillFrame(visibleFrame: visible, size: fitting, position: config.switchPillPosition)
        scrubBaseFrame = frame
        hosting.frame = CGRect(origin: .zero, size: frame.size)
        panel.contentView = hosting
        applyScrubFrame(progress: progress, isNext: isNext, reduceMotion: reduceMotion)
        panel.orderFrontRegardless()
    }

    /// Finger travel during the scrub, including swiping back: the pill
    /// retreats with the fingers.
    func updateScrub(progress: Double) {
        guard let scrub = scrubState else { return }
        let progress = SwitchPillScrub.clampedProgress(progress)
        scrubState = (scrub.targetId, progress, scrub.isNext)
        if isUnitTest { return }
        model.scrubProgress = progress
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        applyScrubFrame(progress: progress, isNext: scrub.isNext, reduceMotion: reduceMotion)
    }

    /// The swipe was taken back (or became invalid): the preview goes away
    /// and no workspace switch follows from it.
    func cancelScrub() {
        guard scrubState != nil else { return }
        scrubState = nil
        scrubBaseFrame = nil
        model.scrubTargetId = nil
        model.scrubProgress = 0
        if isUnitTest { return }
        dismissal?.cancel()
        let generation = generationCounter.advance()
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            panel.orderOut(nil)
            panel.alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = SwitchPillTiming.fadeOut
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.generationCounter.current == generation else { return }
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
            }
        })
    }

    private func applyScrubFrame(progress: Double, isNext: Bool, reduceMotion: Bool) {
        guard let base = scrubBaseFrame else { return }
        // Reduce Motion keeps the preview still and fully opaque; the
        // target cell still warms up in the view.
        let offset = reduceMotion ? 0 : SwitchPillScrub.offset(progress: progress, isNext: isNext)
        panel.setFrame(base.offsetBy(dx: offset, dy: 0), display: true)
        panel.alphaValue = reduceMotion ? 1 : SwitchPillScrub.alpha(progress: progress)
    }
}

/// Everforest green, matching the app icon foreground: the marker that
/// travels to the current cell.
private let switchPillMarkerColor = Color(red: 0xA7 / 255, green: 0xC0 / 255, blue: 0x80 / 255)

struct SwitchPillView: View {
    var model: SwitchPillModel
    var reduceMotion: Bool
    /// `switch-pill-size`; medium (the default) is the original geometry.
    var size: SwitchPillSize = .medium
    private var metrics: SwitchPillMetrics { size.metrics }
    @Namespace private var markerNamespace

    var body: some View {
        HStack(alignment: .center, spacing: metrics.cellSpacing) {
            ForEach(model.cells) { cell in
                cellView(cell)
            }
        }
        .padding(.horizontal, metrics.horizontalPadding)
        .padding(.vertical, metrics.verticalPadding)
        .background { OverlaySurface(cornerRadius: metrics.cornerRadius) }
        .modifier(ChromeResolvedAppearance())
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous))
        .animation(reduceMotion ? nil : .easeInOut(duration: SwitchPillTiming.fadeIn), value: model.currentId)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.cells.first(where: \.isCurrent).map { "Workspace \($0.displayName)" } ?? "Workspace")
    }

    @ViewBuilder
    private func cellView(_ cell: SwitchPillCell) -> some View {
        VStack(spacing: metrics.cellContentSpacing) {
            HStack(spacing: metrics.iconSpacing) {
                if cell.appBundleIds.isEmpty {
                    Image(systemName: "square.dashed")
                        .font(.system(size: cell.isCurrent ? metrics.currentEmptySymbolSize : metrics.otherEmptySymbolSize))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(cell.appBundleIds.prefix(cell.isCurrent ? 4 : 3)), id: \.self) { bundleId in
                        if let icon = appIcon(bundleId: bundleId) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: cell.isCurrent ? metrics.currentIconSize : metrics.otherIconSize,
                                       height: cell.isCurrent ? metrics.currentIconSize : metrics.otherIconSize)
                        }
                    }
                }
                if cell.isCurrent {
                    Text(cell.displayName)
                        .font(.system(size: metrics.nameFontSize, weight: .semibold))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, cell.isCurrent ? metrics.currentCellHorizontalPadding : metrics.otherCellHorizontalPadding)
            .padding(.vertical, metrics.cellVerticalPadding)
            .background {
                if cell.isCurrent {
                    RoundedRectangle(cornerRadius: metrics.cellCornerRadius, style: .continuous)
                        .fill(Color.primary.opacity(GlassToken.fillActive))
                } else if cell.id == model.scrubTargetId {
                    // Labs swipe scrub: the target warms up with finger
                    // travel and cools again when swiping back.
                    RoundedRectangle(cornerRadius: metrics.cellCornerRadius, style: .continuous)
                        .fill(switchPillMarkerColor.opacity(0.35 * model.scrubProgress))
                }
            }
            // The marker travels between cells on rapid switches. During a
            // scrub the target grows its own marker with finger travel.
            if cell.isCurrent {
                Capsule()
                    .fill(switchPillMarkerColor)
                    .frame(width: metrics.markerWidth, height: metrics.markerHeight)
                    .matchedGeometryEffect(id: "switch-pill-marker", in: markerNamespace)
            } else if cell.id == model.scrubTargetId {
                Capsule()
                    .fill(switchPillMarkerColor.opacity(model.scrubProgress))
                    .frame(width: max(metrics.markerHeight, metrics.markerWidth * CGFloat(model.scrubProgress)),
                           height: metrics.markerHeight)
            } else {
                Color.clear.frame(width: metrics.markerWidth, height: metrics.markerHeight)
            }
        }
        .opacity(cell.isEmptyPersistent && !cell.isCurrent ? 0.55 : 1)
    }

    private func appIcon(bundleId: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
    }
}
