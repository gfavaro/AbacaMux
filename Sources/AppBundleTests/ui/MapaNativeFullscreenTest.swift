@testable import AppBundle
import AppKit
import Common
import XCTest

/// Native macOS fullscreen in the Mapa: the window lives in its own
/// Space, so the tile/card say so, Enter and double-click go to that
/// Space through the public AX raise, and the tile never drags
/// between workspaces.
@MainActor
final class MapaNativeFullscreenTest: XCTestCase {
    private func tile(_ id: UInt32, fullscreen: Bool = false, minimized: Bool = false,
                      monitor: String = "S34CG50",
                      frame: CGRect? = nil) -> MapaWindowTile {
        MapaWindowTile(
            id: id, title: "vCME", appName: "Windows App", icon: nil, unitFrame: frame,
            isFocused: false, isFloating: false, isMinimized: minimized,
            isNativeFullscreen: fullscreen, monitorName: monitor, tabCount: 1)
    }

    private func makeCard(id: String = "1", tiles: [MapaWindowTile]) -> MapaWorkspaceCard {
        MapaWorkspaceCard(
            id: id, displayName: "Workspace \(id)", slot: Int(id) ?? 1,
            monitorName: "S34CG50", monitorKey: "0,-1440",
            isFocused: true, isVisible: true, tiles: tiles)
    }

    func testEnterOnCardWithFullscreenGoesToFullscreenWindow() {
        let card = makeCard(tiles: [tile(1), tile(2, fullscreen: true)])
        XCTAssertTrue(card.hasNativeFullscreen)
        XCTAssertEqual(card.nativeFullscreenTile?.id, 2)
        // No tile selected: Enter targets the fullscreen window's
        // Space, not the workspace behind it.
        XCTAssertEqual(mapaActivateTarget(card: card, enterTile: nil), .window(2))
    }

    func testSelectedTileWinsOverFullscreenCard() {
        let card = makeCard(tiles: [tile(1), tile(2, fullscreen: true)])
        XCTAssertEqual(mapaActivateTarget(card: card, enterTile: tile(1)), .window(1))
        XCTAssertEqual(mapaActivateTarget(card: card, enterTile: tile(2, fullscreen: true)), .window(2))
    }

    func testEnterOnPlainCardSwitchesWorkspace() {
        let card = makeCard(tiles: [tile(1), tile(2, minimized: true)])
        XCTAssertFalse(card.hasNativeFullscreen)
        XCTAssertEqual(mapaActivateTarget(card: card, enterTile: nil), .workspace("1"))
        XCTAssertEqual(mapaActivateTarget(card: makeCard(tiles: []), enterTile: nil), .workspace("1"))
    }

    func testFullscreenIsSearchableAndAnnounced() {
        let fullscreen = tile(2, fullscreen: true)
        XCTAssertTrue(fullscreen.searchText.contains("fullscreen"))
        let cards = [makeCard(tiles: [tile(1), fullscreen])]
        XCTAssertEqual(mapaFilterCards(cards, query: "fullscreen").count, 1)
        XCTAssertEqual(mapaFilterCards(cards, query: "windows app").count, 1)
        XCTAssertEqual(mapaFilterCards(cards, query: "vcme").count, 1)
        XCTAssertEqual(mapaBestMatchingTile(in: cards[0], query: "fullscreen")?.id, 2)
        XCTAssertTrue(mapaTileAccessibilityLabel(fullscreen).contains("native fullscreen"))
        XCTAssertTrue(mapaCardAccessibilityLabel(slot: 1, card: cards[0])
            .contains("contains a native fullscreen window"))
        XCTAssertFalse(mapaCardAccessibilityLabel(slot: 1, card: makeCard(tiles: [tile(1)]))
            .contains("fullscreen"))
    }

