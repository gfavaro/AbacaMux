@testable import AppBundle
import AppKit
import XCTest

@MainActor
final class MapaTest: XCTestCase {
    private func tile(_ id: UInt32, _ app: String, _ title: String) -> MapaWindowTile {
        MapaWindowTile(id: id, title: title, appName: app, icon: nil, unitFrame: nil,
                       isFocused: false, isFloating: false, isMinimized: false, tabCount: 1)
    }

    private func card(_ id: String, _ name: String, monitor: String = "0,0",
                      tiles: [MapaWindowTile] = []) -> MapaWorkspaceCard {
        MapaWorkspaceCard(id: id, displayName: name, monitorName: monitor, monitorKey: monitor,
                          isFocused: false, isVisible: false, tiles: tiles)
    }

    func testFilterMatchesWorkspaceAppAndTitle() {
        let cards = [
            card("1", "Leclerc", tiles: [tile(1, "Helium", "SAC story")]),
            card("2", "Mail", tiles: [tile(2, "Mail", "Inbox")]),
            card("3", "Code", tiles: [tile(3, "Zed", "MapaPanel.swift")]),
        ]
        XCTAssertEqual(mapaFilterCards(cards, query: "").map(\.id), ["1", "2", "3"])
        XCTAssertEqual(mapaFilterCards(cards, query: "leclerc").map(\.id), ["1"])
        XCTAssertEqual(mapaFilterCards(cards, query: "helium").map(\.id), ["1"])
        XCTAssertEqual(mapaFilterCards(cards, query: "inbox").map(\.id), ["2"])
        XCTAssertEqual(mapaFilterCards(cards, query: "zzz").map(\.id), [])
    }

    func testBestMatchingTileForEnter() {
        let card = card("1", "Leclerc", tiles: [tile(1, "Helium", "SAC story"), tile(2, "Teams", "Reuniao")])
        XCTAssertEqual(mapaBestMatchingTile(in: card, query: "teams")?.id, 2)
        XCTAssertNil(mapaBestMatchingTile(in: card, query: ""))
        XCTAssertNil(mapaBestMatchingTile(in: card, query: "leclerc"))
    }

    func testGridNavigationClamps() {
        // 7 cards, 3 columns: rows [0,1,2] [3,4,5] [6]
        XCTAssertEqual(mapaGridSelection(current: 0, dx: 1, dy: 0, count: 7, columns: 3), 1)
        XCTAssertEqual(mapaGridSelection(current: 2, dx: 1, dy: 0, count: 7, columns: 3), 2)
        XCTAssertEqual(mapaGridSelection(current: 3, dx: -1, dy: 0, count: 7, columns: 3), 3)
        XCTAssertEqual(mapaGridSelection(current: 1, dx: 0, dy: 1, count: 7, columns: 3), 4)
        XCTAssertEqual(mapaGridSelection(current: 4, dx: 0, dy: 1, count: 7, columns: 3), 4)
        XCTAssertEqual(mapaGridSelection(current: 6, dx: 0, dy: -1, count: 7, columns: 3), 3)
        XCTAssertEqual(mapaGridSelection(current: 0, dx: 0, dy: -1, count: 7, columns: 3), 0)
        XCTAssertEqual(mapaGridSelection(current: 0, dx: 1, dy: 0, count: 0, columns: 3), 0)
    }

