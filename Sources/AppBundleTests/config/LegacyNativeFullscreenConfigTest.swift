@testable import AppBundle
import XCTest

@MainActor
final class LegacyNativeFullscreenConfigTest: XCTestCase {
    func testRemovedLabsKeysParseAndWarn() {
        XCTAssertNil(parseConfig("").config.labs.legacyDisableNativeFullscreen)
        XCTAssertFalse(configWarnings(parseConfig("").config).contains { $0.contains("disable-native-fullscreen") })
        let (parsed, errors) = parseConfig("""
            [labs]
            disable-native-fullscreen = true
            native-fullscreen-allow-apps = ['Windows App']
            """)
        XCTAssertTrue(errors.isEmpty, "\(errors)")
        XCTAssertEqual(parsed.labs.legacyDisableNativeFullscreen, true)
        XCTAssertTrue(configWarnings(parsed).contains { $0.contains("were removed and are ignored") })
    }
}
