@testable import AppBundle
import XCTest

final class WindowControlPermissionTest: XCTestCase {
    private let mail = PermissionApp(name: "Mail", bundleId: "com.apple.mail")
    private let bank = PermissionApp(name: "Bank", bundleId: "com.example.bank")

    func testPre273IsBinaryAccessibility() {
        XCTAssertEqual(
            classifyWindowControlPermission(supportsScopedGrant: false, trusted: true, allApps: nil, perApp: []),
            .legacyGranted,
        )
        XCTAssertEqual(
            classifyWindowControlPermission(supportsScopedGrant: false, trusted: false, allApps: nil, perApp: []),
            .legacyMissing,
        )
        // Symbols missing on a scoped-capable OS still falls back safely.
        XCTAssertEqual(
            classifyWindowControlPermission(supportsScopedGrant: true, trusted: true, allApps: nil, perApp: []),
            .legacyGranted,
        )
    }

    func testBypassIsAllApps() {
        let permission = classifyWindowControlPermission(
            supportsScopedGrant: true, trusted: true, allApps: true,
            perApp: [(bank, false)],
        )
        XCTAssertEqual(permission, .allApps)
        XCTAssertTrue(permission.isFullyGranted)
        XCTAssertFalse(permission.shouldPrompt)
    }

    func testPlainTrustAloneNeverProvesFullAccess() {
        // On 27.3 AXIsProcessTrusted is true when any app is allowed.
        let permission = classifyWindowControlPermission(
            supportsScopedGrant: true, trusted: true, allApps: false,
            perApp: [(mail, true), (bank, false)],
        )
        XCTAssertEqual(permission, .scoped(allowed: [mail], denied: [bank]))
        XCTAssertTrue(permission.isUsable)
        XCTAssertFalse(permission.isFullyGranted)
        XCTAssertFalse(permission.shouldPrompt, "a scoped choice is not re-asked every launch")
    }

    func testScopedWithNoRunningAppsIsStillScoped() {
        // The grant may cover apps that are not running right now.
        XCTAssertEqual(
            classifyWindowControlPermission(supportsScopedGrant: true, trusted: true, allApps: false, perApp: []),
            .scoped(allowed: [], denied: []),
        )
    }

    func testNonePrompts() {
        let permission = classifyWindowControlPermission(
            supportsScopedGrant: true, trusted: false, allApps: false,
            perApp: [(mail, false)],
        )
        XCTAssertEqual(permission, .none)
        XCTAssertFalse(permission.isUsable)
        XCTAssertTrue(permission.shouldPrompt)
        XCTAssertTrue(WindowControlPermission.legacyMissing.shouldPrompt)
    }

    func testWordingUsesEachMacOSNames() {
        XCTAssertEqual(WindowControlPermission.legacyMissing.settingsPath, "Privacy & Security › Accessibility")
        XCTAssertTrue(WindowControlPermission.legacyMissing.settingsURL.hasSuffix("Privacy_Accessibility"))
        XCTAssertEqual(WindowControlPermission.none.settingsPath, "Privacy & Security › System & App Protection Override")
        XCTAssertTrue(WindowControlPermission.none.settingsURL.hasSuffix("Privacy_AccessibilityApps"))
        XCTAssertTrue(WindowControlPermission.none.detail.contains("Bypass System Protections"))
        XCTAssertTrue(WindowControlPermission.none.detail.contains("Choose Apps"))
        XCTAssertTrue(WindowControlPermission.allApps.detail.contains("including ones you install later"))
    }

    func testScopedDetailNamesDeniedAppsAndDegradation() {
        let detail = WindowControlPermission.scoped(allowed: [mail], denied: [bank]).detail
        XCTAssertTrue(detail.contains("Bank"))
        XCTAssertTrue(detail.contains("leaves the rest alone"))
        XCTAssertTrue(detail.contains("will not keep asking"))
        let allRunningAllowed = WindowControlPermission.scoped(allowed: [mail], denied: []).detail
        XCTAssertTrue(allRunningAllowed.contains("Ask First"))
    }

    func testOnboardingCopyCoversWhyAndWhatNever() {
        XCTAssertTrue(WindowControlPermissionCopy.whyBypass.contains("Bypass System Protections"))
        XCTAssertTrue(WindowControlPermissionCopy.whyBypass.contains("Choose Apps"))
        XCTAssertTrue(WindowControlPermissionCopy.whyBypass.contains("Ask First"))
        XCTAssertTrue(WindowControlPermissionCopy.whyBypass.contains("At Any Time"))
        XCTAssertTrue(WindowControlPermissionCopy.whatItNeverDoes.contains("does not capture your screen"))
        XCTAssertTrue(WindowControlPermissionCopy.whatItNeverDoes.contains("no Screen Recording"))
        XCTAssertTrue(WindowControlPermissionCopy.whatItNeverDoes.contains("does not type or click"))
        XCTAssertTrue(WindowControlPermissionCopy.whatItNeverDoes.contains("no network requests"))
        XCTAssertTrue(WindowControlPermissionCopy.whatItNeverDoes.contains("diagnostics on this Mac"))
    }

    func testMenuWarningOnlyWhenSomethingVisibleIsNotTiled() {
        XCTAssertNil(WindowControlPermission.allApps.menuWarning)
        XCTAssertNil(WindowControlPermission.legacyGranted.menuWarning)
        XCTAssertNil(WindowControlPermission.scoped(allowed: [mail], denied: []).menuWarning)
        XCTAssertEqual(WindowControlPermission.none.menuWarning, "⚠ Window control permission needed")
        XCTAssertEqual(WindowControlPermission.legacyMissing.menuWarning, "⚠ Accessibility permission needed")
        XCTAssertEqual(
            WindowControlPermission.scoped(allowed: [mail], denied: [bank]).menuWarning,
            "⚠ Scoped permission: 1 running app not tiled",
        )
    }

    func testDoctorPermissionLines() {
        XCTAssertEqual(diagnosticsPermissionLines(permission: .legacyGranted)[1], "  accessibility: granted")
        XCTAssertEqual(diagnosticsPermissionLines(permission: .legacyMissing)[1], "  accessibility: MISSING (required)")
        let bypass = diagnosticsPermissionLines(permission: .allApps)
        XCTAssertTrue(bypass.contains("  window control: Bypass System Protections (all apps)"))
        XCTAssertTrue(bypass.contains("  accessibility: granted"), "fork installer check stays valid")
        let scoped = diagnosticsPermissionLines(permission: .scoped(allowed: [mail], denied: [bank]))
        XCTAssertTrue(scoped.contains("  not authorized running apps: Bank (com.example.bank)"))
        XCTAssertTrue(scoped.allSatisfy { !$0.contains("title") })
        let none = diagnosticsPermissionLines(permission: .none)
        XCTAssertTrue(none.contains("  accessibility: MISSING (required)"))
    }
}