    func testFallbackFramesTileTheUnitSquare() {
        XCTAssertEqual(mapaFallbackUnitFrames(count: 0), [])
        let frames = mapaFallbackUnitFrames(count: 4)
        XCTAssertEqual(frames.count, 4)
        XCTAssertEqual(frames[0], CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        XCTAssertEqual(frames[3], CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
    }

    func testCardsGroupByMonitorPreservingOrder() {
        let cards = [card("1", "A", monitor: "0,0"), card("2", "B", monitor: "100,0"), card("3", "C", monitor: "0,0")]
        let groups = mapaCardsByMonitor(cards)
        XCTAssertEqual(groups.map(\.monitorKey), ["0,0", "100,0"])
        XCTAssertEqual(groups[0].cards.map(\.id), ["1", "3"])
        XCTAssertEqual(groups[1].cards.map(\.id), ["2"])
    }

    func testModelEnterTileAndTabCycle() {
        let model = MapaModel()
        model.cards = [card("1", "One", tiles: [tile(1, "A", "a"), tile(2, "B", "b")]),
                       card("2", "Two", tiles: [tile(3, "C", "c")])]
        model.columns = 2
        XCTAssertNil(model.enterTile)
        model.cycleTile(backwards: false)
        XCTAssertEqual(model.enterTile?.id, 1)
        model.cycleTile(backwards: false)
        XCTAssertEqual(model.enterTile?.id, 2)
        model.cycleTile(backwards: false)
        XCTAssertEqual(model.enterTile?.id, 1)
        model.move(dx: 1, dy: 0)
        XCTAssertEqual(model.selectedCard?.id, "2")
        XCTAssertNil(model.enterTile)
        model.query = "c"
        XCTAssertEqual(model.enterTile?.id, 3)
    }

    func testMapaConfigParsingAndDefaults() {
        let defaults = parseConfig("config-version = 2\n")
        XCTAssertTrue(defaults.errors.isEmpty, "\(defaults.errors)")
        XCTAssertEqual(defaults.config.mapa, MapaConfig())
        XCTAssertFalse(defaults.config.mapa.hoverTrigger)
        XCTAssertEqual(defaults.config.mapa.gesture, .vertical)
        XCTAssertEqual(defaults.config.workspaceSwipe.axis, .horizontal)

        let parsed = parseConfig("""
        config-version = 2
        [mapa]
        hover-trigger = true
        gesture = 'vertical'
        """)
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        XCTAssertTrue(parsed.config.mapa.hoverTrigger)
        XCTAssertEqual(parsed.config.mapa.gesture, .vertical)

        let invalid = parseConfig("""
        config-version = 2
        [mapa]
        gesture = 'diagonal'
        """)
        XCTAssertFalse(invalid.errors.isEmpty)
    }

    func testMapaDoctorWarnings() {
        var config = Config()
        XCTAssertEqual(mapaWarnings(config), [])

        config.legacySidebar.enabled = true
        XCTAssertTrue(mapaWarnings(config).contains { $0.contains("[workspace-sidebar] is legacy") })

        config = Config()
        config.workspaceSwipe.enabled = true
        config.workspaceSwipe.axis = .vertical
        config.mapa.gesture = .vertical
        XCTAssertTrue(mapaWarnings(config).contains { $0.contains("collides") })

        config.workspaceSwipe.axis = .horizontal
        XCTAssertFalse(mapaWarnings(config).contains { $0.contains("collides") })

        config = Config()
        config.mapa.hoverTrigger = true
        XCTAssertTrue(mapaWarnings(config).contains { $0.contains("hover-trigger") })
    }

    func testMapaGestureArbitration() {
        var config = Config()
        config.labsScrollingMinimapEnabled = true
        // Defaults: horizontal workspaces, vertical Mapa — no collision.
        XCTAssertEqual(mapaEffectiveGesture(config), .vertical)
        // Same axis: workspace swipes keep it, Mapa gesture is inactive.
        config.workspaceSwipe.axis = .vertical
        XCTAssertEqual(mapaEffectiveGesture(config), .off)
        // Labs off: workspace swipes are inactive, Mapa may use the axis.
        config.labsScrollingMinimapEnabled = false
        XCTAssertEqual(mapaEffectiveGesture(config), .vertical)
        // Workspace swipes disabled: no collision either.
        config.labsScrollingMinimapEnabled = true
        config.workspaceSwipe.enabled = false
        XCTAssertEqual(mapaEffectiveGesture(config), .vertical)
        config.mapa.gesture = .off
        XCTAssertEqual(mapaEffectiveGesture(config), .off)
        config.mapa.gesture = .horizontal
        config.workspaceSwipe.enabled = true
        config.workspaceSwipe.axis = .horizontal
        XCTAssertEqual(mapaEffectiveGesture(config), .off)
        config.workspaceSwipe.axis = .vertical
        XCTAssertEqual(mapaEffectiveGesture(config), .horizontal)
    }

    func testMapaGestureReceiverDirections() {
        var open = false
        var opened = 0
        var closed = 0
        let receiver = MapaDockSwipeReceiver(axis: .vertical,
            isMapaOpen: { open },
            openMapa: { opened += 1; open = true },
            closeMapa: { closed += 1; open = false })
        // Bottom-to-top (negative progress) opens on commit.
        XCTAssertEqual(receiver.dockSwipeBegan(positive: false, progress: 0.2, timestamp: 0), .started)
        receiver.dockSwipeEnded(commit: false, progress: 0.2, velocity: 0, timestamp: 1)
        XCTAssertEqual(opened, 0, "cancelled swipe does not open")
        XCTAssertEqual(receiver.dockSwipeBegan(positive: false, progress: 0.6, timestamp: 2), .started)
        receiver.dockSwipeEnded(commit: true, progress: 0.6, velocity: 0, timestamp: 3)
        XCTAssertEqual(opened, 1)
        // Opening again while open is ignored; top-to-bottom closes.
        XCTAssertEqual(receiver.dockSwipeBegan(positive: false, progress: 0.6, timestamp: 4), .ignored)
        XCTAssertEqual(receiver.dockSwipeBegan(positive: true, progress: 0.6, timestamp: 5), .started)
        receiver.dockSwipeEnded(commit: true, progress: 0.6, velocity: 0, timestamp: 6)
        XCTAssertEqual(closed, 1)
        // Top-to-bottom with the Mapa closed stays with macOS.
        XCTAssertEqual(receiver.dockSwipeBegan(positive: true, progress: 0.6, timestamp: 7), .unavailable)
        XCTAssertTrue(MapaDockSwipeReceiver.isOpeningSwipe(axis: .horizontal, positive: true))
        XCTAssertFalse(MapaDockSwipeReceiver.isOpeningSwipe(axis: .horizontal, positive: false))
    }

    func testRenameShortcutParsing() {
        XCTAssertEqual(MapaShortcut.parse("cmd-r"), MapaShortcut(modifiers: [.cmd], key: "r"))
        XCTAssertEqual(MapaShortcut.parse("CMD-Shift-R")?.notation, "cmd-shift-r")
        XCTAssertEqual(MapaShortcut.parse("f2"), MapaShortcut(modifiers: [], key: "f2"))
        XCTAssertNil(MapaShortcut.parse("r"), "a bare letter would fight typing-to-filter")
        XCTAssertNil(MapaShortcut.parse("cmd-cmd-r"))
        XCTAssertNil(MapaShortcut.parse("cmd-"))
        XCTAssertNil(MapaShortcut.parse("hyper-r"))
        XCTAssertNil(MapaShortcut.parse("cmd-rr"))

        let parsed = parseConfig("config-version = 2\n[mapa]\nrename-shortcut = 'ctrl-alt-r'\n")
        XCTAssertTrue(parsed.errors.isEmpty, "\(parsed.errors)")
        XCTAssertEqual(parsed.config.mapa.renameShortcut, "ctrl-alt-r")
        XCTAssertEqual(parsed.config.mapa.parsedRenameShortcut.modifiers, [.ctrl, .alt])

        let invalid = parseConfig("config-version = 2\n[mapa]\nrename-shortcut = 'r'\n")
        XCTAssertFalse(invalid.errors.isEmpty)
        XCTAssertEqual(parseConfig("config-version = 2\n").config.mapa.renameShortcut, "cmd-r")
    }

    func testGlideBaselineAndProgress() {
        XCTAssertEqual(mapaGlideBaseline(durationMs: 100, animationsEnabled: true, reduceMotion: false), 0.16)
        XCTAssertEqual(mapaGlideBaseline(durationMs: 200, animationsEnabled: true, reduceMotion: false), 0.2)
        XCTAssertEqual(mapaGlideBaseline(durationMs: 900, animationsEnabled: true, reduceMotion: false), 0.26)
        XCTAssertEqual(mapaGlideBaseline(durationMs: 200, animationsEnabled: false, reduceMotion: false), 0)
        XCTAssertEqual(mapaGlideBaseline(durationMs: 200, animationsEnabled: true, reduceMotion: true), 0)
        XCTAssertEqual(mapaGlideBaseline(durationMs: 0, animationsEnabled: true, reduceMotion: false), 0)
        XCTAssertEqual(mapaGlideProgress(elapsed: 0, baseline: 0.2), 0)
        XCTAssertGreaterThan(mapaGlideProgress(elapsed: 0.2, baseline: 0.2), 0.98)
        XCTAssertEqual(mapaGlideProgress(elapsed: 0, baseline: 0), 1)
    }

    func testDropTargetZonesInMiniature() {
        let cards = [(id: "1", frame: CGRect(x: 0, y: 0, width: 300, height: 220)),
                     (id: "2", frame: CGRect(x: 320, y: 0, width: 300, height: 220))]
        let tiles = [(id: UInt32(10), cardId: "2", frame: CGRect(x: 340, y: 60, width: 260, height: 140))]
        // Card background: plain move.
        XCTAssertEqual(mapaDropTarget(at: CGPoint(x: 330, y: 20), cardFrames: cards, tileFrames: tiles),
                       MapaDropTarget(cardId: "2", tileId: nil, zone: nil))
        // Tile edges/center/top map to intent zones.
        XCTAssertEqual(mapaDropTarget(at: CGPoint(x: 350, y: 130), cardFrames: cards, tileFrames: tiles)?.zone, .left)
        XCTAssertEqual(mapaDropTarget(at: CGPoint(x: 590, y: 130), cardFrames: cards, tileFrames: tiles)?.zone, .right)
        XCTAssertEqual(mapaDropTarget(at: CGPoint(x: 470, y: 130), cardFrames: cards, tileFrames: tiles)?.zone, .middle)
        XCTAssertEqual(mapaDropTarget(at: CGPoint(x: 470, y: 65), cardFrames: cards, tileFrames: tiles)?.zone, .tab)
        XCTAssertEqual(mapaDropTarget(at: CGPoint(x: 470, y: 95), cardFrames: cards, tileFrames: tiles)?.zone, .top)
        XCTAssertEqual(mapaDropTarget(at: CGPoint(x: 470, y: 190), cardFrames: cards, tileFrames: tiles)?.zone, .bottom)
        XCTAssertNil(mapaDropTarget(at: CGPoint(x: 900, y: 900), cardFrames: cards, tileFrames: tiles))
        // Zone preview frame stays inside the tile.
        let zoneFrame = mapaIntentZoneFrame(.left, in: tiles[0].frame)
        XCTAssertNotNil(zoneFrame)
        XCTAssertTrue(tiles[0].frame.contains(zoneFrame!))
    }

    func testReorderTargetAndUndoStack() {
        let cards = [(id: "1", frame: CGRect(x: 0, y: 0, width: 300, height: 220)),
                     (id: "2", frame: CGRect(x: 320, y: 0, width: 300, height: 220)),
                     (id: "3", frame: CGRect(x: 640, y: 0, width: 300, height: 220))]
        XCTAssertEqual(mapaReorderTarget(at: CGPoint(x: 400, y: 100), cardFrames: cards, draggingId: "1")?.targetId, "2")
        XCTAssertEqual(mapaReorderTarget(at: CGPoint(x: 400, y: 100), cardFrames: cards, draggingId: "1")?.placeAfter, false)
        XCTAssertEqual(mapaReorderTarget(at: CGPoint(x: 600, y: 100), cardFrames: cards, draggingId: "1")?.placeAfter, true)
        XCTAssertEqual(mapaReorderTarget(at: CGPoint(x: 500, y: 400), cardFrames: cards, draggingId: "1")?.targetId, "3")
        XCTAssertEqual(mapaReorderTarget(at: CGPoint(x: 500, y: 400), cardFrames: cards, draggingId: "1")?.placeAfter, true)
        XCTAssertNil(mapaReorderTarget(at: CGPoint(x: 100, y: 100), cardFrames: cards, draggingId: "1"))

        var stack = MapaUndoStack<Int>(capacity: 3)
        XCTAssertTrue(stack.isEmpty)
        [1, 2, 3, 4].forEach { stack.push($0) }
        XCTAssertEqual(stack.entries, [2, 3, 4], "oldest entries fall off at capacity")
        XCTAssertEqual(stack.pop(), 4)
        XCTAssertEqual(stack.last, 3)
        stack.clear()
        XCTAssertNil(stack.pop())
    }

    func testDropOnNewWorkspaceGhostCardResolves() {
        let cards = [(id: "1", frame: CGRect(x: 0, y: 0, width: 300, height: 220)),
                     (id: "2", frame: CGRect(x: 320, y: 0, width: 300, height: 220))]
        let tiles = [(id: UInt32(10), cardId: "2", frame: CGRect(x: 340, y: 60, width: 260, height: 140))]
        let ghost = CGRect(x: 0, y: 240, width: 300, height: 120)
        // On "+": create-and-move, whatever tile geometry says.
        XCTAssertEqual(mapaWindowDropDestination(at: CGPoint(x: 150, y: 300),
                                                 cardFrames: cards, tileFrames: tiles,
                                                 newWorkspaceFrame: ghost),
                       .newWorkspace)
        // On a card: the existing intent-zone resolution, unchanged.
        XCTAssertEqual(mapaWindowDropDestination(at: CGPoint(x: 470, y: 130),
                                                 cardFrames: cards, tileFrames: tiles,
                                                 newWorkspaceFrame: ghost),
                       .workspace(MapaDropTarget(cardId: "2", tileId: 10, zone: .middle)))
        XCTAssertEqual(mapaWindowDropDestination(at: CGPoint(x: 330, y: 20),
                                                 cardFrames: cards, tileFrames: tiles,
                                                 newWorkspaceFrame: ghost),
                       .workspace(MapaDropTarget(cardId: "2", tileId: nil, zone: nil)))
        // Nowhere, and no ghost while filtering: no destination.
        XCTAssertNil(mapaWindowDropDestination(at: CGPoint(x: 900, y: 900),
                                               cardFrames: cards, tileFrames: tiles,
                                               newWorkspaceFrame: ghost))
        XCTAssertNil(mapaWindowDropDestination(at: CGPoint(x: 150, y: 300),
                                               cardFrames: cards, tileFrames: tiles,
                                               newWorkspaceFrame: nil))
    }

    func testOptionArrowPastLastCardCreatesWorkspace() {
        // 7 cards, 3 columns: rows [0,1,2] [3,4,5] [6]
        XCTAssertTrue(mapaOptionArrowCreatesWorkspace(current: 6, dx: 1, dy: 0, count: 7, columns: 3))
        XCTAssertFalse(mapaOptionArrowCreatesWorkspace(current: 2, dx: 1, dy: 0, count: 7, columns: 3),
                       "row end is not the last card")
        XCTAssertFalse(mapaOptionArrowCreatesWorkspace(current: 5, dx: 1, dy: 0, count: 7, columns: 3))
        XCTAssertTrue(mapaOptionArrowCreatesWorkspace(current: 6, dx: 0, dy: 1, count: 7, columns: 3))
        XCTAssertTrue(mapaOptionArrowCreatesWorkspace(current: 4, dx: 0, dy: 1, count: 7, columns: 3),
                      "last row, nothing below")
        XCTAssertFalse(mapaOptionArrowCreatesWorkspace(current: 3, dx: 0, dy: 1, count: 7, columns: 3),
                       "card 6 is below card 3")
        XCTAssertFalse(mapaOptionArrowCreatesWorkspace(current: 6, dx: -1, dy: 0, count: 7, columns: 3))
        XCTAssertFalse(mapaOptionArrowCreatesWorkspace(current: 6, dx: 0, dy: -1, count: 7, columns: 3))
        XCTAssertFalse(mapaOptionArrowCreatesWorkspace(current: 0, dx: 1, dy: 0, count: 0, columns: 3))
        XCTAssertTrue(mapaOptionArrowCreatesWorkspace(current: 0, dx: 1, dy: 0, count: 1, columns: 3))
    }

    func testTileTextLayoutScalesWithRectangle() {
        // Roomy tile: two lines, badges allowed.
        let roomy = mapaTileTextLayout(frameSize: CGSize(width: 280, height: 160), hasBadges: true)
        XCTAssertEqual(roomy.titleLines, 2)
        XCTAssertTrue(roomy.showsBadges)
        XCTAssertEqual(roomy.iconSize, 24)
        // Half-height tile (two stacked windows): still two lines, no badges.
        let half = mapaTileTextLayout(frameSize: CGSize(width: 280, height: 81), hasBadges: true)
        XCTAssertEqual(half.titleLines, 2)
        XCTAssertFalse(half.showsBadges)
        // Short tile: one line.
        let short = mapaTileTextLayout(frameSize: CGSize(width: 200, height: 60), hasBadges: true)
        XCTAssertEqual(short.titleLines, 1)
        XCTAssertFalse(short.showsBadges)
        // Small tiles are icon-only, by width or by height.
        XCTAssertEqual(mapaTileTextLayout(frameSize: CGSize(width: 40, height: 160), hasBadges: false).titleLines, 0)
        XCTAssertEqual(mapaTileTextLayout(frameSize: CGSize(width: 280, height: 36), hasBadges: false).titleLines, 0)
        XCTAssertEqual(mapaTileTextLayout(frameSize: CGSize(width: 24, height: 20), hasBadges: false).maxTitleCharacters, 0)
        // Character budget grows with width.
        let narrow = mapaTileTextLayout(frameSize: CGSize(width: 100, height: 100), hasBadges: false)
        XCTAssertLessThan(narrow.maxTitleCharacters, roomy.maxTitleCharacters)
    }

    func testTileTitleTruncatesInTheMiddleToBudget() {
        let layout = mapaTileTextLayout(frameSize: CGSize(width: 120, height: 100), hasBadges: false)
        let long = "750-CustomerComplaints_V2 - SAP Analytics Cloud - a very long story title indeed"
        let shown = mapaTruncatedTileTitle(long, layout: layout)
        XCTAssertNotNil(shown)
        XCTAssertLessThanOrEqual(shown!.count, layout.maxTitleCharacters)
        XCTAssertTrue(shown!.contains("\u{2026}"))
        XCTAssertTrue(shown!.hasPrefix("750-Customer"))
        XCTAssertTrue(shown!.hasSuffix("indeed"), "tail survives: same-prefix titles stay distinguishable")
        // Short titles pass through untouched; whitespace collapses.
        XCTAssertEqual(mapaTruncatedTileTitle("Inbox", layout: layout), "Inbox")
        XCTAssertEqual(mapaTruncatedTileTitle("a\n  b\tc", layout: layout), "a b c")
        // Icon-only tiles show nothing, whatever the title.
        let tiny = mapaTileTextLayout(frameSize: CGSize(width: 40, height: 40), hasBadges: false)
        XCTAssertNil(mapaTruncatedTileTitle(long, layout: tiny))
        // Filter still matches the full title, not the truncated fragment.
        let cards = [card("1", "Leclerc", tiles: [tile(1, "Helium", long)])]
        XCTAssertEqual(mapaFilterCards(cards, query: "indeed").map(\.id), ["1"])
    }

    func testMonitorAssignmentDecisionAndDirection() {
        XCTAssertEqual(mapaMonitorAssignmentDecision(currentKey: "0,0", targetKey: "0,0", monitorCount: 1),
                       .singleDisplay)
        XCTAssertEqual(mapaMonitorAssignmentDecision(currentKey: "0,0", targetKey: "1920,0", monitorCount: 1),
                       .singleDisplay, "one display: graceful no-op, never a move")
        XCTAssertEqual(mapaMonitorAssignmentDecision(currentKey: "0,0", targetKey: "0,0", monitorCount: 2),
                       .alreadyThere)
        XCTAssertEqual(mapaMonitorAssignmentDecision(currentKey: "0,0", targetKey: "1920,0", monitorCount: 2),
                       .assign)

        let left = MapaMonitorInfo(key: "0,0", name: "Built-in",
                                   frame: CGRect(x: 0, y: 0, width: 1512, height: 982), isMain: true)
        let right = MapaMonitorInfo(key: "1512,0", name: "External",
                                    frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440), isMain: false)
        let above = MapaMonitorInfo(key: "0,-982", name: "Above",
                                    frame: CGRect(x: 0, y: -982, width: 1512, height: 982), isMain: false)
        let monitors = [left, right, above]
        XCTAssertEqual(mapaMonitorInDirection(from: "0,0", dx: 1, dy: 0, monitors: monitors)?.key, "1512,0")
        XCTAssertEqual(mapaMonitorInDirection(from: "1512,0", dx: -1, dy: 0, monitors: monitors)?.key, "0,0")
        XCTAssertEqual(mapaMonitorInDirection(from: "0,0", dx: 0, dy: -1, monitors: monitors)?.key, "0,-982")
        XCTAssertNil(mapaMonitorInDirection(from: "0,0", dx: -1, dy: 0, monitors: monitors), "no wrap at the edge")
        XCTAssertNil(mapaMonitorInDirection(from: "0,0", dx: 0, dy: 1, monitors: monitors))
        XCTAssertNil(mapaMonitorInDirection(from: "0,0", dx: 1, dy: 0, monitors: [left]), "single display")
        XCTAssertNil(mapaMonitorInDirection(from: "gone", dx: 1, dy: 0, monitors: monitors))
    }

    func testTopContentInsetClearsNotchAndMenuBar() {
        // Notched MacBook: visible frame starts below the notch-height
        // menu bar. External display: menu bar only. Auto-hidden: zero.
        XCTAssertEqual(mapaTopContentInset(monitorTop: 0, visibleTop: 38), 38)
        XCTAssertEqual(mapaTopContentInset(monitorTop: 0, visibleTop: 25), 25)
        XCTAssertEqual(mapaTopContentInset(monitorTop: 0, visibleTop: 0), 0)
        XCTAssertEqual(mapaTopContentInset(monitorTop: 100, visibleTop: 90), 0, "never negative")
        // Menu bar auto-hidden: visible frame starts at the top, but the
        // reveal strip is still reserved so it cannot land on the header.
        XCTAssertEqual(mapaTopContentInset(monitorTop: 0, visibleTop: 0, menuBarHeight: 28), 28)
        // Notch taller than the menu bar: the visible frame wins.
        XCTAssertEqual(mapaTopContentInset(monitorTop: 0, visibleTop: 38, menuBarHeight: 28), 38)
        // Scaled resolution (points, not pixels): same arithmetic.
        XCTAssertEqual(mapaTopContentInset(monitorTop: 0, visibleTop: 19, menuBarHeight: 14), 19)
    }

}

/// Drop-on-"+" creation, move and session undo against the live tree.
@MainActor
final class MapaNewWorkspaceTest: WorkspaceTestCase {
    private func makeSource() -> (workspace: Workspace, sibling: Window, moved: Window) {
        let source = Workspace.get(byName: "mapa-source")
        source.assignProject(workspaceProjectDefaultId)
        source.seedMonitorIfNeeded(mainMonitor)
        let sibling = TestWindow.new(id: 7101, parent: source.rootTilingContainer)
        let moved = TestWindow.new(id: 7102, parent: source.rootTilingContainer)
        _ = source.focusWorkspace()
        return (source, sibling, moved)
    }

