@testable import AppBundle
import AppKit
import Common
import XCTest

/// Card width follows the display's aspect ratio at a fixed row
/// height: ultrawide cards wider, built-in squarer, tile geometry at
/// real proportions. Overflow wraps to more rows (vertical scroll),
/// never sideways and never by shrinking cards below their aspect.
@MainActor
final class MapaCardLayoutTest: XCTestCase {
    private let builtIn = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let ultrawide = CGRect(x: 1512, y: 0, width: 3440, height: 1440)
    private let sixteenNine = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    func testCardWidthProportionalToDisplayAspect() {
        let builtInWidth = mapaCardWidth(displayFrame: builtIn)
        let ultrawideWidth = mapaCardWidth(displayFrame: ultrawide)
        // Schematic (card minus padding) keeps the real aspect ratio
        // at the fixed schematic height.
        XCTAssertEqual((builtInWidth - 20) / mapaCardSchematicHeight,
                       builtIn.width / builtIn.height, accuracy: 0.001)
        XCTAssertEqual((ultrawideWidth - 20) / mapaCardSchematicHeight,
                       ultrawide.width / ultrawide.height, accuracy: 0.001)
        XCTAssertGreaterThan(ultrawideWidth, builtInWidth + 100,
                             "S34CG50 ultrawide cards are visibly wider")
        XCTAssertEqual(builtInWidth, 263.2, accuracy: 0.5)
        XCTAssertEqual(ultrawideWidth, 397.4, accuracy: 0.5)
    }

    func testSingleDisplayWidthUnchangedIsh() {
        // A lone 16:9 display lands where the old adaptive grid did
        // (~300pt cards), so single-display Mapa looks the same.
        XCTAssertEqual(mapaCardWidth(displayFrame: sixteenNine), 300.9, accuracy: 0.5)
        // Unknown/degenerate display geometry falls back to the old size.
        XCTAssertEqual(mapaCardWidth(displayFrame: .zero), 300)
    }

    func testExtremeAspectsClamp() {
        let portrait = CGRect(x: 0, y: 0, width: 1080, height: 1920)
        XCTAssertEqual(mapaCardWidth(displayFrame: portrait), 210,
                       "portrait cards stay usable, not slivers")
        let superUltrawide = CGRect(x: 0, y: 0, width: 5120, height: 1440)
        XCTAssertEqual(mapaCardWidth(displayFrame: superUltrawide), 460,
                       "32:9 cards do not eat the whole row")
    }

    func testOverflowCapsAtContentWidthAndWrapsToRows() {
        // Panel narrower than an ultrawide card: cap, one column,
        // cards wrap into rows for the vertical scroll.
        let capped = mapaCardWidth(displayFrame: ultrawide, contentWidth: 320)
        XCTAssertEqual(capped, 320)
        XCTAssertEqual(mapaCardColumns(contentWidth: 320, cardWidth: capped), 1)
        XCTAssertEqual(mapaCardRows(count: 5, columns: 1), 5)
        // Built-in panel content: built-in group fits more, narrower
        // cards per row than the ultrawide group.
        let content: CGFloat = 1512 - 32
        let builtInColumns = mapaCardColumns(
            contentWidth: content,
            cardWidth: mapaCardWidth(displayFrame: builtIn, contentWidth: content))
        let ultrawideColumns = mapaCardColumns(
            contentWidth: content,
            cardWidth: mapaCardWidth(displayFrame: ultrawide, contentWidth: content))
        XCTAssertEqual(builtInColumns, 5)
        XCTAssertEqual(ultrawideColumns, 3)
        XCTAssertEqual(mapaCardRows(count: 7, columns: builtInColumns), 2)
        XCTAssertEqual(mapaCardRows(count: 7, columns: ultrawideColumns), 3)
        XCTAssertEqual(mapaCardRows(count: 0, columns: 3), 0)
    }

    func testModelCardWidthAndColumnsPerDisplayGroup() {
        let model = MapaModel()
        model.monitors = [
            MapaMonitorInfo(key: "0,0", name: "Built-in", frame: builtIn, isMain: true),
            MapaMonitorInfo(key: "1512,0", name: "S34CG50", frame: ultrawide, isMain: false),
        ]
        model.contentWidth = 1512 - 32
        model.cards = [
            MapaWorkspaceCard(id: "1", displayName: "Workspace 1", monitorName: "Built-in",
                              monitorKey: "0,0", isFocused: true, isVisible: true, tiles: []),
            MapaWorkspaceCard(id: "4", displayName: "Workspace 4", monitorName: "S34CG50",
                              monitorKey: "1512,0", isFocused: false, isVisible: true, tiles: []),
        ]
        XCTAssertEqual(model.cardWidth(monitorKey: "0,0"),
                       mapaCardWidth(displayFrame: builtIn, contentWidth: model.contentWidth))
        XCTAssertGreaterThan(model.cardWidth(monitorKey: "1512,0"),
                             model.cardWidth(monitorKey: "0,0"))
        // Keyboard stride follows the selected card's group.
        model.selection = 0
        XCTAssertEqual(model.selectedCardColumns, 5)
        model.selection = 1
        XCTAssertEqual(model.selectedCardColumns, 3)
        // Ghost sizing uses the same group width (its display group).
        XCTAssertEqual(model.cardWidth(monitorKey: "0,0"),
                       mapaCardWidth(displayFrame: builtIn, contentWidth: model.contentWidth))
    }

    func testFixedRowHeight() {
        // Header 24 + spacing 8 + schematic + padding 20.
        XCTAssertEqual(mapaCardHeight, 24 + 8 + mapaCardSchematicHeight + 20)
    }
}
