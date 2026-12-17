@testable import AppBundle
import XCTest

/// Exact-geometry drop ghost + intent hysteresis (Mapa drag preview).
@MainActor
final class MapaDropGhostTest: XCTestCase {
    func testDropGhostIsExactFinalGeometry() {
        let tile = CGRect(x: 340, y: 60, width: 260, height: 140)
        // Split: half the tile, on the named side.
        XCTAssertEqual(mapaDropGhostFrame(.left, in: tile),
                       CGRect(x: 342, y: 62, width: 126, height: 136))
        XCTAssertEqual(mapaDropGhostFrame(.right, in: tile),
                       CGRect(x: 472, y: 62, width: 126, height: 136))
        XCTAssertEqual(mapaDropGhostFrame(.top, in: tile),
                       CGRect(x: 342, y: 62, width: 256, height: 66))
        XCTAssertEqual(mapaDropGhostFrame(.bottom, in: tile),
                       CGRect(x: 342, y: 132, width: 256, height: 66))
        // Swap: the whole tile. Tab: a segment of the top strip.
        XCTAssertEqual(mapaDropGhostFrame(.middle, in: tile), tile.insetBy(dx: 2, dy: 2))
        let tab = mapaDropGhostFrame(.tab, in: tile)
        XCTAssertEqual(tab.minY, tile.minY + 2)
        XCTAssertLessThan(tab.height, tile.height / 3)
        XCTAssertEqual(tab.width, 126)
        // Insertion bar sits on the split seam; none for swap/tab.
        XCTAssertEqual(mapaDropInsertionBar(.left, in: tile)?.midX, tile.midX)
        XCTAssertEqual(mapaDropInsertionBar(.bottom, in: tile)?.midY, tile.midY)
        XCTAssertNil(mapaDropInsertionBar(.middle, in: tile))
        XCTAssertNil(mapaDropInsertionBar(.tab, in: tile))
        // Labels stay short and action-named.
        XCTAssertEqual(MapaDropTarget(cardId: "2", tileId: 10, zone: .left).label, "Split left")
        XCTAssertEqual(MapaDropTarget(cardId: "2", tileId: 10, zone: .middle).label, "Swap")
        XCTAssertEqual(MapaDropTarget(cardId: "2", tileId: 10, zone: .tab).label, "Join as tab")
    }

    func testIntentZoneHysteresisDoesNotFlickerOnBoundary() {
        let tile = CGRect(x: 340, y: 60, width: 260, height: 140)
        // Just past the left zone's right edge: raw zone flips, the
        // shown intent holds until the pointer clearly leaves.
        let leftFrame = mapaIntentZoneFrame(.left, in: tile)!
        let nearBoundary = CGPoint(x: leftFrame.maxX + 3, y: tile.midY)
        XCTAssertNotEqual(mapaIntentZone(at: nearBoundary, in: tile), .left)
        XCTAssertEqual(mapaIntentZone(at: nearBoundary, in: tile, previous: .left), .left)
        // Well past the margin, the intent follows the pointer.
        let far = CGPoint(x: tile.midX, y: tile.midY)
        XCTAssertEqual(mapaIntentZone(at: far, in: tile, previous: .left), .middle)
        // Outside the tile, no zone regardless of history.
        XCTAssertNil(mapaIntentZone(at: CGPoint(x: 900, y: 900), in: tile, previous: .left))
    }

}
