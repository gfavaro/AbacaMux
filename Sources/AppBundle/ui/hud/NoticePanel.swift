import AppKit
import Common

/// A brief notice near the top-right of the main display, styled like a
/// system notification banner: vibrancy material, app icon, title + body,
/// auto-dismissing.
@MainActor
final class NoticePanel {
    static let shared = NoticePanel()
    private let panel = NSPanelHud()
    private var dismissal: Task<Void, Never>?
    private var generationCounter = GenerationCounter()

    private init() {
        panel.level = .floating
        panel.hasShadow = true
        panel.contentView = NSView()
    }

    func showMinimumSize(appName: String, dimension: String, minimum: CGSize) {
        show(title: "Minimum size reached", body: "\(appName) cannot be resized further in \(dimension). Learned minimum: \(minimum.width > 0 ? String(Int(minimum.width.rounded())) : "unknown") × \(minimum.height > 0 ? String(Int(minimum.height.rounded())) : "unknown").")
    }

    /// The last notice asked for, kept for tests, which never put a panel on screen.
    private(set) var lastNotice: (title: String, body: String)?

    func show(title: String, body: String, seconds: Double = 3) {
        lastNotice = (title, body)
        if isUnitTest { return }
        let current = generationCounter.advance()
        dismissal?.cancel()

        let effect = NSVisualEffectView()
        let hudStyle = applyHudChrome(to: effect, panel: panel, cornerRadius: RadiusToken.section)

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentHuggingPriority(.required, for: .vertical)
        icon.widthAnchor.constraint(equalToConstant: 28).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let titleField = NSTextField(labelWithString: title)
        titleField.font = .systemFont(ofSize: TypographyToken.headline, weight: .semibold)
        titleField.textColor = .labelColor
        let bodyField = NSTextField(wrappingLabelWithString: body)
        bodyField.font = .systemFont(ofSize: TypographyToken.body)
        bodyField.textColor = hudSecondaryTextColor(increasedContrast: hudStyle.increasedContrast)
        bodyField.maximumNumberOfLines = 3
        bodyField.preferredMaxLayoutWidth = 300

        let textStack = NSStackView(views: [titleField, bodyField])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = SpacingToken.xxs

        let stack = NSStackView(views: [icon, textStack])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = SpacingToken.s
        stack.edgeInsets = NSEdgeInsets(top: SpacingToken.m, left: SpacingToken.m, bottom: SpacingToken.m, right: SpacingToken.m)
        effect.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: effect.topAnchor),
            stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
        ])
        panel.contentView = effect

        // Size from the fitting pass (icon + wrapped text + padding),
        // capped so long bodies stay banner-sized.
        effect.layoutSubtreeIfNeeded()
        let fitting = stack.fittingSize
        let width = min(max(fitting.width, 280), 420)
        let height = fitting.height
        panel.setContentSize(NSSize(width: width, height: height))
        // Re-pin the stack after resizing so wrapped text uses the final width.
        bodyField.preferredMaxLayoutWidth = width - 28 - SpacingToken.s - SpacingToken.m * 2
        effect.layoutSubtreeIfNeeded()
        let finalHeight = stack.fittingSize.height
        panel.setContentSize(NSSize(width: width, height: finalHeight))

        let screen = hudFocusedMonitorVisibleFrame()
        panel.setFrameOrigin(CGPoint(x: screen.maxX - width - 12, y: screen.maxY - finalHeight - 12))
        panel.orderFrontRegardless()
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [
                .announcement: "\(title). \(body)",
                .priority: NSNumber(value: NSAccessibilityPriorityLevel.high.rawValue),
            ],
        )
        dismissal = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, self.generationCounter.current == current else { return }
            self.panel.orderOut(nil)
        }
    }
}

/// Visible frame of the screen showing the focused workspace's monitor, so
/// HUDs land where the user is working instead of on `NSScreen.main` (the
/// key-window screen, which a non-activating panel app does not own). The
/// monitor-to-screen mapping is the sidebar's: `monitorAppKitNsScreenScreensId`
/// is the 1-based index into `NSScreen.screens`.
@MainActor
func hudFocusedMonitorVisibleFrame() -> CGRect {
    let monitor = focus.workspace.workspaceMonitor
    let screen = NSScreen.screens.getOrNil(atIndex: monitor.monitorAppKitNsScreenScreensId - 1)
        ?? NSScreen.main
    return screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 800, height: 600)
}
