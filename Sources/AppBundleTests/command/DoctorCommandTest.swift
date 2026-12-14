@testable import AppBundle
import Common
import XCTest

@MainActor
final class DoctorCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    /// Runs doctor against a controlled config file / reload-error state
    /// with Accessibility granted, restoring the globals afterwards.
    private func runDoctor(
        configUrl url: URL,
        reloadError: String? = nil,
        accessibilityTrusted: Bool = true,
    ) async throws -> (success: Bool, stdout: String) {
        let originalUrl = configUrl
        let originalError = lastConfigReloadError
        defer {
            configUrl = originalUrl
            lastConfigReloadError = originalError
        }
        configUrl = url
        lastConfigReloadError = reloadError
        let io = CmdIo(stdin: .emptyStdin)
        let command = DoctorCommand(args: DoctorCmdArgs(rawArgs: []), accessibilityTrusted: accessibilityTrusted)
        let success = try await command.run(.defaultEnv, io)
        return (success, io.stdout.joined(separator: "\n"))
    }

    private func temporaryConfig(_ text: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("winmuxx-doctor-test-\(UUID().uuidString).toml")
        try text.write(to: url, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testValidConfigExitsZero() async throws {
        let url = try temporaryConfig("config-version = 2\npersistent-workspaces = []\n")
        let result = try await runDoctor(configUrl: url)
        XCTAssertTrue(result.success)
        XCTAssertTrue(result.stdout.contains("file validation: valid"))
        XCTAssertTrue(result.stdout.contains("accessibility: granted"))
    }

    func testInvalidConfigExitsNonZeroButStillPrintsReport() async throws {
        let url = try temporaryConfig("config-version = 2\nthis is not toml =\n")
        let result = try await runDoctor(configUrl: url)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.stdout.contains("file validation: ERROR (running config retained)"))
        XCTAssertTrue(result.stdout.contains("AbacaMux doctor"))
    }

    func testUnreadableConfigExitsNonZero() async throws {
        // A directory exists but cannot be read as a config file.
        let result = try await runDoctor(configUrl: FileManager.default.temporaryDirectory)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.stdout.contains("file validation: ERROR — unable to read file"))
    }

    func testMissingConfigFileIsWarningAndExitsZero() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("winmuxx-doctor-missing-\(UUID().uuidString).toml")
        let result = try await runDoctor(configUrl: url)
        XCTAssertTrue(result.success)
        XCTAssertTrue(result.stdout.contains("file validation: WARNING — file is missing"))
    }

    func testMissingAccessibilityExitsNonZero() async throws {
        let url = try temporaryConfig("config-version = 2\npersistent-workspaces = []\n")
        let result = try await runDoctor(configUrl: url, accessibilityTrusted: false)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.stdout.contains("accessibility: MISSING (required)"))
    }

    func testLastReloadErrorExitsNonZero() async throws {
        let url = try temporaryConfig("config-version = 2\npersistent-workspaces = []\n")
        let result = try await runDoctor(configUrl: url, reloadError: "Invalid layout at config line 15")
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.stdout.contains("last reload error: Invalid layout at config line 15"))
    }

    func testWarningsDoNotFailDoctor() async throws {
        let originalHealth = TrayMenuModel.shared.shortcutHealth
        TrayMenuModel.shared.shortcutHealth = .unavailable
        defer { TrayMenuModel.shared.shortcutHealth = originalHealth }
        let url = try temporaryConfig("config-version = 2\npersistent-workspaces = []\n")
        let result = try await runDoctor(configUrl: url)
        XCTAssertTrue(result.stdout.contains("keyboard shortcuts: WARNING"))
        XCTAssertTrue(result.success)
    }
}

@MainActor
final class DoctorCauseHintsTest: XCTestCase {
    func testHealthyFindingsProduceNoHints() {
        XCTAssertEqual(doctorCauseHints(DoctorFindings()), [])
    }

    func testEachFailureClassGetsAnActionableHint() {
        var findings = DoctorFindings()
        findings.accessibilityTrusted = false
        findings.configFileInvalid = true
        findings.lastReloadFailed = true
        findings.shortcutsUnavailable = true
        findings.otherWindowManagers = ["AeroSpace"]
        findings.previousSessionEndedUncleanly = true
        let hints = doctorCauseHints(findings)
        XCTAssertEqual(hints.count, 6)
        XCTAssertTrue(hints[0].contains("Screen Recording is never required"))
        XCTAssertTrue(hints[0].contains("stale"))
        XCTAssertTrue(hints[1].contains("running config was retained"))
        XCTAssertTrue(hints[2].contains("next successful reload clears"))
        XCTAssertTrue(hints[3].contains("Secure Input"))
        XCTAssertTrue(hints[4].contains("AeroSpace"))
        XCTAssertTrue(hints[5].contains("diagnostic log"))
    }

    func testMissingConfigHint() {
        var findings = DoctorFindings()
        findings.configFileMissing = true
        let hints = doctorCauseHints(findings)
        XCTAssertEqual(hints.count, 1)
        XCTAssertTrue(hints[0].contains("starter config"))
    }
}
