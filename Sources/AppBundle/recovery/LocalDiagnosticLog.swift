import Common
import Foundation

/// Local-only diagnostic log: launch / clean-exit markers plus startup
/// and config failures, appended to a private file in Application
/// Support. No telemetry, no network — the file exists so `doctor` (and
/// the user) can tell whether the previous session crashed, was killed,
/// or lost power, instead of guessing from window state alone.
///
/// A crash cannot write its own epitaph, so the signal is absence: a
/// `launch` line with no following `clean-exit` means the previous
/// session ended uncleanly. The next launch records that finding once.
struct LocalDiagnosticLog {
    let url: URL
    /// Rotate (keep the newest half) past this size; the log is a
    /// breadcrumb trail, not an archive.
    var maxBytes = 256 * 1024

    static var standardUrl: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(winMuxAppSupportDirectoryName, isDirectory: true)
            .appendingPathComponent("diagnostics.log")
    }

    func lines() -> [String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }

    /// Whether the last recorded session ended without a clean exit.
    /// Nil when the log holds no lifecycle marker yet (first run).
    func previousSessionEndedUncleanly() -> Bool? {
        diagnosticPreviousSessionEndedUncleanly(lines: lines())
    }

    func append(event: String, detail: String = "", date: Date = Date()) {
        assertTestWriteIsTemporary(url)
        let line = diagnosticLogLine(date: date, event: event, detail: detail) + "\n"
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) {
                guard FileManager.default.createFile(
                    atPath: url.path, contents: nil,
                    attributes: [.posixPermissions: 0o600]) else { return }
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
            try handle.synchronize()
            rotateIfNeeded()
        } catch {
            // Diagnostics must never take the app down with them.
            NSLog("AbacaMux: unable to write diagnostic log: %@", error.localizedDescription)
        }
    }

    private func rotateIfNeeded() {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int,
              size > maxBytes else { return }
        let kept = diagnosticLogTail(lines: lines(), maxBytes: maxBytes / 2)
        try? writePrivateData(Data(kept.utf8), to: url)
    }
}

func diagnosticLogLine(date: Date, event: String, detail: String) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    // One event per line, whatever the detail contains: window titles
    // and paths never belong here, and a stray newline would forge a
    // lifecycle marker.
    let cleanDetail = detail
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
    return cleanDetail.isEmpty
        ? "\(formatter.string(from: date)) \(event)"
        : "\(formatter.string(from: date)) \(event) \(cleanDetail)"
}

func diagnosticPreviousSessionEndedUncleanly(lines: [String]) -> Bool? {
    for line in lines.reversed() {
        // "<iso8601> <event> [detail]"
        let event = line.split(separator: " ", maxSplits: 2).dropFirst().first.map(String.init)
        switch event {
            case "launch": return true
            case "clean-exit": return false
            default: continue
        }
    }
    return nil
}

/// Newest lines fitting the byte budget, oldest dropped first. The last
/// lifecycle marker is always kept, even if it alone busts the budget,
/// so rotation cannot erase the crash signal.
func diagnosticLogTail(lines: [String], maxBytes: Int) -> String {
    var kept: [String] = []
    var bytes = 0
    for line in lines.reversed() {
        let cost = line.utf8.count + 1
        if bytes + cost > maxBytes, !kept.isEmpty { break }
        kept.append(line)
        bytes += cost
    }
    return kept.reversed().map { $0 + "\n" }.joined()
}

/// App-lifecycle recording, wired from startup and termination. Guarded
/// out of unit tests so the suite never touches the real log.
@MainActor
enum DiagnosticLogRecorder {
    private static var log: LocalDiagnosticLog { LocalDiagnosticLog(url: LocalDiagnosticLog.standardUrl) }
    private(set) static var previousSessionEndedUncleanly: Bool?

    static func recordLaunch() {
        guard !isUnitTest else { return }
        let log = log
        previousSessionEndedUncleanly = log.previousSessionEndedUncleanly()
        if previousSessionEndedUncleanly == true {
            log.append(event: "previous-unclean-exit",
                       detail: "previous session ended without a clean exit (crash, kill, or power loss)")
        }
        log.append(event: "launch",
                   detail: "version=\(winMuxAppVersion) git=\(gitShortHash) pid=\(ProcessInfo.processInfo.processIdentifier)")
    }

    static func recordCleanExit() {
        guard !isUnitTest else { return }
        log.append(event: "clean-exit")
    }

    static func record(event: String, detail: String) {
        guard !isUnitTest else { return }
        log.append(event: event, detail: detail)
    }
}