    func testMoveToNewWorkspaceCreatesMovesAndUndoRestores() throws {
        let (source, sibling, moved) = makeSource()
        let move = try XCTUnwrap(mapaMoveWindowToNewWorkspace(sourceWindow: moved, tabCount: 1))

        let created = try XCTUnwrap(Workspace.existing(byName: move.workspaceName))
        XCTAssertFalse(created === source)
        XCTAssertEqual(moved.nodeWorkspace?.name, move.workspaceName)
        XCTAssertEqual(sibling.nodeWorkspace?.name, source.name, "only the dragged window moves")
        XCTAssertEqual(created.projectId, source.projectId)
        XCTAssertEqual(created.workspaceMonitor.name, source.workspaceMonitor.name,
                       "new space inherits the dragged window's monitor")

        XCTAssertTrue(move.undoEntry.undo())
        XCTAssertEqual(moved.nodeWorkspace?.name, source.name, "undo returns the window")
        XCTAssertNil(Workspace.existing(byName: move.workspaceName),
                     "undo removes the created workspace once empty")
        XCTAssertEqual(sibling.nodeWorkspace?.name, source.name)
    }

    func testUndoKeepsCreatedWorkspaceWhenAnotherWindowJoined() throws {
        let (source, _, moved) = makeSource()
        let move = try XCTUnwrap(mapaMoveWindowToNewWorkspace(sourceWindow: moved, tabCount: 1))
        let created = try XCTUnwrap(Workspace.existing(byName: move.workspaceName))
        let joined = TestWindow.new(id: 7103, parent: created.rootTilingContainer)

        XCTAssertTrue(move.undoEntry.undo())
        XCTAssertEqual(moved.nodeWorkspace?.name, source.name)
        XCTAssertNotNil(Workspace.existing(byName: move.workspaceName),
                        "a workspace that gained other windows is not evicted by undo")
        XCTAssertEqual(joined.nodeWorkspace?.name, move.workspaceName)
    }
}


/// Explicit show-on-display against the live tree, two displays.
@MainActor
final class MapaMonitorAssignmentTest: WorkspaceTestCase {
    private func twoDisplays() -> (main: TestMonitor, external: TestMonitor) {
        let main = TestMonitor(monitorAppKitNsScreenScreensId: 1, name: "Built-in",
                               rect: Rect(topLeftX: 0, topLeftY: 0, width: 1512, height: 982),
                               visibleRect: Rect(topLeftX: 0, topLeftY: 38, width: 1512, height: 944),
                               isMain: true)
        let external = TestMonitor(monitorAppKitNsScreenScreensId: 2, name: "External",
                                   rect: Rect(topLeftX: 1512, topLeftY: 0, width: 2560, height: 1440),
                                   visibleRect: Rect(topLeftX: 1512, topLeftY: 25, width: 2560, height: 1415),
                                   isMain: false)
        setMonitorsForTests([main, external])
        return (main, external)
    }

