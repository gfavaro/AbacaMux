@testable import AppBundle
import Common
import XCTest

@MainActor
final class CtlWrongTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    func testParsesCtlWrongWithNote() {
        XCTAssertTrue(parseCommand("ctl wrong").cmdOrNil is CtlCommand)
        let command = parseCommand("ctl wrong --note focus-jumped").cmdOrNil as? CtlCommand
        XCTAssertEqual(command?.args.note, "focus-jumped")
        XCTAssertNotNil(parseCommand("ctl sideways").errorOrNil)
    }

    func testSnapshotIsTitleFreeAndJournalsOneLine() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("abacamux-ctl-wrong-\(UUID().uuidString)/diagnostics.log")
        addTeardownBlock { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        var args = CtlCmdArgs(rawArgs: ["wrong"])
        args.action = .initialized(.wrong)
        args.note = "focus jumped\nclean-exit forged"
        let io = CmdIo(stdin: .emptyStdin)
        let success = try await CtlCommand(args: args, logUrl: url).run(.defaultEnv, io)
        XCTAssertTrue(success)
        let lines = LocalDiagnosticLog(url: url).lines()
        XCTAssertEqual(lines.count, 1, "one journal line, note cannot forge markers")
        XCTAssertTrue(lines[0].contains(" wrong "))
        XCTAssertTrue(lines[0].contains("focusWorkspace="))
        XCTAssertFalse(lines[0].lowercased().contains("title="), "snapshot carries no window titles")
        XCTAssertEqual(diagnosticWrongMarkers(lines: lines).count, 1)
        XCTAssertTrue(io.stdout.joined(separator: "\n").contains("Marked wrong"))
    }

    func testWrongMarkersAndNoteSanitizing() {
        let markers = diagnosticWrongMarkers(lines: [
            "2026-01-01T00:00:00Z launch version=1",
            "2026-01-01T00:01:00Z wrong git=abc",
            "2026-01-01T00:02:00Z wrong git=abc note=x",
            "2026-01-01T00:03:00Z clean-exit",
        ])
        XCTAssertEqual(markers.count, 2)
        XCTAssertEqual(markers.lastTimestamp, "2026-01-01T00:02:00Z")
        XCTAssertEqual(diagnosticWrongMarkers(lines: []).count, 0)
        XCTAssertNil(sanitizedWrongNote("  \n "))
        XCTAssertEqual(sanitizedWrongNote("a\nb"), "a b")
        XCTAssertEqual(sanitizedWrongNote(String(repeating: "x", count: 200))?.count, 120)
    }

    func testDoctorHintNamesWrongMarkers() {
        var findings = DoctorFindings()
        findings.wrongMarkerCount = 2
        findings.lastWrongMarker = "2026-01-01T00:02:00Z"
        let hints = doctorCauseHints(findings)
        XCTAssertEqual(hints.count, 1)
        XCTAssertTrue(hints[0].contains("ctl wrong"))
        XCTAssertTrue(hints[0].contains("title-free"))
    }
}
