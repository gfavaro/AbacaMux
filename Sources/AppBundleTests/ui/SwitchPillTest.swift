@testable import AppBundle
import Common
import Foundation
import XCTest

@MainActor
final class SwitchPillTest: XCTestCase {
    func testOriginMappingShowsOnlyConfirmedSwitchOrigins() {
        XCTAssertEqual(switchPillOrigin(for: .hotkeyBinding), .keyboard)
        XCTAssertEqual(switchPillOrigin(for: .socketServer(parseCommand("workspace 2").cmdOrDie.args)), .cli)
        XCTAssertEqual(switchPillOrigin(for: .globalObserver("workspaceSwipe")), .gesture)
        XCTAssertEqual(
            switchPillOrigin(for: .globalObserver(NSWorkspace.didActivateApplicationNotification.rawValue)),
            .externalActivation)
        // Mapa, Tray menu and HoverBar all run as menuBarButton: suppressed.
        XCTAssertEqual(switchPillOrigin(for: .menuBarButton), .tray)
        XCTAssertFalse(switchPillOrigin(for: .menuBarButton).showsPill)
        XCTAssertFalse(SwitchPillOrigin.mapa.showsPill)
        XCTAssertFalse(SwitchPillOrigin.hoverBar.showsPill)
        // Window open/close and focus-within arrive as AX/focus events.
        XCTAssertEqual(switchPillOrigin(for: .ax(kAXUIElementDestroyedNotification as String)), .other)
        XCTAssertEqual(switchPillOrigin(for: .onFocusChanged), .other)
        XCTAssertEqual(switchPillOrigin(for: .startup), .other)
        XCTAssertTrue(SwitchPillOrigin.moveWorkspaceToMonitor.showsPill)
    }

    func testDiffOnlyConfirmedPerMonitorSwitch() {
        let a = WorkspaceId("a"), b = WorkspaceId("b"), c = WorkspaceId("c")
        let before = SwitchPillSnapshot(activeByMonitorKey: ["0,0": a, "1920,0": b])
        // Repeat-current / focus-within: no diff, no pill.
        XCTAssertEqual(before.changedMonitorKeys(to: before), [])
        // One display switched.
        let after = SwitchPillSnapshot(activeByMonitorKey: ["0,0": c, "1920,0": b])
        XCTAssertEqual(before.changedMonitorKeys(to: after), ["0,0"])
        // A display appearing is topology, not a switch.
        let appeared = SwitchPillSnapshot(activeByMonitorKey: ["0,0": a, "1920,0": b, "3840,0": c])
        XCTAssertEqual(before.changedMonitorKeys(to: appeared), [])
    }

    func testTargetMonitorPrefersFocusedAmongChanged() {
        XCTAssertEqual(switchPillTargetMonitorKey(changed: ["0,0", "1920,0"], focusedMonitorKey: "1920,0"), "1920,0")
        XCTAssertEqual(switchPillTargetMonitorKey(changed: ["0,0", "1920,0"], focusedMonitorKey: "3840,0"), "0,0")
        XCTAssertNil(switchPillTargetMonitorKey(changed: [], focusedMonitorKey: "0,0"))
    }

    func testOverflowWindowsToNineCentredOnCurrent() {
        func cells(current: Int, count: Int = 14) -> [SwitchPillCell] {
            (0 ..< count).map {
                SwitchPillCell(id: "\($0)", displayName: "\($0)", appBundleIds: [],
                               isCurrent: $0 == current, isEmptyPersistent: false)
            }
        }
        XCTAssertEqual(switchPillWindowedCells(cells(current: 7)).map(\.id),
                       ["3", "4", "5", "6", "7", "8", "9", "10", "11"])
        XCTAssertEqual(switchPillWindowedCells(cells(current: 0)).map(\.id),
                       ["0", "1", "2", "3", "4", "5", "6", "7", "8"])
        XCTAssertEqual(switchPillWindowedCells(cells(current: 13)).map(\.id),
                       ["5", "6", "7", "8", "9", "10", "11", "12", "13"])
        XCTAssertEqual(switchPillWindowedCells(cells(current: 2, count: 5)).count, 5)
    }

