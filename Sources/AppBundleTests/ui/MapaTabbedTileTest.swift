@testable import AppBundle
import AppKit
import XCTest

/// A tabbed tile in the Mapa: every tab's identity on the tile (mini
/// strip segments, stacked cards), degrading by rectangle size, with
/// search, Tab cycling, Enter and VoiceOver reaching each member.
@MainActor
final class MapaTabbedTileTest: XCTestCase {
    func testTabbedTileExposesEveryTabMember() {
        let group = MapaWindowTile(
            id: 10, title: "ZapFast", appName: "ZapFast", icon: nil,
            unitFrame: CGRect(x: 0, y: 0, width: 1, height: 1),
            isFocused: false, isFloating: false, isMinimized: false, tabCount: 2,
            memberIds: [10, 11],
            memberTitles: ["ZapFast", "Chat | Valerie Carignan"],
            memberAppNames: ["ZapFast", "Teams"],
            memberIcons: [nil, nil],
            activeMemberId: 11)
        // The strip draws both tabs with their own identity, shown one lit.
        XCTAssertEqual(group.tabMembers.map(\.title), ["ZapFast", "Chat | Valerie Carignan"])
        XCTAssertEqual(group.tabMembers.map(\.appName), ["ZapFast", "Teams"])
        XCTAssertEqual(group.tabMembers.map(\.isActive), [false, true])
        // Enter/selection on the hidden member carries its app, not the rep's.
        XCTAssertEqual(group.asMember(11).appName, "Teams")
        XCTAssertEqual(group.asMember(11).title, "Chat | Valerie Carignan")
        // Search finds a member by its app name too.
        let card = MapaWorkspaceCard(id: "3", displayName: "3", monitorName: "",
                                     monitorKey: "0,0", isFocused: false,
                                     isVisible: true, tiles: [group])
        XCTAssertEqual(mapaFilterCards([card], query: "teams").map(\.id), ["3"])
        // VoiceOver names every tab, selected one marked.
        let label = mapaTileAccessibilityLabel(group)
        XCTAssertTrue(label.contains("2 tabs"), label)
        XCTAssertTrue(label.contains("Chat | Valerie Carignan (selected)"), label)
        XCTAssertTrue(label.contains("ZapFast: ZapFast"), label)
    }

    func testTabStripLayoutDegradesWithTileSize() {
        // Roomy single tile (Gabriel's Workspace 3): titled segments.
        let roomy = mapaTabStripLayout(frameSize: CGSize(width: 280, height: 160), tabCount: 2)
        XCTAssertEqual(roomy.mode, .titled)
        XCTAssertEqual(roomy.visibleCount, 2)
        XCTAssertEqual(roomy.overflowCount, 0)
        XCTAssertGreaterThanOrEqual(roomy.segmentWidth, 64)
        // Narrower / more tabs: icon segments, still every tab.
        let icons = mapaTabStripLayout(frameSize: CGSize(width: 160, height: 120), tabCount: 4)
        XCTAssertEqual(icons.mode, .icons)
        XCTAssertEqual(icons.visibleCount, 4)
        XCTAssertEqual(icons.overflowCount, 0)
        // Many tabs: icons collapse into a "+N" overflow segment.
        let overflow = mapaTabStripLayout(frameSize: CGSize(width: 160, height: 120), tabCount: 10)
        XCTAssertEqual(overflow.mode, .icons)
        XCTAssertGreaterThan(overflow.overflowCount, 0)
        XCTAssertEqual(overflow.visibleCount + overflow.overflowCount, 10)
        XCTAssertGreaterThanOrEqual(overflow.visibleCount, 1)
        // Small tiles and lone windows: no strip, badge/representative carry it.
        XCTAssertEqual(mapaTabStripLayout(frameSize: CGSize(width: 60, height: 120), tabCount: 2).mode, .hidden)
        XCTAssertEqual(mapaTabStripLayout(frameSize: CGSize(width: 280, height: 44), tabCount: 2).mode, .hidden)
        XCTAssertEqual(mapaTabStripLayout(frameSize: CGSize(width: 280, height: 160), tabCount: 1).mode, .hidden)
    }

    func testTabStripOverflowKeepsActiveTabVisible() {
        let members = (0..<8).map { index in
            MapaTabMember(id: UInt32(index), title: "Tab \(index)", appName: "App",
                          icon: nil, isActive: index == 7)
        }
        let layout = mapaTabStripLayout(frameSize: CGSize(width: 140, height: 120), tabCount: 8)
        let visible = mapaTabStripVisibleMembers(members, layout: layout)
        XCTAssertEqual(visible.count, layout.visibleCount)
        XCTAssertTrue(visible.contains(where: \.isActive), "the shown tab never hides in +N")
    }

}
