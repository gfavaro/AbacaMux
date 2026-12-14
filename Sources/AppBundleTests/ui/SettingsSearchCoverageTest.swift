@testable import AppBundle
import Foundation
import XCTest

/// Every control a Settings page draws must be a search result, so a new control cannot ship
/// unfindable. Controls that are not single settings are listed in `notSearchable`.
final class SettingsSearchCoverageTest: XCTestCase {
    /// Draft keys that are views of other controls or derived values, not controls of their own.
    private let notSearchable: Set<String> = [
        "workspace-swipe.axis", // Combined with enabled in the Workspace gesture picker
        "persistent-workspaces", // Workspaces page editor
        "workspace-sidebar.solid-chrome-color", // color palette under Shared appearance
        "workspace-sidebar.solid-chrome-custom-color",
        "workspace-sidebar.frosted-tint",
        "borders.active-color", "borders.exclude-apps", "borders.width", // hidden until borders are on or shown in a collapsed group
        "enable-normalization-flatten-containers", "enable-normalization-opposite-orientation-for-nested-containers", // advanced group
        "after-startup-command", "exec-on-workspace-change", "on-display-changed", "on-focus-changed", // Automation page sections
        "on-focused-monitor-changed", "on-mode-changed",
        "modifiers.alt", "modifiers.cmd", "modifiers.ctrl", "modifiers.shift", // Shortcuts page
    ]

    func testCatalogCoversEveryControlExactlyOnce() {
        XCTAssertEqual(Set(SettingsControl.catalog.keys), Set(SettingsControl.allCases),
            "Every SettingsControl needs exactly one catalog row (title + page)")
        XCTAssertEqual(SettingsControl.catalog.count, SettingsControl.allCases.count)
    }

    func testEveryDraftSettingIsSearchable() throws {
        let settings = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AppBundle/ui/settings")
        let files = try FileManager.default.contentsOfDirectory(at: settings, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        let pattern = try NSRegularExpression(pattern: #"@SettingsDraft\("([a-z0-9.-]+)""#)
        var keys: Set<String> = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                keys.insert(String(text[Range(match.range(at: 1), in: text)!]))
            }
        }
        XCTAssertGreaterThan(keys.count, 40, "The scan found too few settings; the source path may have moved")
        let searchable = Set(SettingsControl.allCases.map(\.id))
        let missing = keys.subtracting(searchable).subtracting(notSearchable).sorted()
        XCTAssertEqual(missing, [], "Add these to SettingsControl so Settings search finds them")
    }
}

/// Sidebar reorganization: Mapa/Gestures/Labs promoted to their own
/// panes. Every moved control must stay findable by its old and new
/// terms, and land on its new pane. No TOML key or default changed.
@MainActor
final class SettingsReorganizationTest: XCTestCase {
    func testMovedControlsLandOnNewPanes() {
        XCTAssertEqual(SettingsControl.mapaGesture.page, .mapa)
        XCTAssertEqual(SettingsControl.mapaRenameShortcut.page, .mapa)
        XCTAssertEqual(SettingsControl.workspaceSwipes.page, .gestures)
        XCTAssertEqual(SettingsControl.workspaceSwipeSensitivity.page, .gestures)
        for control in [SettingsControl.labsScrollingMinimap, .labsSwipeScrub,
                        .labsCenterFloats, .labsDimInactiveDisplays,
                        .labsFocusFollowsMouse, .shakeToToggleTiling,
                        .scrollingColumnWidth, .scrollingEdgePreview,
                        .scrollingCenter, .scrollingMinimap] {
            XCTAssertEqual(control.page, .labs, "\(control.id) belongs in Labs")
        }
        // Unmoved controls keep their panes.
        XCTAssertEqual(SettingsControl.defaultLayout.page, .windows)
        XCTAssertEqual(SettingsControl.persistentWorkspaces.page, .workspaces)
        XCTAssertEqual(SettingsControl.startAtLogin.page, .general)
    }

    func testSearchFindsMovedSettingsByOldAndNewTerms() {
        func pages(_ query: String) -> [SettingsSidebarItem] {
            settingsPageSearchResults(query, pages: SettingsSidebarItem.allCases)
        }
        func controls(_ query: String) -> [SettingsControl] {
            settingsControlSearchResults(query)
        }
        XCTAssertTrue(controls("dim inactive").contains(.labsDimInactiveDisplays))
        XCTAssertTrue(controls("labs").contains(.labsFocusFollowsMouse))
        XCTAssertTrue(controls("shake").contains(.shakeToToggleTiling))
        XCTAssertTrue(controls("mapa gesture").contains(.mapaGesture))
        XCTAssertTrue(controls("workspace swipe").contains(.workspaceSwipes)
                      || controls("swipe sensitivity").contains(.workspaceSwipeSensitivity))
        XCTAssertTrue(pages("labs").contains(.labs))
        XCTAssertTrue(pages("mapa").contains(.mapa))
        XCTAssertTrue(pages("gestures").contains(.gestures))
        XCTAssertTrue(pages("changed from defaults").contains(.configuration),
                      "Changed-from-defaults stays findable in Config & Reference")
        // Persisted selection from before the reorganization restores.
        XCTAssertEqual(SettingsSidebarItem.restored("windows"), .windows)
        XCTAssertEqual(SettingsSidebarItem.restored("workspaces"), .workspaces)
        XCTAssertEqual(SettingsSidebarItem.restored("mapa"), .mapa)
        XCTAssertFalse(SettingsSidebarItem.labs.isAdvanced)
        XCTAssertTrue(SettingsSidebarItem.configuration.isAdvanced)
    }
}