    func testFullscreenNamesTileAndMonitorPosition() {
        let fullscreen = tile(2, fullscreen: true)
        // Chip and position name the monitor, not just the state.
        XCTAssertEqual(mapaFullscreenChipText(fullscreen), "fullscreen \u{00b7} S34CG50")
        XCTAssertEqual(mapaTilePositionDescription(fullscreen), "full screen on S34CG50")
        XCTAssertEqual(mapaFullscreenSummary(fullscreen),
                       "Windows App \u{2014} vCME \u{00b7} fullscreen \u{00b7} S34CG50 (full screen on S34CG50)")
        // Search, tile VoiceOver and card VoiceOver all say which
        // window it is and where on which monitor it sits.
        XCTAssertTrue(fullscreen.searchText.contains("s34cg50"))
        XCTAssertTrue(fullscreen.searchText.contains("full screen"))
        let cards = [makeCard(tiles: [tile(1), fullscreen])]
        XCTAssertEqual(mapaFilterCards(cards, query: "fullscreen s34cg50").count, 1)
        XCTAssertTrue(mapaTileAccessibilityLabel(fullscreen)
            .contains("Windows App: vCME"))
        XCTAssertTrue(mapaTileAccessibilityLabel(fullscreen)
            .contains("native fullscreen, full screen on S34CG50"))
        XCTAssertTrue(mapaCardAccessibilityLabel(slot: 1, card: cards[0])
            .contains("native fullscreen window, Windows App: vCME, full screen on S34CG50"))
        // Built-in shortens; an unnamed display still reads plainly,
        // and the card's monitor fills in for a tile without one.
        let builtIn = tile(3, fullscreen: true, monitor: "Built-in Retina Display")
        XCTAssertEqual(mapaFullscreenChipText(builtIn), "fullscreen \u{00b7} Built-in")
        XCTAssertEqual(mapaTilePositionDescription(builtIn), "full screen on Built-in")
        let unnamed = tile(4, fullscreen: true, monitor: "")
        XCTAssertEqual(mapaFullscreenChipText(unnamed), "fullscreen")
        XCTAssertEqual(mapaTilePositionDescription(unnamed), "full screen")
        XCTAssertEqual(mapaFullscreenChipText(unnamed, monitorName: "S34CG50"),
                       "fullscreen \u{00b7} S34CG50")
        XCTAssertNil(mapaTilePositionDescription(tile(5)))
    }

    func testFullscreenTileTakesNoPartInTileResolution() {
        let left = CGRect(x: 0, y: 0, width: 0.5, height: 1)
        // A stale preview frame from before fullscreen must not
        // shrink or move the other tile: the fullscreen window is
        // drawn as its own card, outside tile resolution.
        let frames = mapaResolvedUnitFrames([
            tile(1, frame: left),
            tile(2, fullscreen: true, frame: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)),
        ])
        XCTAssertEqual(frames[0], left)
    }

    func testFullscreenGetsOwnCardLinkedToOriginWorkspace() {
        // Own card in the monitor group, linked to the origin
        // workspace: no invented slot, normal tiles get none.
        let origin = makeCard(tiles: [tile(1), tile(2, fullscreen: true),
                                      tile(3, fullscreen: true)])
        let plain = makeCard(id: "2", tiles: [tile(4)])
        let entries = mapaFullscreenCardEntries([origin, plain])
        XCTAssertEqual(entries.map(\.tile.id), [2, 3])
        XCTAssertEqual(entries.map(\.originCard.id), ["1", "1"])
        XCTAssertEqual(entries.map(\.id), ["fullscreen-2", "fullscreen-3"])
        XCTAssertTrue(mapaFullscreenCardEntries([plain]).isEmpty)
        XCTAssertTrue(mapaFullscreenCardEntries([]).isEmpty)
        // In the display group the exceptional card sits immediately
        // after its origin workspace, never after every workspace
        // where it would read as the next slot.
        XCTAssertEqual(mapaDisplayGroupItems([origin, plain]).map(\.id),
                       ["1", "fullscreen-2", "fullscreen-3", plain.id])
    }

    func testFullscreenWindowNeedsRaiseToSwitchSpace() {
        let workspace = Workspace.get(byName: "mapa-fullscreen-raise")
        let plain = TestWindow.new(id: 9101, parent: workspace.rootTilingContainer)
        XCTAssertFalse(plain.needsNativeFullscreenRaise)
        // Parked in the fullscreen container: raise, whatever the
        // last-known cache says.
        let fullscreen = TestWindow.new(id: 9102, parent: workspace.macOsNativeFullscreenWindowsContainer)
        XCTAssertTrue(fullscreen.needsNativeFullscreenRaise)
        // Known fullscreen from observation, container not yet moved.
        plain.recordObservedNativeState(fullscreen: true, minimized: false,
                                        token: plain.nativeStateObservationToken())
        XCTAssertTrue(plain.needsNativeFullscreenRaise)
    }
}
