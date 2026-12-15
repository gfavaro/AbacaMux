@testable import AppBundle
import Common
import XCTest

@MainActor
final class DoctorCommandTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }

    /// Runs doctor against a controlled config file / reload-error state
    /// with window control granted, restoring the globals afterwards.
    private func runDoctor(
        configUrl url: URL,
        reloadError: String? = nil,
        permission: WindowControlPermission = .allApps,
        json: Bool = false,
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
        var args = DoctorCmdArgs(rawArgs: [])
        args.json = json
        let command = DoctorCommand(args: args, permission: permission)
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
        XCTAssertTrue(result.stdout.contains("window control: Bypass System Protections (all apps)"))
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
        let result = try await runDoctor(configUrl: url, permission: .none)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.stdout.contains("accessibility: MISSING (required)"))
    }

    func testLastReloadErrorExitsNonZero() async throws {
        let url = try temporaryConfig("config-version = 2\npersistent-workspaces = []\n")
        let result = try await runDoctor(configUrl: url, reloadError: "Invalid layout at config line 15")
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.stdout.contains("last reload error: Invalid layout at config line 15"))
    }

    func testJsonSummaryIsStructuredAndTitleFree() async throws {
        let url = try temporaryConfig("config-version = 2\npersistent-workspaces = []\n")
        let result = try await runDoctor(configUrl: url, json: true)
        XCTAssertTrue(result.success)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, 1)
        XCTAssertEqual(object["ok"] as? Bool, true)
        XCTAssertEqual(object["accessibilityTrusted"] as? Bool, true)
        XCTAssertEqual(object["permission"] as? String, "allApps")
        XCTAssertEqual(object["scopedDeniedAppBundleIds"] as? [String], [])
        XCTAssertNotNil(object["configWarnings"])
        XCTAssertNotNil(object["hints"])
        XCTAssertFalse(result.stdout.contains("window-title"))
        XCTAssertFalse(result.stdout.contains("\"title\""))
    }

    func testJsonSummaryMirrorsErrorExitCode() async throws {
        let url = try temporaryConfig("config-version = 2\npersistent-workspaces = []\n")
        let result = try await runDoctor(configUrl: url, permission: .none, json: true)
        XCTAssertFalse(result.success)
        XCTAssertTrue(result.stdout.contains("\"ok\" : false"))
    }

    func testScopedGrantIsWarningAndNamesDeniedAppsWithoutTitles() async throws {
        let url = try temporaryConfig("config-version = 2\npersistent-workspaces = []\n")
        let scoped = WindowControlPermission.scoped(
            allowed: [PermissionApp(name: "Mail", bundleId: "com.apple.mail")],
            denied: [PermissionApp(name: "Bank", bundleId: "com.example.bank")],
        )
        let result = try await runDoctor(configUrl: url, permission: scoped)
        XCTAssertTrue(result.success, "scoped is the user's choice: warning, exit zero")
        XCTAssertTrue(result.stdout.contains("window control: scoped (Choose Apps)"))
        XCTAssertTrue(result.stdout.contains("not authorized running apps: Bank (com.example.bank)"))
        XCTAssertTrue(result.stdout.contains("authorized running apps: Mail (com.apple.mail)"))
        let jsonResult = try await runDoctor(configUrl: url, permission: scoped, json: true)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(jsonResult.stdout.utf8)) as? [String: Any])
        XCTAssertEqual(object["permission"] as? String, "scoped")
        XCTAssertEqual(object["scopedDeniedAppBundleIds"] as? [String], ["com.example.bank"])
        XCTAssertEqual(object["ok"] as? Bool, true)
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
        findings.permission = .none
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

    func testScopedGrantHintExplainsDegradation() {
        var findings = DoctorFindings()
        findings.permission = .scoped(allowed: [], denied: [PermissionApp(name: "Bank", bundleId: "com.example.bank")])
        let hints = doctorCauseHints(findings)
        XCTAssertEqual(hints.count, 1)
        XCTAssertTrue(hints[0].contains("Bank"))
        XCTAssertTrue(hints[0].contains("warning, not an error"))
        XCTAssertTrue(hints[0].contains("Bypass System Protections"))
    }

    func testMissingConfigHint() {
        var findings = DoctorFindings()
        findings.configFileMissing = true
        let hints = doctorCauseHints(findings)
        XCTAssertEqual(hints.count, 1)
        XCTAssertTrue(hints[0].contains("starter config"))
    }
}
