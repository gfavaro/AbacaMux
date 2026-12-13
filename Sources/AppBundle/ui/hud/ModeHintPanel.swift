import AppKit
import Common
import HotKey
import QuartzCore

/// Which-key HUD: while a non-main mode with `show-indicator` is active,
/// lists that mode's bindings near the bottom of the screen so its keys
/// are discoverable in the moment. Click-through; hides on any mode exit
/// (timeout, Escape binding, unbound key, or explicit `mode main`), when
/// hotkeys are suspended, and when the app is disabled. Sequences group by
/// their prefix key; pressing a prefix narrows the panel to that group
/// (LeaderKey-style), and an expired or invalid step returns it to the
/// root layer.
@MainActor
final class ModeHintPanel {
    static let shared = ModeHintPanel()
    private let panel = NSPanelHud()
    /// One persistent vibrancy view for the panel's lifetime: recreating it
    /// (and the whole hierarchy) on every keypress flashed the material.
    private let effectView = NSVisualEffectView()
    private var contentStack: NSStackView?
    private var isShown = false
    /// Bumped by every show and hide, so a fade-out completion from an
    /// earlier hide cannot order out a panel that was shown again in the
    /// meantime (exit + re-enter inside the 120 ms fade).
    private var visibilityGeneration: UInt64 = 0
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var timeoutBar: CALayer?
    /// Mode-session generation + timeout the drain bar was started for.
    /// Narrowing within one activation must not restart it, but re-entering
    /// the mode (a new generation) must, even with the same timeout value.
    private var timeoutBarKey: String?
    /// Computed hint rows for the current show session, keyed by sequence
    /// path ("" is the root layer). Recomputing them per keystroke re-sorted
    /// every binding and re-derived every cluster title. Entries carry the
    /// `Mode` they were computed from and are only reused while it still
    /// equals the live mode, so a config reload mid-session cannot serve
    /// stale rows; the whole cache clears on hide and on mode change.
    private var hintContentCache: [String: CachedHintContent] = [:]
    private var hintContentCacheModeName: String?
    /// Panel fitting sizes by content key: measuring forces a synchronous
    /// layout of the rebuilt hierarchy on every keystroke.
    private var fittingSizeCache: [String: CGSize] = [:]
    /// Content key of what is currently on screen, so a repeat show of
    /// identical content does not rebuild the AppKit hierarchy.
    private var lastShownContentKey: String?

    private struct CachedHintContent {
        let mode: Mode
        let groups: [HintGroup]
        let title: String?
    }

    private init() {
        panel.level = .floating
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        applyHudChrome(to: effectView, panel: panel, cornerRadius: RadiusToken.section)
        panel.contentView = effectView
    }

    struct HintGroup {
        let rows: [(notation: String, command: String)]
    }

    /// Rows grouped for display: direct bindings first, then one entry row
    /// per sequence prefix. The groups only order the rows; layout flattens
    /// them and balances columns by row count.
    static func hintGroups(for mode: Mode) -> [HintGroup] {
        var groups: [HintGroup] = []
        let direct = (mode.bindings.values.map { (displayBindingNotation($0.descriptionWithKeyNotation), $0.commands.prettyDescription) }
            + mode.tapBindings.values.map { (displayBindingNotation($0.descriptionWithKeyNotation) + " tap", $0.commands.prettyDescription) })
            .sorted { lhs, rhs in lhs.0 == rhs.0 ? lhs.1 < rhs.1 : workspaceTitlePrecedes(lhs.0, rhs.0) }
        if !direct.isEmpty {
            groups.append(HintGroup(rows: direct))
        }
        // Layered root: group *entries only* (`W — Window ›` as one row).
        // A group's items appear solely after entering it (the narrowed
        // layer view); listing them at root defeats the layering. One pass
        // over the sequence bindings accumulates each prefix's cluster
        // title; asking `clusterTitle` per prefix rescanned them all.
        var titlesByPrefix: [Key: ClusterTitleAccumulator] = [:]
        for binding in mode.sequenceBindings.values {
            guard let prefix = binding.prefix else { continue }
            var accumulator = titlesByPrefix[prefix] ?? ClusterTitleAccumulator()
            // A binding that ends at the prefix itself is not under it
            // (`clusterTitle` requires a strictly deeper path).
            if binding.path.count > 1 {
                accumulator.add(commands: binding.commands)
            }
            titlesByPrefix[prefix] = accumulator
        }
        let prefixes = titlesByPrefix.keys
            .sorted(by: { workspaceTitlePrecedes($0.toString(), $1.toString()) })
        if !prefixes.isEmpty {
            let rows = prefixes.map { prefix -> (notation: String, command: String) in
                let notation = displayBindingNotation(prefix.toString())
                let label = titlesByPrefix[prefix]?.title.map { "\($0) ›" } ?? "\(notation) ›"
                return (notation, label)
            }
            groups.append(HintGroup(rows: rows))
        }
        return groups
    }

