@testable import AppBundle
import XCTest

@MainActor
final class LocalDiagnosticLogTest: XCTestCase {
    private func temporaryLog() -> LocalDiagnosticLog {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("abacamux-diagnostics-test-\(UUID().uuidString)/diagnostics.log")
        addTeardownBlock { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return LocalDiagnosticLog(url: url)
    }

    func testPreviousSessionDetection() {
        XCTAssertNil(diagnosticPreviousSessionEndedUncleanly(lines: []))
        XCTAssertNil(diagnosticPreviousSessionEndedUncleanly(lines: ["2026-01-01T00:00:00Z config-reload-failed x"]))
        XCTAssertEqual(diagnosticPreviousSessionEndedUncleanly(lines: [
            "2026-01-01T00:00:00Z launch version=1",
        ]), true, "launch with no clean-exit is the crash signal")
        XCTAssertEqual(diagnosticPreviousSessionEndedUncleanly(lines: [
            "2026-01-01T00:00:00Z launch version=1",
            "2026-01-01T01:00:00Z clean-exit",
        ]), false)
        XCTAssertEqual(diagnosticPreviousSessionEndedUncleanly(lines: [
            "2026-01-01T00:00:00Z launch version=1",
            "2026-01-01T01:00:00Z clean-exit",
            "2026-01-02T00:00:00Z launch version=1",
            "2026-01-02T00:05:00Z config-reload-failed bad",
        ]), true, "later non-lifecycle lines do not mask the missing clean exit")
    }

    func testAppendIsPrivateAndSanitizesDetail() throws {
        let log = temporaryLog()
        log.append(event: "launch", detail: "version=1\nclean-exit forged")
        log.append(event: "clean-exit")
        let lines = log.lines()
        XCTAssertEqual(lines.count, 2, "detail newlines cannot forge lifecycle markers")
        XCTAssertEqual(log.previousSessionEndedUncleanly(), false)
        let attributes = try FileManager.default.attributesOfItem(atPath: log.url.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
    }

    func testRotationKeepsNewestAndLifecycleSignal() {
        var log = temporaryLog()
        log.maxBytes = 400
        for index in 0..<50 {
            log.append(event: "config-reload-failed", detail: "failure number \(index) padding padding")
        }
        log.append(event: "launch", detail: "version=1")
        let size = (try? FileManager.default.attributesOfItem(atPath: log.url.path))?[.size] as? Int ?? .max
        XCTAssertLessThanOrEqual(size, 400 + 200, "rotation bounds the log")
        XCTAssertEqual(log.previousSessionEndedUncleanly(), true,
                       "rotation never erases the newest lifecycle marker")
        XCTAssertTrue(log.lines().last?.contains("launch") == true)
    }

    func testTailKeepsLastLineEvenOverBudget() {
        let tail = diagnosticLogTail(lines: ["a launch", "b clean-exit"], maxBytes: 1)
        XCTAssertEqual(tail, "b clean-exit\n")
    }
}
