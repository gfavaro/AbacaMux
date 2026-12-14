@testable import AppBundle
import XCTest

@MainActor
final class SettingsDefaultDiffTest: XCTestCase {
    func testEmptyConfigHasNoDifferencesFromDefaults() {
        let parsed = parseConfig("")
        XCTAssertTrue(parsed.errors.isEmpty)
        XCTAssertEqual(settingsDifferencesFromDefaults(current: parsed.config).map(\.id), [])
    }

    func testCatalogIdsAreUniqueAndCoverTheScalarSettings() {
        let catalog = settingsDefaultCatalog(current: Config())
        XCTAssertEqual(Set(catalog.map(\.id)).count, catalog.count)
        XCTAssertGreaterThan(catalog.count, 50)
        XCTAssertTrue(catalog.allSatisfy(\.isDefault))
    }

    func testChangedSettingsAreListedWithCurrentAndDefaultValues() {
        let parsed = parseConfig("""
        start-at-login = true
        switch-pill = 'off'
        [master]
        size = 0.5
        """)
        XCTAssertTrue(parsed.errors.isEmpty)
        let differences = settingsDifferencesFromDefaults(current: parsed.config)
        XCTAssertEqual(differences.map(\.id), ["start-at-login", "switch-pill", "master.size"])
        XCTAssertEqual(differences.first?.currentLabel, "true")
        XCTAssertEqual(differences.first?.defaultLabel, "false")
        XCTAssertEqual(differences.last?.currentLabel, "0.5")
        XCTAssertEqual(differences.last?.defaultLabel, "0.6")
    }

    func testResetRemovesTheKeyAndPreservesComments() {
        let text = """
        # keep this comment
        start-at-login = true # and this one
        noop-beep = true
        """
        let parsed = parseConfig(text)
        let entry = settingsDifferencesFromDefaults(current: parsed.config)
            .first { $0.id == "start-at-login" }
        let reset = applyingSettingsConfigEdits(entry?.resetEdits ?? [], to: text)
        XCTAssertFalse(reset.contains("start-at-login"))
        XCTAssertTrue(reset.contains("# keep this comment"))
        XCTAssertTrue(reset.contains("# and this one"))
        XCTAssertTrue(reset.contains("noop-beep = true"))
        XCTAssertFalse(parseConfig(reset).config.startAtLogin)
    }

    func testLegacyShakeOptInIsADifferenceAndResetRemovesBothKeys() {
        let text = "enable-shake-to-toggle-tiling = true\n"
        let parsed = parseConfig(text)
        XCTAssertTrue(parsed.config.labsShakeToToggleTilingEnabled)
        let entry = settingsDifferencesFromDefaults(current: parsed.config)
            .first { $0.id == "labs.shake-to-toggle-tiling" }
        XCTAssertNotNil(entry)
        let reset = applyingSettingsConfigEdits(entry?.resetEdits ?? [], to: text)
        XCTAssertFalse(reset.contains("shake-to-toggle-tiling"))
        XCTAssertFalse(parseConfig(reset).config.labsShakeToToggleTilingEnabled)
    }

    func testInferredLabsScrollingResetWritesExplicitFalse() {
        // A [scrolling] table alone infers Labs on; removing the Labs key
        // would not turn it off, so reset writes the explicit default.
        let text = "[scrolling]\ncolumn-width = 0.5\n"
        let parsed = parseConfig(text)
        XCTAssertTrue(parsed.config.labsScrollingMinimapEnabled)
        let differences = settingsDifferencesFromDefaults(current: parsed.config)
        XCTAssertEqual(differences.map(\.id), ["labs.scrolling-minimap"])
        let reset = applyingSettingsConfigEdits(differences[0].resetEdits, to: text)
        XCTAssertTrue(reset.contains("scrolling-minimap = false"))
        XCTAssertFalse(parseConfig(reset).config.labsScrollingMinimapEnabled)
    }