    /// A cluster title derived from what the bindings under `path` actually
    /// run, never from the prefix key alone: rebinding the Window cluster
    /// from `w` to `v` (or putting workspace commands under `w`) must not
    /// leave a lying title behind. Mixed or unrecognised clusters get no
    /// title and are labelled by their notation instead.
    static func clusterTitle(for mode: Mode, path: [Key]) -> String? {
        var accumulator = ClusterTitleAccumulator()
        for binding in mode.sequenceBindings.values
        where binding.path.count > path.count && binding.path.starts(with: path) {
            accumulator.add(commands: binding.commands)
        }
        return accumulator.title
    }

    /// Single-pass cluster-title derivation: tracks whether every command
    /// head seen so far belongs to each recognised cluster, instead of
    /// materialising all heads and re-scanning them per cluster.
    struct ClusterTitleAccumulator {
        private var hasHeads = false
        private var allWorkspace = true
        private var allMoveWindow = true
        private var allWindow = true

        private static let windowHeads: Set<String> = [
            "focus", "layout", "close", "fullscreen", "resize", "swap",
            "balance-sizes", "join-with", "split", "move-node-to-monitor",
            "workspace-layout", "macos-native-fullscreen", "macos-native-minimize",
        ]

        mutating func add(commands: [any Command]) {
            for command in commands {
                let head = String(command.args.description.split(separator: " ").first ?? "")
                hasHeads = true
                if head != "workspace" { allWorkspace = false }
                if head != "move-node-to-workspace" { allMoveWindow = false }
                if !Self.windowHeads.contains(head) { allWindow = false }
            }
        }

        var title: String? {
            guard hasHeads else { return nil }
            if allWorkspace { return "Go to workspace" }
            if allMoveWindow { return "Move window" }
            if allWindow { return "Window" }
            return nil
        }
    }

    /// Rows for the single layer after `path`: one row per next key, with
    /// `›` when that key opens a deeper layer. Branch rows are labeled by
    /// their derived cluster title when there is one, else by how many
    /// bindings live below them.
    static func nextLayerRows(for mode: Mode, path: [Key]) -> [(notation: String, command: String)] {
        let candidates = mode.sequenceBindings.values
            .filter { $0.path.count > path.count && Array($0.path.prefix(path.count)) == path }
        let byNextKey = Dictionary(grouping: candidates, by: { $0.path[path.count] })
        return byNextKey.map { (nextKey, group) in
            let deeper = group.contains { $0.path.count > path.count + 1 }
            let exact = group.first { $0.path.count == path.count + 1 }
            let notation = displayBindingNotation(nextKey.toString()) + (deeper ? " ›" : "")
            // Branch title from this group alone (bindings strictly below
            // the next key); `clusterTitle` per branch rescanned every
            // sequence binding in the mode.
            var accumulator = ClusterTitleAccumulator()
            for binding in group where binding.path.count > path.count + 1 {
                accumulator.add(commands: binding.commands)
            }
            let command = exact?.commands.prettyDescription
                ?? accumulator.title
                ?? "\(group.count) more"
            return (notation, command)
        }
        .sorted { lhs, rhs in lhs.0 == rhs.0 ? lhs.1 < rhs.1 : workspaceTitlePrecedes(lhs.0, rhs.0) }
    }

