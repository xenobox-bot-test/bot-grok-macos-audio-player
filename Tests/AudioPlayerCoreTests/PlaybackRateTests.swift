import XCTest
@testable import AudioPlayerCore

final class PlaybackRateTests: XCTestCase {
    func testValuesInsideRangeAreKept() {
        for value: Float in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0] {
            XCTAssertEqual(PlaybackRate(value).value, value)
        }
    }

    func testValuesBelowMinimumClampToHalf() {
        XCTAssertEqual(PlaybackRate(0.1).value, 0.5)
        XCTAssertEqual(PlaybackRate(0).value, 0.5)
        XCTAssertEqual(PlaybackRate(-3).value, 0.5)
        XCTAssertEqual(PlaybackRate(-.infinity).value, 0.5)
    }

    func testValuesAboveMaximumClampToDouble() {
        XCTAssertEqual(PlaybackRate(2.5).value, 2.0)
        XCTAssertEqual(PlaybackRate(100).value, 2.0)
        XCTAssertEqual(PlaybackRate(.infinity).value, 2.0)
    }

    func testNaNFallsBackToNormalSpeed() {
        XCTAssertEqual(PlaybackRate(.nan).value, 1.0)
    }

    func testComparisonFollowsValue() {
        XCTAssertLessThan(PlaybackRate(0.5), PlaybackRate(2.0))
        XCTAssertEqual(PlaybackRate.normal.value, 1.0)
    }
}
