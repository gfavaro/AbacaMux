@testable import AppBundle
import XCTest

/// Workspace-card drag: unified intent, hysteresis, and the
/// exact-slot ghost + insertion bar preview.
@MainActor
final class MapaCardDragTest: XCTestCase {
    private func card(_ id: String, monitor: String) -> MapaWorkspaceCard {
        MapaWorkspaceCard(id: id, displayName: "WS\(id)", monitorName: monitor,
                          monitorKey: monitor, isFocused: false, isVisible: true, tiles: [])
    }

    // Main group: 1 2 3 in a row. External group below: 4 5, wider
    // cards. External header above its cards.
    private var cards: [MapaWorkspaceCard] {
        [card("1", monitor: "main"), card("2", monitor: "main"), card("3", monitor: "main"),
         card("4", monitor: "ext"), card("5", monitor: "ext")]
    }
    private var frames: [(id: String, frame: CGRect)] {
        [(id: "1", frame: CGRect(x: 0, y: 0, width: 300, height: 210)),
         (id: "2", frame: CGRect(x: 312, y: 0, width: 300, height: 210)),
         (id: "3", frame: CGRect(x: 624, y: 0, width: 300, height: 210)),
         (id: "4", frame: CGRect(x: 0, y: 300, width: 400, height: 210)),
         (id: "5", frame: CGRect(x: 412, y: 300, width: 400, height: 210))]
    }
    private var monitorFrames: [String: CGRect] {
        ["main": CGRect(x: 0, y: -40, width: 924, height: 24),
         "ext": CGRect(x: 0, y: 260, width: 812, height: 24)]
    }

    private func intent(at point: CGPoint, dragging: String = "1",
                        previous: MapaCardDragIntent? = nil) -> MapaCardDragIntent? {
        mapaCardDragIntent(at: point, cardFrames: frames, cards: cards,
                           monitorFrames: monitorFrames, draggingId: dragging,
                           previous: previous)
    }

    private func preview(_ intent: MapaCardDragIntent, dragging: String = "1",
                         contentWidth: CGFloat = 924) -> MapaCardDragPreview? {
        mapaCardDragPreview(intent: intent, draggingId: dragging, cards: cards,
                            cardFrames: frames,
                            monitorNames: ["main": "Built-in", "ext": "Ultrawide"],
                            contentWidth: contentWidth,
                            cardWidth: { $0 == "ext" ? 400 : 300 })
    }

    func testIntentPrecedenceHeaderSwapReorder() {
        // Same display card: reorder, side by horizontal middle.
        XCTAssertEqual(intent(at: CGPoint(x: 400, y: 100)), .reorder(targetId: "2", placeAfter: false))
        XCTAssertEqual(intent(at: CGPoint(x: 600, y: 100)), .reorder(targetId: "2", placeAfter: true))
        // Card on another display: swap, not reorder.
        XCTAssertEqual(intent(at: CGPoint(x: 200, y: 400)), .swap(targetId: "4"))
        // Another display's header: show there. It wins over the
        // past-the-last-card reorder fallback a header below the
        // cards would otherwise also match.
        XCTAssertEqual(intent(at: CGPoint(x: 200, y: 272)), .showOnDisplay(monitorKey: "ext"))
        // Own display's header: nothing.
        XCTAssertNil(intent(at: CGPoint(x: 200, y: -28)))
        // Gap between cards, far from any slot: nothing.
        XCTAssertNil(intent(at: CGPoint(x: 306, y: 100), previous: nil))
        // Past the last card: reorder to the end, as before.
        XCTAssertEqual(intent(at: CGPoint(x: 500, y: 900)), .reorder(targetId: "5", placeAfter: true))
    }

    func testIntentHysteresisDoesNotFlickerOnBoundaries() {
        // Card middle: raw flips to after, shown intent holds until
        // the pointer clearly crosses.
        let before = MapaCardDragIntent.reorder(targetId: "2", placeAfter: false)
        XCTAssertEqual(intent(at: CGPoint(x: 467, y: 100), previous: before), before)
        XCTAssertEqual(intent(at: CGPoint(x: 500, y: 100), previous: before),
                       .reorder(targetId: "2", placeAfter: true))
        // Card seam into a swap target: holds reorder in the gap and
        // just inside the other display's card, then swaps.
        let swap = MapaCardDragIntent.swap(targetId: "4")
        XCTAssertEqual(intent(at: CGPoint(x: 200, y: 295), previous: swap), swap)
        XCTAssertEqual(intent(at: CGPoint(x: 200, y: 272), previous: swap),
                       .showOnDisplay(monitorKey: "ext"))
        // Header edge: holds show-on-display just below the header.
        let show = MapaCardDragIntent.showOnDisplay(monitorKey: "ext")
        XCTAssertEqual(intent(at: CGPoint(x: 200, y: 290), previous: show), show)
        XCTAssertEqual(intent(at: CGPoint(x: 200, y: 400), previous: show), swap)
        // Gap: holds across the seam spacing, releases when far away.
        XCTAssertEqual(intent(at: CGPoint(x: 306, y: 100),
                              previous: .reorder(targetId: "2", placeAfter: false)),
                       .reorder(targetId: "2", placeAfter: false))
        XCTAssertNil(intent(at: CGPoint(x: 306, y: 240), previous: before))
    }