    /// Row counts per column for `rowCount` rows: a single column while the
    /// list is short, otherwise as many columns as the height budget needs,
    /// balanced so counts differ by at most one (30 rows in two columns is
    /// 15/15, never a whole-group 29/1 split).
    static func columnSplit(rowCount: Int, maxRowsPerColumn: Int) -> [Int] {
        guard rowCount > 0 else { return [] }
        let budget = max(1, maxRowsPerColumn)
        let columns = rowCount <= 12 && rowCount <= budget ? 1 : max(2, (rowCount + budget - 1) / budget)
        let base = rowCount / columns
        let extra = rowCount % columns
        return (0..<columns).map { base + ($0 < extra ? 1 : 0) }
    }

    /// Session-cached hint content for `path` (empty path = root layer).
    private func cachedHintContent(
        modeName: String,
        mode: Mode,
        path: [Key],
        compute: () -> (groups: [HintGroup], title: String?),
    ) -> (groups: [HintGroup], title: String?) {
        if hintContentCacheModeName != modeName {
            hintContentCache.removeAll()
            hintContentCacheModeName = modeName
        }
        let key = path.map { $0.toString() }.joined(separator: "\u{1}")
        if let cached = hintContentCache[key], cached.mode == mode {
            return (cached.groups, cached.title)
        }
        let computed = compute()
        hintContentCache[key] = CachedHintContent(mode: mode, groups: computed.groups, title: computed.title)
        return computed
    }

    func showSequenceContinuation(path: [Key]) {
        guard isShown, TrayMenuModel.shared.isEnabled, !runtime.hotkeys.hotkeysSuspended,
              let name = activeMode, name != mainModeId,
              let mode = config.modes[name], mode.showIndicator else { return }
        let content = cachedHintContent(modeName: name, mode: mode, path: path) {
            (groups: [HintGroup(rows: Self.nextLayerRows(for: mode, path: path))],
             title: Self.clusterTitle(for: mode, path: path))
        }
        guard let rows = content.groups.first?.rows, !rows.isEmpty else { return }
        var crumb = ([name] + path.map { displayBindingNotation($0.toString()) }).joined(separator: " › ")
        if let title = content.title {
            crumb += " — \(title)"
        }
        // An accepted step re-arms the inactivity deadline, so the drain
        // bar restarts with it.
        show(name: crumb, mode: mode, groups: [HintGroup(rows: rows)], restartTimeoutBar: true)
    }

    func update(restartTimeoutBar: Bool = false) {
        guard !isUnitTest, TrayMenuModel.shared.isEnabled, !runtime.hotkeys.hotkeysSuspended,
              let name = activeMode, name != mainModeId,
              let mode = config.modes[name], mode.showIndicator else {
            hide()
            return
        }
        let groups = cachedHintContent(modeName: name, mode: mode, path: []) {
            (groups: Self.hintGroups(for: mode), title: nil)
        }.groups
        guard !groups.isEmpty else {
            hide()
            return
        }
        show(name: name, mode: mode, groups: groups, restartTimeoutBar: restartTimeoutBar)
    }