    func testFrameAnchorsInsideVisibleFrame() {
        // Visible frame already excludes Dock (bottom) and notch/menu bar (top).
        let visible = CGRect(x: 0, y: 80, width: 1512, height: 900)
        let size = CGSize(width: 420, height: 64)
        let bottom = switchPillFrame(visibleFrame: visible, size: size, position: .bottom)
        XCTAssertEqual(bottom.minY, 96)
        XCTAssertEqual(bottom.midX, visible.midX)
        let top = switchPillFrame(visibleFrame: visible, size: size, position: .top)
        XCTAssertEqual(top.maxY, visible.maxY - 16)
        // Oversized pill clamps to the visible width minus margins.
        let wide = switchPillFrame(visibleFrame: visible, size: CGSize(width: 4000, height: 64), position: .bottom)
        XCTAssertEqual(wide.width, visible.width - 32)
        XCTAssertGreaterThanOrEqual(wide.minX, visible.minX)
    }

    func testTimingMatchesSpec() {
        XCTAssertEqual(SwitchPillTiming.fadeIn, 0.14)
        XCTAssertEqual(SwitchPillTiming.hold, 0.9)
        XCTAssertEqual(SwitchPillTiming.fadeOut, 0.22)
    }

    func testScrubOffsetFollowsFingersAndRetreats() {
        // Next workspace: fingers travel left, pill follows left.
        XCTAssertEqual(SwitchPillScrub.offset(progress: 0, isNext: true), 0)
        XCTAssertEqual(SwitchPillScrub.offset(progress: 0.5, isNext: true),
                       -SwitchPillScrub.maxOffset / 2)
        XCTAssertEqual(SwitchPillScrub.offset(progress: 1, isNext: true),
                       -SwitchPillScrub.maxOffset)
        // Previous workspace: fingers travel right.
        XCTAssertEqual(SwitchPillScrub.offset(progress: 1, isNext: false),
                       SwitchPillScrub.maxOffset)
        // Out-of-range progress clamps, so swiping back past the start
        // rests at zero instead of overshooting.
        XCTAssertEqual(SwitchPillScrub.offset(progress: -0.4, isNext: true), 0)
        XCTAssertEqual(SwitchPillScrub.offset(progress: 1.4, isNext: false),
                       SwitchPillScrub.maxOffset)
        XCTAssertLessThan(SwitchPillScrub.alpha(progress: 0.1),
                          SwitchPillScrub.alpha(progress: 0.9))
        XCTAssertEqual(SwitchPillScrub.alpha(progress: 1), 1)
    }

    func testScrubIsLabsHorizontalAndPillGated() {
        XCTAssertTrue(SwitchPillScrub.isEnabled(labsSwipeScrub: true, axis: .horizontal, pillMode: .icons))
        XCTAssertFalse(SwitchPillScrub.isEnabled(labsSwipeScrub: false, axis: .horizontal, pillMode: .icons),
                       "Off by default: no preview without the Labs toggle")
        XCTAssertFalse(SwitchPillScrub.isEnabled(labsSwipeScrub: true, axis: .vertical, pillMode: .icons))
        XCTAssertFalse(SwitchPillScrub.isEnabled(labsSwipeScrub: true, axis: .horizontal, pillMode: .off))
    }

    func testScrubConfigDefaultsOffAndParses() {
        let (defaults, defaultErrors) = parseConfig("")
        XCTAssertEqual(defaultErrors, [])
        XCTAssertFalse(defaults.labs.swipeScrub)
        let (parsed, errors) = parseConfig("[labs]\nswipe-scrub = true\n")
        XCTAssertEqual(errors, [])
        XCTAssertTrue(parsed.labs.swipeScrub)
        XCTAssertFalse(parseConfig("[labs]\nswipe-scrub = 'yes'\n").errors.isEmpty)
    }

    func testConfigKeysParseAndRejectBadValues() {
        let (parsed, errors) = parseConfig("switch-pill = 'off'\nswitch-pill-position = 'top'\n")
        XCTAssertEqual(errors, [])
        XCTAssertEqual(parsed.switchPill, .off)
        XCTAssertEqual(parsed.switchPillPosition, .top)
        let (defaults, defaultErrors) = parseConfig("")
        XCTAssertEqual(defaultErrors, [])
        XCTAssertEqual(defaults.switchPill, .icons)
        XCTAssertEqual(defaults.switchPillPosition, .bottom)
        XCTAssertFalse(parseConfig("switch-pill = 'titles'\n").errors.isEmpty)
        XCTAssertFalse(parseConfig("switch-pill-position = 'left'\n").errors.isEmpty)
    }