    func testReorderGhostIsExactDestinationSlot() {
        // Drag 1 before 3: 1 ends in slot 2 (2 shifts into 1's slot),
        // bar on the seam between 2 and 3.
        let beforeThree = preview(.reorder(targetId: "3", placeAfter: false))!
        XCTAssertEqual(beforeThree.ghostFrame, frames[1].frame)
        XCTAssertEqual(beforeThree.insertionBar?.midX, 618)
        XCTAssertEqual(beforeThree.label, "Reorder · before WS3")
        XCTAssertFalse(beforeThree.isNoOp)
        // Drag 3 before 2: 3 ends in slot 2, bar between 1 and 2.
        let threeBeforeTwo = preview(.reorder(targetId: "2", placeAfter: false), dragging: "3")!
        XCTAssertEqual(threeBeforeTwo.ghostFrame, frames[1].frame)
        XCTAssertEqual(threeBeforeTwo.insertionBar?.midX, 306)
        // Drag 1 after 3: ends in the last slot, bar after 3.
        let afterThree = preview(.reorder(targetId: "3", placeAfter: true))!
        XCTAssertEqual(afterThree.ghostFrame, frames[2].frame)
        XCTAssertEqual(afterThree.insertionBar?.midX, 930)
        // Drag 2 after 1 / before 3: its own slot, a no-op that
        // says so instead of promising a move.
        for noOpIntent in [MapaCardDragIntent.reorder(targetId: "1", placeAfter: true),
                           .reorder(targetId: "3", placeAfter: false)] {
            let noOp = preview(noOpIntent, dragging: "2")!
            XCTAssertEqual(noOp.ghostFrame, frames[1].frame)
            XCTAssertTrue(noOp.isNoOp)
            XCTAssertEqual(noOp.label, "Stays here")
        }
    }

    func testReorderGhostWrapsRows() {
        // Two rows in one group; dragging the first card after the
        // third lands it in the third slot (second row), bar after 3.
        let rowCards = [card("1", monitor: "main"), card("2", monitor: "main"),
                        card("3", monitor: "main"), card("4", monitor: "main")]
        let rowFrames: [(id: String, frame: CGRect)] = [
            (id: "1", frame: CGRect(x: 0, y: 0, width: 300, height: 210)),
            (id: "2", frame: CGRect(x: 312, y: 0, width: 300, height: 210)),
            (id: "3", frame: CGRect(x: 0, y: mapaCardHeight + 12, width: 300, height: mapaCardHeight)),
            (id: "4", frame: CGRect(x: 312, y: mapaCardHeight + 12, width: 300, height: mapaCardHeight)),
        ]
        let wrapped = mapaCardDragPreview(intent: .reorder(targetId: "3", placeAfter: true),
                                          draggingId: "1", cards: rowCards,
                                          cardFrames: rowFrames, monitorNames: [:],
                                          contentWidth: 612, cardWidth: { _ in 300 })!
        XCTAssertEqual(wrapped.ghostFrame, rowFrames[2].frame)
        XCTAssertEqual(wrapped.insertionBar?.midX, 306)
        XCTAssertEqual(wrapped.insertionBar?.midY, rowFrames[2].frame.midY)
    }

    func testSwapGhostCoversTargetCardExactly() {
        let swap = preview(.swap(targetId: "4"))!
        XCTAssertEqual(swap.ghostFrame, frames[3].frame)
        XCTAssertNil(swap.insertionBar)
        XCTAssertEqual(swap.label, "Swap displays")
        XCTAssertFalse(swap.isNoOp)
    }

    func testShowOnDisplayGhostLandsInDestinationGroupSlot() {
        // Drag 2 (order between 1 and 3, both main; ext cards 4, 5
        // come after it): lands first in the ext group, ghost over
        // 4's slot at ext card width, bar on its leading seam.
        let show = preview(.showOnDisplay(monitorKey: "ext"), dragging: "2")!
        XCTAssertEqual(show.ghostFrame, frames[3].frame)
        XCTAssertEqual(show.insertionBar?.midX, -6)
        XCTAssertEqual(show.label, "Show on Ultrawide")
        // Drag 5 to main: every main card precedes it, so it appends
        // after 3 — next grid cell, wrapping when the row is full.
        let append = preview(.showOnDisplay(monitorKey: "main"), dragging: "5",
                             contentWidth: 1400)!
        XCTAssertEqual(append.ghostFrame, CGRect(x: 936, y: 0, width: 300, height: mapaCardHeight))
        XCTAssertEqual(append.insertionBar?.midX, 930)
        let wrappedAppend = preview(.showOnDisplay(monitorKey: "main"), dragging: "5",
                                    contentWidth: 924)!
        XCTAssertEqual(wrappedAppend.ghostFrame, CGRect(x: 0, y: mapaCardHeight + 12, width: 300, height: mapaCardHeight))
        XCTAssertEqual(wrappedAppend.label, "Show on Built-in")
    }
}