    func hide() {
        // The show session is over: cached rows/sizes belong to it alone.
        hintContentCache.removeAll()
        hintContentCacheModeName = nil
        fittingSizeCache.removeAll()
        lastShownContentKey = nil
        guard isShown else { return }
        isShown = false
        visibilityGeneration &+= 1
        let generation = visibilityGeneration
        timeoutBar?.removeFromSuperlayer()
        timeoutBar = nil
        timeoutBarKey = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? 0 : 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.visibilityGeneration == generation, !self.isShown else { return }
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
        })
    }

    private func keyCap(_ text: String) -> NSView {
        let label = NSTextField(labelWithString: text)
        label.font = .monospacedSystemFont(ofSize: TypographyToken.footnote, weight: .semibold)
        label.textColor = .labelColor
        label.alignment = .center
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)

        let cap = NSView()
        cap.wantsLayer = true
        let increasedContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        cap.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(increasedContrast ? 0.16 : 0.08).cgColor
        cap.layer?.borderColor = NSColor.labelColor.withAlphaComponent(increasedContrast ? 0.45 : 0.12).cgColor
        cap.layer?.borderWidth = increasedContrast ? StrokeToken.emphasis : StrokeToken.hairline
        cap.layer?.cornerRadius = 4
        cap.addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: cap.topAnchor, constant: 1),
            label.bottomAnchor.constraint(equalTo: cap.bottomAnchor, constant: -2),
            label.leadingAnchor.constraint(equalTo: cap.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: cap.trailingAnchor, constant: -6),
        ])
        return cap
    }

    private func rowStack(_ rows: [(notation: String, command: String)]) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = SpacingToken.xs
        for row in rows {
            let command = NSTextField(labelWithString: row.command)
            command.font = .systemFont(ofSize: TypographyToken.body)
            command.textColor = hudSecondaryTextColor(increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
            command.lineBreakMode = .byTruncatingTail
            command.maximumNumberOfLines = 1
            let line = NSStackView(views: [keyCap(row.notation), command])
            line.orientation = .horizontal
            line.spacing = SpacingToken.s
            stack.addArrangedSubview(line)
        }
        return stack
    }

    private static func contentKey(name: String, mode: Mode, groups: [HintGroup], screen: CGRect, style: HudSurfaceStyle) -> String {
        var key = "\(name)\u{1}\(mode.timeoutMs)\u{1}\(mode.indicatorColor ?? "")\u{1}\(screen)\u{1}\(style.scheme)\u{1}\(style.material.rawValue)\u{1}\(style.increasedContrast)"
        for group in groups {
            for row in group.rows {
                key += "\u{1}\(row.notation)\u{2}\(row.command)"
            }
        }
        return key
    }

    /// VoiceOver summary for the panel: the mode (or layer) name alone does
    /// not tell a non-visual user what keys are available, so announce how
    /// many bindings are listed and which prefixes open a deeper layer,
    /// following the Notice panel's title-plus-body announcement.
    static func accessibilityAnnouncement(name: String, groups: [HintGroup]) -> String {
        let rows = groups.flatMap(\.rows)
        let prefixes = rows.filter { $0.command.hasSuffix("›") }.map(\.notation)
        var announcement = "\(name). \(rows.count) binding\(rows.count == 1 ? "" : "s")"
        if !prefixes.isEmpty {
            announcement += ", prefixes: \(prefixes.joined(separator: ", "))"
        }
        return announcement
    }

    private func show(name: String, mode: Mode, groups: [HintGroup], restartTimeoutBar: Bool = false) {
        let signpostState = signposter.beginInterval("ModeHintPanel.show")
        defer { signposter.endInterval("ModeHintPanel.show", signpostState) }
        // Re-resolve on every show: theme, custom chrome and accessibility
        // settings can change between activations, and the content key
        // below carries the style so a change rebuilds snapshot colors.
        let hudStyle = applyHudChrome(to: effectView, panel: panel, cornerRadius: RadiusToken.section)
        let screen = hudFocusedMonitorVisibleFrame()
        // Identical content already on screen (repeat update within a
        // session): rebuilding the hierarchy only flashes the material.
        // The timeout bar is untouched unless a restart was requested, and
        // a screen change changes the key.
        let contentKey = Self.contentKey(name: name, mode: mode, groups: groups, screen: screen, style: hudStyle)
        if isShown, !restartTimeoutBar, lastShownContentKey == contentKey {
            return
        }
        lastShownContentKey = contentKey
        let effect = effectView
        let header = NSTextField(labelWithString: name)
        header.font = .systemFont(ofSize: TypographyToken.headline, weight: .semibold)
        header.textColor = mode.indicatorColor.flatMap(workspaceSidebarNSColor(hex:)) ?? .labelColor

        // Height budget: the panel sits 16pt above the screen bottom and
        // must never grow past the visible frame. Rows are ~21pt plus the
        // 4pt stack spacing; header, insets and margins take the rest.
        let maxPanelHeight = max(120, screen.height - 32)
        let maxRowsPerColumn = max(1, Int((maxPanelHeight - 24 - 28) / 25))
        let rows = groups.flatMap(\.rows)
        let split = Self.columnSplit(rowCount: rows.count, maxRowsPerColumn: maxRowsPerColumn)
        var columns: [NSStackView] = []
        var offset = 0
        for count in split {
            columns.append(rowStack(Array(rows[offset..<(offset + count)])))
            offset += count
        }
        let columnsStack = NSStackView(views: columns)
        columnsStack.orientation = split.count > 1 ? .horizontal : .vertical
        columnsStack.alignment = .top
        columnsStack.spacing = split.count > 1 ? SpacingToken.xxl + SpacingToken.xs : SpacingToken.m

        let stack = NSStackView(views: [header, columnsStack])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = SpacingToken.s
        stack.edgeInsets = NSEdgeInsets(top: SpacingToken.m, left: SpacingToken.l, bottom: SpacingToken.m, right: SpacingToken.l)
        contentStack?.removeFromSuperview()
        contentStack = stack
        effect.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: effect.topAnchor),
            stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
        ])
        // Fitting size depends only on the header/rows and the column
        // split; reuse it instead of forcing a synchronous layout of the
        // freshly built hierarchy on every keystroke. The stack still
        // lays out normally when the panel frame is applied.
        let fittingKey = contentKey + "|\(split)"
        let fitting: CGSize
        if let cached = fittingSizeCache[fittingKey] {
            fitting = cached
        } else {
            effect.layoutSubtreeIfNeeded()
            fitting = stack.fittingSize
            if fittingSizeCache.count > 64 { fittingSizeCache.removeAll() }
            fittingSizeCache[fittingKey] = fitting
        }
        let width = min(max(fitting.width, 220), max(220, screen.width - 32))
        let height = min(fitting.height, maxPanelHeight)

        // Timeout hairline: drains linearly over the mode's timeout, from
        // the right edge toward the left (scale anchored at the left, so
        // resizing the panel mid-drain keeps the elapsed proportion). It is
        // keyed by mode-session generation, so re-entering the mode restarts
        // it even when the timeout value is unchanged; a timeout of 0
        // removes it instead of leaving a stale bar behind.
        if mode.timeoutMs > 0 {
            let barKey = "\(runtime.hotkeys.modeSession.generation):\(mode.timeoutMs)"
            if restartTimeoutBar || timeoutBarKey != barKey || timeoutBar == nil {
                timeoutBar?.removeFromSuperlayer()
                let bar = CALayer()
                bar.backgroundColor = (mode.indicatorColor.flatMap(workspaceSidebarNSColor(hex:)) ?? .labelColor)
                    .withAlphaComponent(hudStyle.increasedContrast ? 0.9 : 0.55).cgColor
                bar.anchorPoint = CGPoint(x: 0, y: 0)
                bar.position = CGPoint(x: 12, y: 0)
                bar.bounds = CGRect(x: 0, y: 0, width: width - 24, height: 2)
                effect.layer?.addSublayer(bar)
                // Reduce Motion: the bar stays full-width and static
                // instead of draining.
                if !reduceMotion {
                let drain = CABasicAnimation(keyPath: "transform.scale.x")
                drain.fromValue = 1
                drain.toValue = 0
                drain.duration = Double(mode.timeoutMs) / 1000
                drain.timingFunction = CAMediaTimingFunction(name: .linear)
                // Hold the drained state instead of resurrecting full-width
                // when the animation completes.
                drain.fillMode = .forwards
                drain.isRemovedOnCompletion = false
                bar.add(drain, forKey: "drain")
                }
                timeoutBar = bar
                timeoutBarKey = barKey
            } else if let bar = timeoutBar {
                bar.bounds = CGRect(x: 0, y: 0, width: width - 24, height: 2)
            }
        } else {
            timeoutBar?.removeFromSuperlayer()
            timeoutBar = nil
            timeoutBarKey = nil
        }

        // Bottom edge stays pinned 16pt above the screen bottom, centered
        // horizontally; size changes morph (no instant teleport/resize).
        let targetFrame = NSRect(x: screen.midX - width / 2, y: screen.minY + 16, width: width, height: height)
        let wasShown = isShown
        visibilityGeneration &+= 1
        panel.orderFrontRegardless()
        isShown = true
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [
                .announcement: Self.accessibilityAnnouncement(name: name, groups: groups),
                .priority: NSNumber(value: NSAccessibilityPriorityLevel.high.rawValue),
            ],
        )
        if wasShown {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = reduceMotion ? 0 : 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
            panel.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = reduceMotion ? 0 : 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        }
    }
}