    func testShowVisibleWorkspaceOnExternalAndUndo() throws {
        let (main, external) = twoDisplays()
        let mine = Workspace.get(byName: "mapa-mine")
        let other = Workspace.get(byName: "mapa-other")
        XCTAssertTrue(main.setActiveWorkspace(mine))
        XCTAssertTrue(external.setActiveWorkspace(other))
        XCTAssertTrue(mine.focusWorkspace())

        guard case .assigned(let entry) = mapaShowWorkspaceOnMonitor(mine, target: external) else {
            return XCTFail("explicit choice shows the workspace on the external display")
        }
        XCTAssertTrue(external.activeWorkspace === mine)
        XCTAssertTrue(main.activeWorkspace !== mine, "source display keeps a workspace")
        XCTAssertFalse(other.isVisible, "displaced workspace becomes an ordinary hidden space")

        XCTAssertTrue(entry.undo())
        XCTAssertTrue(main.activeWorkspace === mine, "undo returns it to its display")
        XCTAssertTrue(external.activeWorkspace === other, "undo shows the displaced workspace again")
    }

    func testShowHiddenWorkspaceOnExternalAndUndoHidesAgain() throws {
        let (main, external) = twoDisplays()
        let shown = Workspace.get(byName: "mapa-shown")
        let hidden = Workspace.get(byName: "mapa-hidden")
        let other = Workspace.get(byName: "mapa-other2")
        XCTAssertTrue(main.setActiveWorkspace(shown))
        XCTAssertTrue(external.setActiveWorkspace(other))
        hidden.seedMonitorIfNeeded(main)
        XCTAssertFalse(hidden.isVisible)

        guard case .assigned(let entry) = mapaShowWorkspaceOnMonitor(hidden, target: external) else {
            return XCTFail("hidden workspace can be chosen for the external display")
        }
        XCTAssertTrue(external.activeWorkspace === hidden)
        XCTAssertTrue(main.activeWorkspace === shown, "main display is untouched")

        XCTAssertTrue(entry.undo())
        XCTAssertFalse(hidden.isVisible, "undo hides it again")
        XCTAssertTrue(external.activeWorkspace === other)
        XCTAssertEqual(hidden.preferredMonitorPoint, main.rect.topLeftCorner)
    }

