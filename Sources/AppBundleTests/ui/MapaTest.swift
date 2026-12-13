@testable import AppBundle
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
        XCTAssertEqual(defaults.config.mapa.gesture, .off)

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

        config.workspaceSidebar.enabled = true
        XCTAssertTrue(mapaWarnings(config).contains { $0.contains("[workspace-sidebar] is legacy") })

        config = Config()
        config.workspaceSwipe.enabled = true
        config.workspaceSwipe.axis = .vertical
        config.mapa.gesture = .vertical
        XCTAssertTrue(mapaWarnings(config).contains { $0.contains("collides") })

        config.workspaceSwipe.axis = .horizontal
        XCTAssertTrue(mapaWarnings(config).contains { $0.contains("not active yet") })
        XCTAssertFalse(mapaWarnings(config).contains { $0.contains("collides") })

        config = Config()
        config.mapa.hoverTrigger = true
        XCTAssertTrue(mapaWarnings(config).contains { $0.contains("hover-trigger") })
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

    func testSidebarPanelsNeverShow() {
        WorkspaceSidebarPanel.refreshAll()
        XCTAssertTrue(WorkspaceSidebarPanel.visiblePanels.isEmpty)
    }
}
