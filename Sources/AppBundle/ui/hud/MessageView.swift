import AppKit
import Common

/// Presentation queue for modal alerts: one alert on screen at a time, the
/// rest wait their turn instead of being dropped. Consecutive duplicates
/// (the same config error reported by every reload) collapse into one.
struct MessageQueue {
    private(set) var presenting: Message?
    private var waiting: [Message] = []

    var waitingCount: Int { waiting.count }

    /// Returns true when the caller should present `message` now.
    mutating func enqueue(_ message: Message) -> Bool {
        if presenting == message || waiting.contains(message) { return false }
        if presenting == nil {
            presenting = message
            return true
        }
        waiting.append(message)
        return false
    }

    /// The presenting alert was dismissed; returns the next one to present.
    mutating func finishPresenting() -> Message? {
        presenting = waiting.isEmpty ? nil : waiting.removeFirst()
        return presenting
    }

    /// Drops everything still waiting (the presenting alert stays up until
    /// the user dismisses it).
    mutating func clearWaiting() {
        waiting = []
    }
}

/// Error/warning presentation. Errors are system alerts: native icon,
/// title, informative text, and standard buttons — the box macOS itself
/// would show. (The previous custom SwiftUI window with an editable text
/// editor as its body was neither native-looking nor safe.)
@MainActor
public final class MessageModel {
    public static let shared = MessageModel()
    public var message: Message? = nil {
        didSet {
            guard !suppressEnqueue, !isUnitTest else { return }
            if let message {
                if queue.enqueue(message) { present(message) }
            } else {
                // Clearing the message (a successful reload) drops alerts
                // still waiting behind the one on screen.
                queue.clearWaiting()
            }
        }
    }
    private var queue = MessageQueue()
    /// Set while mirroring the queue's presenting message back into
    /// `message`, so that assignment does not enqueue it a second time.
    private var suppressEnqueue = false

    private init() {}

    @MainActor
    private func present(_ message: Message) {
        guard !isUnitTest else { return }
        // Detached from the caller's session: present() is called from
        // inside light sessions (config reload), and a synchronous
        // runModal there wedges the whole session queue — every later
        // CLI/installer command hangs until the user clicks. The session
        // must complete; the alert lives on its own task.
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if let next = self.queue.finishPresenting() {
                    self.suppressEnqueue = true
                    self.message = next
                    self.suppressEnqueue = false
                    self.present(next)
                } else if self.message == message {
                    self.suppressEnqueue = true
                    self.message = nil
                    self.suppressEnqueue = false
                }
            }

            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = message.description
            alert.informativeText = message.body

            var reloadToken: RunSessionGuard?
            if message.type == .config, let token = RunSessionGuard.isServerEnabled {
                reloadToken = token
                alert.addButton(withTitle: "Reload Config")
            }
            if message.type == .config {
                alert.addButton(withTitle: "Open Config")
            }
            let closeButton = alert.addButton(withTitle: "Close")
            closeButton.keyEquivalent = "\r"

            alert.window.orderFrontRegardless()
            let response = alert.runModal()
            // Buttons answer in add order starting at alertFirstButtonReturn.
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if let reloadToken, index == 0 {
                await runUnattendedLightSession(.menuBarButton, reloadToken) { _ = try await reloadConfig() }
            } else if message.type == .config, index == (reloadToken == nil ? 0 : 1) {
                openConfigFile()
            }
        }
    }
}

public enum MessageType {
    case config
}

public struct Message: Hashable, Equatable {
    public let type: MessageType
    public let title: String
    public let description: String
    public let body: String

    init(type: MessageType = .config, title: String = winMuxAppName, description: String, body: String) {
        self.type = type
        self.title = title
        self.description = description
        self.body = body
    }
}
