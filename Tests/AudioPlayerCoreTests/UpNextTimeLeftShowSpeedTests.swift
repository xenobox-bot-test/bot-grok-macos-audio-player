import XCTest
@testable import AudioPlayerCore

final class UpNextTimeLeftShowSpeedTests: XCTestCase {
    private func make(
        duration: TimeInterval = 1800,
        position: TimeInterval = 0,
        hasCurrent: Bool = true,
        upcoming: [TimeInterval] = [],
        rate: Float = 1,
        upcomingRates: [Float]? = nil
    ) -> UpNextTimeLeft {
        UpNextTimeLeft(
            currentTrackDuration: duration,
            currentTrackPosition: position,
            hasCurrentTrack: hasCurrent,
            upcomingDurations: upcoming,
            rate: rate,
            upcomingRates: upcomingRates
        )
    }

    func testUpcomingTracksUseTheirOwnShowSpeed() {
        let timeLeft = make(duration: 3600, upcoming: [3600], rate: 1, upcomingRates: [2])
        XCTAssertEqual(timeLeft.mediaSeconds, 7200)
        XCTAssertEqual(timeLeft.upcomingListeningSeconds, 1800)
        XCTAssertEqual(timeLeft.listeningSeconds, 5400)
    }

    func testCurrentTrackKeepsItsOwnSpeedWhileUpcomingTracksUseTheirs() {
        let timeLeft = make(duration: 3600, position: 1800, upcoming: [1800, 3600], rate: 2, upcomingRates: [1, 1.5])
        XCTAssertEqual(timeLeft.currentTrackListeningSeconds, 900)
        XCTAssertEqual(timeLeft.upcomingListeningSeconds, 1800 + 2400)
        XCTAssertEqual(timeLeft.listeningSeconds, 5100)
    }

    func testMissingUpcomingRatesFallBackToTheCurrentSpeed() {
        let timeLeft = make(duration: 3600, upcoming: [3600], rate: 2)
        XCTAssertEqual(timeLeft.listeningSeconds, 3600)
        XCTAssertFalse(timeLeft.usesShowSpeeds)
        XCTAssertEqual(make(duration: 3600, upcoming: [3600], rate: 2, upcomingRates: [2]).listeningSeconds, 3600)
    }

    func testMismatchedUpcomingRateCountFallsBackToTheCurrentSpeed() {
        let timeLeft = make(duration: 3600, upcoming: [3600, 3600], rate: 2, upcomingRates: [1])
        XCTAssertEqual(timeLeft.listeningSeconds, 3600)
    }

    func testUpcomingRatesOutsideTheSupportedRangeAreClamped() {
        let timeLeft = make(duration: 0, hasCurrent: false, upcoming: [3600, 1800], upcomingRates: [8, 0.1])
        XCTAssertEqual(timeLeft.upcomingListeningSeconds, 1800 + 3600)
    }

    func testDifferentSpeedsAreDescribedAsShowSpeeds() {
        let timeLeft = make(duration: 3600, upcoming: [3600], rate: 1, upcomingRates: [2])
        XCTAssertTrue(timeLeft.usesShowSpeeds)
        XCTAssertTrue(timeLeft.adjustsForRate)
        XCTAssertEqual(timeLeft.summarySuffix, "1 hr 30 min left at show speeds")
        XCTAssertEqual(
            timeLeft.detailText,
            "1 hr left in the current track, 1 hr in 1 upcoming track, about 1 hr 30 min of listening at each show's speed"
        )
    }

    func testSameShowSpeedOnEveryTrackKeepsTheSingleSpeedLabel() {
        let timeLeft = make(duration: 3600, upcoming: [3600], rate: 2, upcomingRates: [2, 2].prefix(1).map { $0 })
        XCTAssertFalse(timeLeft.usesShowSpeeds)
        XCTAssertEqual(timeLeft.summarySuffix, "1 hr left at 2.0x")
    }

    func testUpcomingTracksAtNormalSpeedAfterASpedUpCurrentTrackCountAsShowSpeeds() {
        let timeLeft = make(duration: 3600, upcoming: [3600], rate: 2, upcomingRates: [1])
        XCTAssertTrue(timeLeft.usesShowSpeeds)
        XCTAssertEqual(timeLeft.listeningSeconds, 1800 + 3600)
        XCTAssertEqual(timeLeft.summarySuffix, "1 hr 30 min left at show speeds")
    }

    func testZeroLengthUpcomingTracksDoNotMakeSpeedsLookMixed() {
        let timeLeft = make(duration: 3600, upcoming: [0], rate: 2, upcomingRates: [1])
        XCTAssertFalse(timeLeft.usesShowSpeeds)
        XCTAssertEqual(timeLeft.summarySuffix, "30 min left at 2.0x")
    }

    func testFinishedCurrentTrackDoesNotMakeSpeedsLookMixed() {
        let timeLeft = make(duration: 600, position: 600, upcoming: [3600], rate: 1, upcomingRates: [2])
        XCTAssertFalse(timeLeft.usesShowSpeeds)
        XCTAssertEqual(timeLeft.summarySuffix, "30 min left")
    }
}