    func testAlreadyThereAndForceAssignedAreRefusedWithoutChanges() {
        let (main, external) = twoDisplays()
        let mine = Workspace.get(byName: "mapa-mine2")
        XCTAssertTrue(external.setActiveWorkspace(mine))
        guard case .alreadyThere = mapaShowWorkspaceOnMonitor(mine, target: external) else {
            return XCTFail("already showing there is a no-op")
        }
        XCTAssertTrue(external.activeWorkspace === mine)

        config.workspaceToMonitorForceAssignment["mapa-forced"] = [.sequenceNumber(2)]
        let forced = Workspace.get(byName: "mapa-forced")
        XCTAssertTrue(external.setActiveWorkspace(forced))
        guard case .refusedForceAssigned = mapaShowWorkspaceOnMonitor(forced, target: main) else {
            return XCTFail("force-assigned workspace refuses other displays")
        }
        XCTAssertTrue(external.activeWorkspace === forced, "refusal changes nothing")
    }
}

/// Cmd-Tab and friends: the Mapa must get out of the system switcher's
/// way instead of staying fullscreen on top of the app switched to.
@MainActor
final class MapaSystemExitTest: WorkspaceTestCase {
    func testSystemExitKeyClassification() {
        // Cmd-Tab / Cmd-Shift-Tab, Cmd-`, Cmd-H, Ctrl+arrows, F3.
        XCTAssertTrue(mapaSystemExitKey(keyCode: 48, modifierFlags: [.command], character: "\t"))
        XCTAssertTrue(mapaSystemExitKey(keyCode: 48, modifierFlags: [.command, .shift], character: "\t"))
        XCTAssertTrue(mapaSystemExitKey(keyCode: 50, modifierFlags: [.command], character: "`"))
        XCTAssertTrue(mapaSystemExitKey(keyCode: 4, modifierFlags: [.command], character: "h"))
        XCTAssertTrue(mapaSystemExitKey(keyCode: 4, modifierFlags: [.command, .option], character: "h"))
        XCTAssertTrue(mapaSystemExitKey(keyCode: 126, modifierFlags: [.control], character: nil))
        XCTAssertTrue(mapaSystemExitKey(keyCode: 99, modifierFlags: [], character: nil))
        // Mapa's own keys stay: bare Tab cycles windows, arrows select,
        // Cmd+R renames, Option+arrows reorganize, alt-cmd-tab is a
        // workspace binding, not the system switcher.
        XCTAssertFalse(mapaSystemExitKey(keyCode: 48, modifierFlags: [], character: "\t"))
        XCTAssertFalse(mapaSystemExitKey(keyCode: 48, modifierFlags: [.shift], character: "\t"))
        XCTAssertFalse(mapaSystemExitKey(keyCode: 48, modifierFlags: [.command, .option], character: "\t"))
        XCTAssertFalse(mapaSystemExitKey(keyCode: 124, modifierFlags: [], character: nil))
        XCTAssertFalse(mapaSystemExitKey(keyCode: 124, modifierFlags: [.option], character: nil))
        XCTAssertFalse(mapaSystemExitKey(keyCode: 15, modifierFlags: [.command], character: "r"))
        XCTAssertFalse(mapaSystemExitKey(keyCode: 4, modifierFlags: [], character: "h"))
    }

