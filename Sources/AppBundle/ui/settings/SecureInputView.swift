import AppKit
import Carbon
import SwiftUI

private let iconSize = CGSize(width: 50, height: 50)
private let textSize = CGSize(width: 440, height: 130)

/// The app holding Secure Input, when macOS names it. The window-server
/// session dictionary carries `kCGSSessionSecureInputPID`; it names one
/// holder at a time and can point at `loginwindow` while another app is
/// really keeping Secure Input on, so loginwindow is treated as "unknown"
/// rather than naming the wrong app. Pure over the session dictionary so
/// the resolution is testable without a live password prompt.
func secureInputHolderName(
    session: [String: Any]?,
    resolve: (pid_t) -> (name: String?, bundleId: String?)?,
) -> String? {
    guard let pid = (session?["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value,
          pid > 0,
          let resolved = resolve(pid),
          resolved.bundleId != "com.apple.loginwindow",
          let name = resolved.name, !name.isEmpty
    else { return nil }
    return name
}

@MainActor
func currentSecureInputHolderName() -> String? {
    secureInputHolderName(session: CGSessionCopyCurrentDictionary() as? [String: Any]) { pid in
        NSRunningApplication(processIdentifier: pid).map { ($0.localizedName, $0.bundleIdentifier) }
    }
}

/// Actionable toast body: name the holder when known, say what to do, and
/// that shortcuts resume on their own — no AbacaMux restart needed.
func secureInputToastBody(holderName: String?) -> String {
    if let holderName {
        return "\(holderName) is holding Secure Input, so AbacaMux shortcuts are paused. "
            + "Finish or dismiss its password prompt, click out of the password field, "
            + "or turn off Secure Keyboard Entry in \(holderName). Shortcuts resume automatically."
    }
    return "An app is holding Secure Input, so AbacaMux shortcuts are paused. "
        + "Finish or dismiss any password prompt, click out of the password field, "
        + "or turn off Secure Keyboard Entry in your terminal. Shortcuts resume automatically."
}

enum SecureInputToastDecision: Equatable {
    case none
    case show(key: String)
    case reset
}

/// Anti-spam: one toast per Secure Input episode, and one more only if the
/// named holder changes mid-episode. Refresh runs on every session; the
/// toast must not follow it.
func secureInputToastDecision(active: Bool, holderName: String?, lastToastKey: String?) -> SecureInputToastDecision {
    guard active else { return lastToastKey == nil ? .none : .reset }
    let key = holderName ?? ""
    return key == lastToastKey ? .none : .show(key: key)
}

@MainActor
@Observable
final class SecureInputModel {
    var holderName: String?
}

public final class SecureInputPanel: NSPanelHud {
    @MainActor public static let shared: SecureInputPanel = SecureInputPanel()
    private let model = SecureInputModel()
    private var hostingView: NSHostingView<SecureInputView>?
    private var lastToastKey: String?
    /// Last toast body shown, kept for tests, which never put a panel on screen.
    private(set) var lastToastBody: String?

    override private init() {
        super.init()
    }

    @MainActor
    public func refresh() {
        // Runs on every refresh session. The common case (no Secure Input,
        // panel already hidden, no toast episode open) needs no model write
        // and no close() on an already-closed panel.
        if !IsSecureEventInputEnabled(), !isVisible, lastToastKey == nil, model.holderName == nil {
            return
        }
        let active = TrayMenuModel.shared.isEnabled && IsSecureEventInputEnabled()
            && activeMode.flatMap { config.modes[$0]?.bindings.isEmpty } == false
        let holderName = active ? currentSecureInputHolderName() : nil
        switch secureInputToastDecision(active: active, holderName: holderName, lastToastKey: lastToastKey) {
            case .show(let key):
                lastToastKey = key
                lastToastBody = secureInputToastBody(holderName: holderName)
                if let lastToastBody {
                    NoticePanel.shared.show(title: "Secure Input is on", body: lastToastBody, seconds: 5)
                }
            case .reset:
                lastToastKey = nil
            case .none:
                break
        }
        model.holderName = holderName
        if active {
            if isVisible { return }
            self.contentView?.subviews.removeAll()
            let hosting = NSHostingView(rootView: SecureInputView(model: model))
            hostingView = hosting
            hosting.frame = NSRect(x: 0, y: 0, width: iconSize.width, height: iconSize.height)
            self.contentView?.addSubview(hosting)
            let screen = hudFocusedMonitorVisibleFrame()
            let panelFrame = NSRect(x: screen.maxX - iconSize.width - 20, y: screen.minY + 20, width: iconSize.width, height: iconSize.width)
            self.setFrame(panelFrame, display: true)
            self.orderFrontRegardless()
        } else {
            close()
        }
    }

    public func updateFrame(isMinimized: Bool) {
        let width = isMinimized ? iconSize.width : textSize.width
        let height = isMinimized ? iconSize.height : textSize.height
        hostingView?.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let screen = hudFocusedMonitorVisibleFrame()
        let panelFrame = NSRect(x: screen.maxX - width - 20, y: screen.minY + 20, width: width, height: height)
        self.setFrame(panelFrame, display: true)
    }
}

struct SecureInputView: View {
    var model: SecureInputModel
    @State var isMinimized: Bool = true

    private var message: String {
        secureInputToastBody(holderName: model.holderName)
    }

    var body: some View {
        ZStack(alignment: .center) {
            OverlaySurface(cornerRadius: RadiusToken.section)
            if isMinimized {
                Image(systemName: "lock.shield.fill")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(SpacingToken.xs)
            } else {
                Text(message)
                    .font(.title3)
                    .padding(SpacingToken.m)
            }
        }
        .foregroundStyle(Color.primary.opacity(GlassToken.textPrimary))
        .modifier(ChromeResolvedAppearance())
        .clipShape(RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Secure Input is active")
        .accessibilityValue(isMinimized ? "" : message)
        .accessibilityHint(isMinimized ? "Shows why keyboard shortcuts are unavailable" : "Collapses this message")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
        .onTapGesture(perform: toggle)
        .frame(
            width: isMinimized ? iconSize.width : textSize.width,
            height: isMinimized ? iconSize.height : textSize.height,
        )
    }

    private func toggle() {
        isMinimized.toggle()
        SecureInputPanel.shared.updateFrame(isMinimized: isMinimized)
    }
}
