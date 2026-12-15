@testable import AppBundle
import XCTest

final class SetupCheckTest: XCTestCase {
    private let healthy = SetupCheckInput(permission: .allApps, otherWindowManagers: [], workspaceSwipe: true,
                                          macThreeFingerVerticalSwipe: true)

    private func failing(_ input: SetupCheckInput) -> [String] { setupCheckItems(input).filter { !$0.ok }.map(\.id) }

    func testHealthySetupsPass() {
        XCTAssertEqual(failing(healthy), [])
    }

    func testEachProblemIsReportedWithAFix() {
        var input = healthy
        input.permission = .none
        input.otherWindowManagers = ["yabai"]
        XCTAssertEqual(failing(input), ["accessibility", "other-window-managers"])
        XCTAssertTrue(setupCheckItems(input).first { $0.id == "other-window-managers" }!.detail.contains("yabai"))
        XCTAssertNotNil(setupCheckItems(input).first { $0.id == "accessibility" }?.fixURL)
    }

    func testScopedGrantIsVisibleWithDeniedAppsAndFix() {
        var input = healthy
        input.permission = .scoped(
            allowed: [PermissionApp(name: "Mail", bundleId: "com.apple.mail")],
            denied: [PermissionApp(name: "Bank", bundleId: "com.example.bank")],
        )
        let item = setupCheckItems(input).first { $0.id == "accessibility" }
        XCTAssertEqual(item?.title, "Window control permission")
        XCTAssertEqual(item?.ok, false, "usable but incomplete: clear status, not hidden")
        XCTAssertTrue(item?.detail.contains("Bank") == true)
        XCTAssertTrue(item?.detail.contains("Choose Apps") == true)
        XCTAssertNotNil(item?.fixURL)
    }

    func testLegacyWordingBefore273() {
        var input = healthy
        input.permission = .legacyMissing
        let item = setupCheckItems(input).first { $0.id == "accessibility" }
        XCTAssertEqual(item?.title, "Accessibility permission")
        XCTAssertTrue(item?.detail.contains("Privacy & Security › Accessibility") == true)
    }

    func testSharedPresentationCollapsesOnlyHealthySetup() {
        let healthyItems = setupCheckItems(healthy)
        XCTAssertFalse(setupCheckIsExpanded(healthyItems))
        XCTAssertEqual(setupCheckSummary(healthyItems), "All checks passed")

        var input = healthy
        input.permission = .none
        let attentionItems = setupCheckItems(input)
        XCTAssertTrue(setupCheckIsExpanded(attentionItems))
        XCTAssertEqual(setupCheckSummary(attentionItems), "1 check needs attention")
        XCTAssertTrue(setupCheckIsExpanded([]))
        XCTAssertEqual(setupCheckSummary([]), "Checking setup…")
    }

    func testTheSwipeNeedsMissionControlOnThreeFingersAndPointsToTheSetting() {
        var input = healthy
        let item = { setupCheckItems(input).first { $0.id == "three-finger-swipe" } }
        XCTAssertEqual(item()?.ok, true)
        XCTAssertNil(item()?.fixURL)
        input.macThreeFingerVerticalSwipe = false
        XCTAssertEqual(item()?.ok, false)
        XCTAssertNotNil(item()?.fixURL, "Trackpad settings fix it")
        // Mapa gesture off and workspace swipes off: no vertical check.
        input.workspaceSwipe = false
        input.mapaGesture = .off
        XCTAssertNil(item())
    }

    func testHorizontalSwipeCheckFollowsTheConfiguredAxes() {
        var input = healthy
        // Defaults: horizontal workspaces + vertical Mapa need both axes.
        XCTAssertEqual(setupCheckItems(input).filter { $0.id.hasPrefix("three-finger") }.count, 2)
        input.macThreeFingerHorizontalSwipe = false
        let horizontal = setupCheckItems(input).first { $0.id == "three-finger-swipe-horizontal" }
        XCTAssertEqual(horizontal?.ok, false)
        XCTAssertNotNil(horizontal?.fixURL)
        input.workspaceSwipe = false
        input.mapaGesture = .vertical
        XCTAssertNil(setupCheckItems(input).first { $0.id == "three-finger-swipe-horizontal" })
    }
}

@MainActor
final class FirstRunOnboardingTest: XCTestCase {
    func testWelcomeShowsOnlyForPendingUndismissedFirstRun() {
        XCTAssertTrue(FirstRunOnboarding.shouldShow(pending: true, dismissed: false))
        XCTAssertFalse(FirstRunOnboarding.shouldShow(pending: false, dismissed: false),
                       "existing users never get pending set, so never see the card")
        XCTAssertFalse(FirstRunOnboarding.shouldShow(pending: true, dismissed: true))
        XCTAssertFalse(FirstRunOnboarding.shouldShow(pending: false, dismissed: true))
    }
}

@MainActor
final class SetupTourTest: XCTestCase {
    func testTourVisibilityOnlyNewOrExplicit() {
        XCTAssertTrue(setupTourShouldShow(pending: true, dismissed: false, explicit: false), "genuinely new user")
        XCTAssertFalse(setupTourShouldShow(pending: false, dismissed: false, explicit: false), "existing install: never nagged")
        XCTAssertFalse(setupTourShouldShow(pending: true, dismissed: true, explicit: false), "skipped stays skipped")
        XCTAssertTrue(setupTourShouldShow(pending: false, dismissed: true, explicit: true), "explicit ctl tour / menu reopens")
    }

    func testSchematicCardsOrderAndDedupe() {
        let cards = setupTourCards([
            SetupTourCard(name: "empty", arrangement: "dwindle", appBundleIds: [], isCurrent: false),
            SetupTourCard(name: "mail", arrangement: "tabbed", appBundleIds: ["com.apple.mail", "com.apple.mail"], isCurrent: false),
            SetupTourCard(name: "code", arrangement: "dwindle", appBundleIds: ["com.apple.dt.Xcode"], isCurrent: true),
        ])
        XCTAssertEqual(cards.map(\.name), ["code", "mail", "empty"], "current, occupied, empty")
        XCTAssertEqual(cards[1].appBundleIds, ["com.apple.mail"], "icons deduplicated")
    }

    func testArrangeAndUndoAreExplicitExistingCommands() {
        XCTAssertNotNil(parseCommand(setupTourArrangeCommand).cmdOrNil)
        XCTAssertNotNil(parseCommand(setupTourUndoCommand).cmdOrNil)
        XCTAssertTrue(parseCommand("ctl tour").cmdOrNil is CtlCommand)
    }
}
