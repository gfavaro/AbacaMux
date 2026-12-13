@testable import AppBundle
import XCTest

final class DesignTokensTest: XCTestCase {
    func testTypographyScaleIsStrictlyIncreasing() {
        let scale = [
            TypographyToken.caption,
            TypographyToken.footnote,
            TypographyToken.body,
            TypographyToken.headline,
            TypographyToken.title,
        ]
        XCTAssertEqual(scale, [10, 11, 12, 13, 15])
        XCTAssertEqual(scale, scale.sorted())
        XCTAssertEqual(Set(scale).count, scale.count)
    }

    func testSpacingScaleIsFourPointGridWithHalfStep() {
        let scale = [
            SpacingToken.xxs,
            SpacingToken.xs,
            SpacingToken.s,
            SpacingToken.m,
            SpacingToken.l,
            SpacingToken.xl,
            SpacingToken.xxl,
        ]
        XCTAssertEqual(scale, [2, 4, 8, 12, 16, 20, 24])
        for value in scale.dropFirst() {
            XCTAssertEqual(value.truncatingRemainder(dividingBy: 4), 0)
        }
    }

    func testSidebarFillLadderIsOrderedAndVisible() {
        // Resting < hover < active, with gaps wide enough to read at a glance.
        XCTAssertLessThan(GlassToken.fillFaint, 0.09)
        XCTAssertLessThan(0.09, GlassToken.fillActive)
        XCTAssertGreaterThanOrEqual(GlassToken.fillActive - 0.09, 0.05)
        XCTAssertGreaterThanOrEqual(GlassToken.strokeActive, 0.25)
    }
}
