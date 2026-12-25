import XCTest
@testable import AudioPlayerCore

final class TrackTimeDisplayTests: XCTestCase {
    func testModesCycleFromLengthToRemainingToRemainingAtSpeedAndBack() {
        XCTAssertEqual(TrackTimeDisplayMode.duration.next, .remaining)
        XCTAssertEqual(TrackTimeDisplayMode.remaining.next, .remainingAtCurrentSpeed)
        XCTAssertEqual(TrackTimeDisplayMode.remainingAtCurrentSpeed.next, .duration)
    }

    func testUnknownStoredModeFallsBackToTrackLength() {
        XCTAssertEqual(TrackTimeDisplayMode.stored("countdown"), .duration)
        XCTAssertEqual(TrackTimeDisplayMode.stored("remaining"), .remaining)
        XCTAssertEqual(TrackTimeDisplayMode.stored("remainingAtCurrentSpeed"), .remainingAtCurrentSpeed)
    }

    func testTrackLengthModeShowsTheFullDuration() {
        XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: .duration, currentTime: 120, duration: 300, rate: 2), 300)
    }

    func testRemainingModeCountsDownFromTheCurrentPosition() {
        XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: .remaining, currentTime: 120, duration: 300, rate: 2), 180)
    }

    func testRemainingAtSpeedDividesTheRemainingTimeByThePlaybackSpeed() {
        XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: .remainingAtCurrentSpeed, currentTime: 120, duration: 300, rate: 2), 90)
        XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: .remainingAtCurrentSpeed, currentTime: 0, duration: 300, rate: 0.5), 600)
    }

    func testRemainingAtSpeedTreatsAnInvalidSpeedAsNormalSpeed() {
        XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: .remainingAtCurrentSpeed, currentTime: 100, duration: 300, rate: 0), 200)
        XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: .remainingAtCurrentSpeed, currentTime: 100, duration: 300, rate: .nan), 200)
    }

    func testRemainingNeverGoesBelowZeroWhenThePositionPassesTheEnd() {
        XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: .remaining, currentTime: 400, duration: 300, rate: 1), 0)
        XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: .remaining, currentTime: -20, duration: 300, rate: 1), 300)
        XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: .remaining, currentTime: .nan, duration: 300, rate: 1), 300)
    }

    func testNothingLoadedShowsZeroInEveryMode() {
        for mode in TrackTimeDisplayMode.allCases {
            XCTAssertEqual(TrackTimeDisplay.displayedTime(mode: mode, currentTime: 0, duration: 0, rate: 1), 0)
            XCTAssertFalse(TrackTimeDisplay.showsMinusSign(mode: mode, duration: 0))
        }
    }

    func testOnlyRemainingModesShowAMinusSign() {
        XCTAssertFalse(TrackTimeDisplay.showsMinusSign(mode: .duration, duration: 300))
        XCTAssertTrue(TrackTimeDisplay.showsMinusSign(mode: .remaining, duration: 300))
        XCTAssertTrue(TrackTimeDisplay.showsMinusSign(mode: .remainingAtCurrentSpeed, duration: 300))
    }

    func testScrubbingMovesThePositionUsedForTheRemainingTime() {
        XCTAssertEqual(TrackTimeDisplay.position(forScrubProgress: 0.5, currentTime: 10, duration: 300), 150)
        XCTAssertEqual(TrackTimeDisplay.position(forScrubProgress: 1.4, currentTime: 10, duration: 300), 300)
        XCTAssertEqual(TrackTimeDisplay.position(forScrubProgress: nil, currentTime: 10, duration: 300), 10)
        XCTAssertEqual(TrackTimeDisplay.position(forScrubProgress: .nan, currentTime: 10, duration: 300), 10)
    }
}