    func testExternalActivationClosesMapaButOwnActivationDoesNot() async {
        let mapa = MapaPanel(loadCards: { [] }, nativePresentation: false)
        await mapa.show()
        XCTAssertTrue(mapa.isMapaActive)
        // show() activates AbacaMux itself; that must not self-close.
        mapa.handleExternalActivation(pid: NSRunningApplication.current.processIdentifier)
        XCTAssertTrue(mapa.isMapaActive)
        mapa.handleExternalActivation(pid: nil)
        XCTAssertTrue(mapa.isMapaActive)
        // Cmd-Tab landing on another app closes it, no focus restore.
        mapa.handleExternalActivation(pid: NSRunningApplication.current.processIdentifier + 1)
        XCTAssertFalse(mapa.isMapaActive)
        // Reopening still works after an external close.
        await mapa.show()
        XCTAssertTrue(mapa.isMapaActive)
        mapa.dismissForExternalActivation()
        XCTAssertFalse(mapa.isMapaActive)
    }

    func testCmdTabKeyEventClosesMapa() async throws {
        let mapa = MapaPanel(loadCards: { [] }, nativePresentation: false)
        await mapa.show()
        XCTAssertTrue(mapa.isMapaActive)
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command],
            timestamp: 0, windowNumber: mapa.windowNumber, context: nil,
            characters: "\t", charactersIgnoringModifiers: "\t",
            isARepeat: false, keyCode: 48))
        mapa.sendEvent(event)
        XCTAssertFalse(mapa.isMapaActive, "Cmd-Tab closes the Mapa and falls through to macOS")
    }
}

