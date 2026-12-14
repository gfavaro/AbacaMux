@testable import AppBundle
import Common
import XCTest

/// Every key the Settings window writes must land as TOML the parser reads back.
@MainActor
final class SettingsNewKeysTest: XCTestCase {
    private func write(_ text: String, _ edits: [(String?, String, String)]) -> Config {
        let result = applyingSettingsConfigEdits(edits.map { SettingsConfigEdit(section: $0.0, key: $0.1, renderedValue: $0.2) }, to: text)
        let parsed = parseConfig(result)
        XCTAssertEqual(parsed.errors.descriptions, [], result)
        return parsed.config
    }

    func testSettingsWritesForEveryNewKeyParseBack() {
        let config = write("", [
            (nil, "noop-beep", "true"),
            ("master", "size", "0.7"), ("master", "side", "'right'"),
            ("follow-app-activation", "enabled", "false"),
            ("follow-app-activation", "exclude-apps", tomlCommaSeparatedStringArray("com.apple.finder")),
        ])
        XCTAssertTrue(config.noopBeep)
        XCTAssertEqual(config.master.size, 0.7)
        XCTAssertEqual(config.master.side, .right)
        XCTAssertFalse(config.followAppActivation.enabled)
        XCTAssertEqual(config.followAppActivation.excludeApps, ["com.apple.finder"])
    }

    func testLabsShakeSettingsWriteParsesBack() {
        let config = write("", [("labs", "shake-to-toggle-tiling", "true")])
        XCTAssertTrue(config.labsShakeToToggleTilingEnabled)
    }

    func testMapaSettingsWritesParseBack() {
        let config = write("", [
            ("mapa", "rename-shortcut", "'cmd-shift-r'"),
            ("mapa", "gesture", "'vertical'"),
        ])
        XCTAssertEqual(config.mapa.renameShortcut, "cmd-shift-r")
        XCTAssertEqual(config.mapa.gesture, .vertical)
    }

    func testFollowAppActivationWrittenAsABooleanBecomesATable() {
        let config = write("follow-app-activation = false\n", [("follow-app-activation", "exclude-apps", "['com.apple.finder']")])
        XCTAssertEqual(config.followAppActivation.excludeApps, ["com.apple.finder"])
        XCTAssertFalse(config.followAppActivation.enabled, "The shorthand's value is kept as enabled")
    }

}
