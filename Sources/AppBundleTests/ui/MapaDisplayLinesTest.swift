@testable import AppBundle
import AppKit
import Common
import XCTest

/// External displays share the Mapa's first line, the main display
/// sits below: grouping is presentation only, slot numbers stay
/// global, and each display header stays with its own cards.
@MainActor
final class MapaDisplayLinesTest: XCTestCase {
    private let builtIn = MapaMonitorInfo(
        key: "0,0", name: "Built-in Retina Display",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982), isMain: true)
    private let samsung = MapaMonitorInfo(
        key: "0,-1440", name: "S34CG50",
        frame: CGRect(x: 0, y: -1440, width: 3440, height: 1440), isMain: false)
    private let iPad = MapaMonitorInfo(
        key: "3440,-400", name: "OpenDisplay — iPad",
        frame: CGRect(x: 3440, y: -400, width: 1180, height: 820), isMain: false)

    private func card(slot: Int, monitor: MapaMonitorInfo) -> MapaWorkspaceCard {
        MapaWorkspaceCard(
            id: "\(slot)", displayName: "Workspace \(slot)",
            slot: slot, monitorName: monitor.name, monitorKey: monitor.key,
            isFocused: slot == 4, isVisible: true, tiles: [])
    }

    /// Gabriel's desk: Samsung above, built-in main below, iPad right,
    /// slots interleaved across displays (1 Samsung, 2/3 built-in,
    /// 4 iPad, 5 built-in). External groups share line one in
    /// connected order; main cards keep slot order on line two.
    func testExternalDisplaysFirstLineMainBelow() {
        let cards = [
            card(slot: 1, monitor: samsung),
            card(slot: 2, monitor: builtIn),
            card(slot: 3, monitor: builtIn),
            card(slot: 4, monitor: iPad),
            card(slot: 5, monitor: builtIn),
        ]
        let lines = mapaDisplayLines(cards, monitors: [builtIn, samsung, iPad])
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].isExternal)
        XCTAssertEqual(lines[0].groups.map(\.monitorKey), [samsung.key, iPad.key])
        XCTAssertEqual(lines[0].groups.map { $0.cards.map(\.slot) }, [[1], [4]])
        XCTAssertFalse(lines[1].isExternal)
        XCTAssertEqual(lines[1].groups.map(\.monitorKey), [builtIn.key])
        XCTAssertEqual(lines[1].groups.first?.cards.map(\.slot), [2, 3, 5])
    }

    func testSingleLineWhenOnlyMainOrOnlyExternalSurvivesFilter() {
        let mainOnly = mapaDisplayLines(
            [card(slot: 2, monitor: builtIn)], monitors: [builtIn, samsung, iPad])
        XCTAssertEqual(mainOnly.count, 1)
        XCTAssertFalse(mainOnly[0].isExternal)

        let externalOnly = mapaDisplayLines(
            [card(slot: 1, monitor: samsung), card(slot: 4, monitor: iPad)],
            monitors: [builtIn, samsung, iPad])
        XCTAssertEqual(externalOnly.count, 1)
        XCTAssertTrue(externalOnly[0].isExternal)
        XCTAssertEqual(externalOnly[0].groups.count, 2)

        // One connected display: one line, exactly the old grouping.
        let single = mapaDisplayLines(
            [card(slot: 1, monitor: builtIn), card(slot: 2, monitor: builtIn)],
            monitors: [builtIn])
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single[0].groups.first?.cards.map(\.slot), [1, 2])
        XCTAssertTrue(mapaDisplayLines([], monitors: [builtIn, samsung]).isEmpty)
    }

    func testShortMonitorNamesAndSlotHeaderLabel() {
        XCTAssertEqual(mapaShortMonitorName("Built-in Retina Display"), "Built-in")
        XCTAssertEqual(mapaShortMonitorName("OpenDisplay — iPad"), "iPad")
        XCTAssertEqual(mapaShortMonitorName("S34CG50"), "S34CG50")
        // Automatic name never pairs with the big slot number; a real
        // label or explicit name does.
        XCTAssertNil(mapaCardHeaderLabel(slot: 4, displayName: "Workspace 4"))
        XCTAssertNil(mapaCardHeaderLabel(slot: 4, displayName: "4"))
        XCTAssertEqual(mapaCardHeaderLabel(slot: 4, displayName: "SAC"), "SAC")
        XCTAssertEqual(mapaCardHeaderLabel(slot: 4, displayName: "A"), "A")
    }

    func testExternalLineKeepsAspectWidthsAndBlocksBalanced() {
        // Each external group keeps its display's aspect width:
        // Samsung ultrawide wide, iPad narrower, same first line.
        let samsungWidth = mapaCardWidth(displayFrame: samsung.frame)
        let iPadWidth = mapaCardWidth(displayFrame: iPad.frame)
        XCTAssertEqual(samsungWidth, 354.7, accuracy: 0.5)
        XCTAssertEqual(iPadWidth, 221.5, accuracy: 0.5)

        // Screenshot case on the ultrawide panel: one Samsung card and
        // one iPad card, each block one column, side by side.
        XCTAssertEqual(
            mapaGroupBlockColumns(cardCounts: [1, 1],
                                  cardWidths: [samsungWidth, iPadWidth],
                                  contentWidth: 3408),
            [1, 1])
        // Narrow panel, uneven groups: share follows card count and
        // the blocks plus gutter fit the content width, each block
        // priced at its own card width.
        let widths: [CGFloat] = [354, 222]
        let columns = mapaGroupBlockColumns(cardCounts: [3, 1], cardWidths: widths,
                                            contentWidth: 1000)
        XCTAssertEqual(columns, [2, 1])
        let total = zip(columns, widths).reduce(0) {
            $0 + CGFloat($1.0) * $1.1 + CGFloat($1.0 - 1) * 12
        } + 24
        XCTAssertLessThanOrEqual(total, 1000)
        // More blocks than fit: whole blocks wrap into rows.
        XCTAssertEqual(
            mapaGroupBlockRows(blockWidths: [320, 320, 320], contentWidth: 700),
            [[0, 1], [2]])
        XCTAssertEqual(
            mapaGroupBlockRows(blockWidths: [320, 320], contentWidth: 3408),
            [[0, 1]])
    }

    func testNativeFullscreenTileIsLabelled() {
        let tile = MapaWindowTile(
            id: 1, title: "vCME", appName: "Windows App", icon: nil, unitFrame: nil,
            isFocused: false, isFloating: false, isMinimized: false,
            isNativeFullscreen: true, tabCount: 1)
        XCTAssertTrue(mapaTileAccessibilityLabel(tile).contains("native fullscreen"))
    }
}
