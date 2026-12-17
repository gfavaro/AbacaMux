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
        // Schematic keeps the display proportion, widened 1.25x so
        // the whole card reads horizontal and titles stay legible.
        XCTAssertEqual((builtInWidth - 20) / mapaCardSchematicHeight,
                       builtIn.width / builtIn.height * 1.25, accuracy: 0.001)
        XCTAssertEqual((ultrawideWidth - 20) / mapaCardSchematicHeight,
                       ultrawide.width / ultrawide.height * 1.25, accuracy: 0.001)
        XCTAssertGreaterThan(ultrawideWidth, builtInWidth + 80,
                             "S34CG50 ultrawide cards are visibly wider")
        XCTAssertEqual(builtInWidth, 235.6, accuracy: 0.5)
        XCTAssertEqual(ultrawideWidth, 354.4, accuracy: 0.5)
    }

    func testSingleDisplayWidthUnchangedIsh() {
        // A lone 16:9 display gets a moderate horizontal card.
        XCTAssertEqual(mapaCardWidth(displayFrame: sixteenNine), 268.9, accuracy: 0.5)
        // Unknown/degenerate display geometry falls back to the old size.
        XCTAssertEqual(mapaCardWidth(displayFrame: .zero), 300)
    }

    func testExtremeAspectsClamp() {
        let portrait = CGRect(x: 0, y: 0, width: 1080, height: 1920)
        XCTAssertEqual(mapaCardWidth(displayFrame: portrait), 210,
                       "portrait cards stay usable, not slivers")
        let superUltrawide = CGRect(x: 0, y: 0, width: 5120, height: 1440)
        XCTAssertEqual(mapaCardWidth(displayFrame: superUltrawide), 440,
                       "32:9 cards do not eat the whole row")
    }

    func testOverflowCapsAtContentWidthAndWrapsToRows() {
        // Panel narrower than an ultrawide card: cap, one column,
        // cards wrap into rows for the vertical scroll.
        let capped = mapaCardWidth(displayFrame: ultrawide, contentWidth: 260)
        XCTAssertEqual(capped, 260)
        XCTAssertEqual(mapaCardColumns(contentWidth: 260, cardWidth: capped), 1)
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
        XCTAssertEqual(builtInColumns, 6)
        XCTAssertEqual(ultrawideColumns, 4)
        XCTAssertEqual(mapaCardRows(count: 7, columns: builtInColumns), 2)
        XCTAssertEqual(mapaCardRows(count: 7, columns: ultrawideColumns), 2)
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
        // External groups keep their own display's aspect width:
        // the ultrawide is not squashed to a shared line width.
        XCTAssertEqual(model.cardWidth(monitorKey: "1512,0"),
                       mapaCardWidth(displayFrame: ultrawide, contentWidth: model.contentWidth))
        XCTAssertGreaterThan(model.cardWidth(monitorKey: "1512,0"),
                             model.cardWidth(monitorKey: "0,0"))
        // Keyboard stride follows the selected card's group block:
        // the main grid fits six, the lone external block is one
        // column wide on the external line.
        model.selection = 0
        XCTAssertEqual(model.selectedCardColumns, 6)
        model.selection = 1
        XCTAssertEqual(model.selectedCardColumns, 1)
        // Ghost sizing uses the same group width (its display group).
        XCTAssertEqual(model.cardWidth(monitorKey: "0,0"),
                       mapaCardWidth(displayFrame: builtIn, contentWidth: model.contentWidth))
    }

    func testFixedRowHeight() {
        // Header 24 + spacing 8 + schematic + padding 20.
        XCTAssertEqual(mapaCardHeight, 24 + 8 + mapaCardSchematicHeight + 20)
        // Shorter than the old 192: dense cards read horizontal.
        XCTAssertEqual(mapaCardHeight, 164)
    }

    func testExternalDisplaysKeepOwnAspectWidths() {
        // Gabriel's desk: Samsung ultrawide, iPad, built-in. Each
        // schematic keeps its display's proportion (1.25x widened); no shared
        // external width squashes one or stretches the other.
        let iPad = CGRect(x: 3440, y: -400, width: 1180, height: 820)
        for frame in [ultrawide, iPad, builtIn] {
            let width = mapaCardWidth(displayFrame: frame)
            XCTAssertEqual((width - 20) / mapaCardSchematicHeight,
                           frame.width / frame.height * 1.25, accuracy: 0.001)
        }
        XCTAssertGreaterThan(mapaCardWidth(displayFrame: ultrawide),
                             mapaCardWidth(displayFrame: iPad) + 80)
        XCTAssertEqual(mapaCardWidth(displayFrame: iPad), 221.5, accuracy: 0.5)
    }
}