/// Mac conventions inside the Mapa: Cmd+, opens Settings, Cmd+W closes.
@MainActor
final class MapaMacConventionTest: WorkspaceTestCase {
    func testSettingsAndCloseKeyClassification() {
        XCTAssertTrue(mapaSettingsKey(keyCode: 43, modifierFlags: [.command], character: ","))
        XCTAssertFalse(mapaSettingsKey(keyCode: 43, modifierFlags: [], character: ","),
                       "plain comma still types into the filter")
        XCTAssertFalse(mapaSettingsKey(keyCode: 43, modifierFlags: [.shift], character: "<"))
        XCTAssertFalse(mapaSettingsKey(keyCode: 43, modifierFlags: [.command, .shift], character: "<"))
        XCTAssertTrue(mapaCloseKey(keyCode: 13, modifierFlags: [.command], character: "w"))
        XCTAssertFalse(mapaCloseKey(keyCode: 13, modifierFlags: [], character: "w"),
                       "plain w still types into the filter")
        XCTAssertFalse(mapaCloseKey(keyCode: 13, modifierFlags: [.command, .option], character: "w"))
    }

    func testCmdCommaClosesMapaAndOpensSettings() async throws {
        let mapa = MapaPanel(loadCards: { [] }, nativePresentation: false)
        var opened = 0
        mapa.openSettings = { opened += 1 }
        await mapa.show()
        XCTAssertTrue(mapa.isMapaActive)
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command],
            timestamp: 0, windowNumber: mapa.windowNumber, context: nil,
            characters: ",", charactersIgnoringModifiers: ",",
            isARepeat: false, keyCode: 43))
        mapa.sendEvent(event)
        XCTAssertFalse(mapa.isMapaActive)
        XCTAssertEqual(opened, 1)
    }

    func testCmdWClosesMapa() async throws {
        let mapa = MapaPanel(loadCards: { [] }, nativePresentation: false)
        await mapa.show()
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command],
            timestamp: 0, windowNumber: mapa.windowNumber, context: nil,
            characters: "w", charactersIgnoringModifiers: "w",
            isARepeat: false, keyCode: 13))
        mapa.sendEvent(event)
        XCTAssertFalse(mapa.isMapaActive)
    }
}