    func testPillSizeConfigParsesAndDefaultsToMedium() {
        let (defaults, defaultErrors) = parseConfig("")
        XCTAssertEqual(defaultErrors, [])
        XCTAssertEqual(defaults.switchPillSize, .medium)
        for (raw, expected) in [("small", SwitchPillSize.small), ("medium", .medium), ("large", .large)] {
            let (parsed, errors) = parseConfig("switch-pill-size = '\(raw)'\n")
            XCTAssertEqual(errors, [])
            XCTAssertEqual(parsed.switchPillSize, expected)
        }
        XCTAssertFalse(parseConfig("switch-pill-size = 'huge'\n").errors.isEmpty)
    }

    func testMediumMetricsAreTheOriginalGeometryExactly() {
        let medium = SwitchPillSize.medium.metrics
        XCTAssertEqual(medium.cellSpacing, 4)
        XCTAssertEqual(medium.horizontalPadding, 12)
        XCTAssertEqual(medium.verticalPadding, 8)
        XCTAssertEqual(medium.cornerRadius, 22)
        XCTAssertEqual(medium.currentIconSize, 22)
        XCTAssertEqual(medium.otherIconSize, 16)
        XCTAssertEqual(medium.currentEmptySymbolSize, 18)
        XCTAssertEqual(medium.otherEmptySymbolSize, 14)
        XCTAssertEqual(medium.nameFontSize, 13)
        XCTAssertEqual(medium.currentCellHorizontalPadding, 8)
        XCTAssertEqual(medium.otherCellHorizontalPadding, 4)
        XCTAssertEqual(medium.cellVerticalPadding, 4)
        XCTAssertEqual(medium.cellCornerRadius, 12)
        XCTAssertEqual(medium.markerWidth, 18)
        XCTAssertEqual(medium.markerHeight, 3)
    }

    func testSmallAndLargeScaleEveryDimensionProportionally() {
        let small = SwitchPillSize.small.metrics
        let medium = SwitchPillSize.medium.metrics
        let large = SwitchPillSize.large.metrics
        XCTAssertLessThan(small.currentIconSize, medium.currentIconSize)
        XCTAssertGreaterThan(large.currentIconSize, medium.currentIconSize)
        XCTAssertEqual(small.currentIconSize, medium.currentIconSize * 0.8, accuracy: 0.001)
        XCTAssertEqual(large.currentIconSize, medium.currentIconSize * 1.25, accuracy: 0.001)
        XCTAssertEqual(large.nameFontSize / medium.nameFontSize,
                       large.horizontalPadding / medium.horizontalPadding, accuracy: 0.001)
        XCTAssertEqual(small.markerWidth / medium.markerWidth,
                       small.cornerRadius / medium.cornerRadius, accuracy: 0.001)
    }

    func testEveryPillSizeAnchorsInsideTheVisibleFrame() {
        // Visible frame already excludes Dock (bottom) and notch/menu bar (top);
        // a taller large pill must still clear both at either anchor.
        let visible = CGRect(x: 0, y: 80, width: 1512, height: 900)
        for size in SwitchPillSize.allCases {
            let height = 64 * size.scale
            let fitting = CGSize(width: 420 * size.scale, height: height)
            let bottom = switchPillFrame(visibleFrame: visible, size: fitting, position: .bottom)
            XCTAssertEqual(bottom.minY, visible.minY + 16, "\(size)")
            XCTAssertEqual(bottom.height, height, "\(size)")
            XCTAssertEqual(bottom.midX, visible.midX, "\(size)")
            let top = switchPillFrame(visibleFrame: visible, size: fitting, position: .top)
            XCTAssertEqual(top.maxY, visible.maxY - 16, "\(size)")
            XCTAssertGreaterThanOrEqual(top.minY, visible.minY, "\(size)")
            XCTAssertTrue(visible.contains(bottom), "\(size)")
            XCTAssertTrue(visible.contains(top), "\(size)")
        }
    }
}