    func testPerDisplayGapIsADifferenceAndResetRemovesIt() {
        let text = "[gaps]\ninner.horizontal = [{ monitor.main = 4 }, 8]\n"
        let parsed = parseConfig(text)
        XCTAssertTrue(parsed.errors.isEmpty)
        let entry = settingsDifferencesFromDefaults(current: parsed.config)
            .first { $0.id == "gaps.inner.horizontal" }
        XCTAssertEqual(entry?.currentLabel, "per-display (default 8)")
        let reset = applyingSettingsConfigEdits(entry?.resetEdits ?? [], to: text)
        XCTAssertFalse(reset.contains("inner.horizontal"))
        XCTAssertEqual(parseConfig(reset).config.gaps.inner.horizontal, .constant(8))
    }

    func testReturningToDefaultRemovesTheKeyInsteadOfWritingIt() {
        func transformed(_ section: String?, _ key: String, _ value: String) -> [SettingsConfigEdit] {
            settingsEditsReturningToDefault([SettingsConfigEdit(section: section, key: key, renderedValue: value)])
        }
        XCTAssertEqual(transformed(nil, "start-at-login", "false"),
                       [SettingsConfigEdit(section: nil, key: "start-at-login", renderedValue: nil)])
        XCTAssertEqual(transformed(nil, "start-at-login", "true"),
                       [SettingsConfigEdit(section: nil, key: "start-at-login", renderedValue: "true")])
        XCTAssertEqual(transformed(nil, "switch-pill", "'icons'"),
                       [SettingsConfigEdit(section: nil, key: "switch-pill", renderedValue: nil)])
        XCTAssertEqual(transformed("master", "size", "0.60"),
                       [SettingsConfigEdit(section: "master", key: "size", renderedValue: nil)])
        XCTAssertEqual(transformed("gaps", "inner.horizontal", "8"),
                       [SettingsConfigEdit(section: "gaps", key: "inner.horizontal", renderedValue: nil)])
        // Per-display overrides are not the default: returning the fallback
        // to 8 must not delete them.
        let withOverrides = "[{ monitor.\"main\" = 4 }, 8]"
        XCTAssertEqual(transformed("gaps", "inner.horizontal", withOverrides),
                       [SettingsConfigEdit(section: "gaps", key: "inner.horizontal", renderedValue: withOverrides)])
        XCTAssertEqual(transformed(nil, "on-focus-changed", "[]"),
                       [SettingsConfigEdit(section: nil, key: "on-focus-changed", renderedValue: nil)])
        XCTAssertEqual(transformed(nil, "fullscreen-height", "1.00"),
                       [SettingsConfigEdit(section: nil, key: "fullscreen-height", renderedValue: nil)])
        // Unknown keys pass through untouched.
        XCTAssertEqual(transformed(nil, "some-future-key", "false"),
                       [SettingsConfigEdit(section: nil, key: "some-future-key", renderedValue: "false")])
    }

    func testReturningLabsKeysToDefaultHandlesInferenceAndLegacy() {
        func transformed(_ section: String?, _ key: String, _ value: String) -> [SettingsConfigEdit] {
            settingsEditsReturningToDefault([SettingsConfigEdit(section: section, key: key, renderedValue: value)])
        }
        // Shake/focus off removes the Labs key and the legacy root key, so
        // the legacy opt-in cannot resurrect the feature.
        XCTAssertEqual(transformed("labs", "shake-to-toggle-tiling", "false"), [
            SettingsConfigEdit(section: "labs", key: "shake-to-toggle-tiling", renderedValue: nil),
            SettingsConfigEdit(section: nil, key: "enable-shake-to-toggle-tiling", renderedValue: nil),
        ])
        XCTAssertEqual(transformed("labs", "focus-follows-mouse", "false"), [
            SettingsConfigEdit(section: "labs", key: "focus-follows-mouse", renderedValue: nil),
            SettingsConfigEdit(section: nil, key: "focus-follows-mouse", renderedValue: nil),
        ])
        // Scrolling off stays explicit: absent would infer from Scrolling use.
        XCTAssertEqual(transformed("labs", "scrolling-minimap", "false"),
                       [SettingsConfigEdit(section: "labs", key: "scrolling-minimap", renderedValue: "false")])
        // Fullscreen width at the default stays explicit: absent could
        // resurrect the legacy aspect ratio.
        XCTAssertEqual(transformed(nil, "fullscreen-width", "1.00"),
                       [SettingsConfigEdit(section: nil, key: "fullscreen-width", renderedValue: "1.0")])
    }
}
