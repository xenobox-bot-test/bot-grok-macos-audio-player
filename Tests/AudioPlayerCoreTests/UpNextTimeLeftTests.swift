import XCTest
@testable import AudioPlayerCore

final class UpNextTimeLeftTests: XCTestCase {
    private func make(
        duration: TimeInterval = 1800,
        position: TimeInterval = 0,
        hasCurrent: Bool = true,
        upcoming: [TimeInterval] = [],
        rate: Float = 1
    ) -> UpNextTimeLeft {
        UpNextTimeLeft(
            currentTrackDuration: duration,
            currentTrackPosition: position,
            hasCurrentTrack: hasCurrent,
            upcomingDurations: upcoming,
            rate: rate
        )
    }

    func testCurrentTrackRemainingIsDurationMinusPosition() {
        let timeLeft = make(duration: 1800, position: 600)
        XCTAssertEqual(timeLeft.currentTrackRemaining, 1200)
        XCTAssertEqual(timeLeft.mediaSeconds, 1200)
    }

    func testUpcomingDurationsAreAddedToTheCurrentTrackRemainder() {
        let timeLeft = make(duration: 1800, position: 600, upcoming: [900, 300])
        XCTAssertEqual(timeLeft.upcomingMediaSeconds, 1200)
        XCTAssertEqual(timeLeft.upcomingTrackCount, 2)
        XCTAssertEqual(timeLeft.mediaSeconds, 2400)
    }

    func testWithoutACurrentTrackOnlyUpcomingDurationsCount() {
        let timeLeft = make(duration: 1800, position: 100, hasCurrent: false, upcoming: [600])
        XCTAssertEqual(timeLeft.currentTrackRemaining, 0)
        XCTAssertEqual(timeLeft.mediaSeconds, 600)
    }

    func testPositionPastTheEndLeavesNothingInTheCurrentTrack() {
        XCTAssertEqual(make(duration: 600, position: 900).currentTrackRemaining, 0)
    }

    func testInvalidDurationsAndPositionsCountAsZero() {
        let timeLeft = make(duration: .nan, position: -30, upcoming: [.infinity, -5, 120])
        XCTAssertEqual(timeLeft.currentTrackRemaining, 0)
        XCTAssertEqual(timeLeft.upcomingMediaSeconds, 120)
    }

    func testFasterPlaybackShortensListeningTime() {
        let timeLeft = make(duration: 3600, upcoming: [3600], rate: 2)
        XCTAssertEqual(timeLeft.mediaSeconds, 7200)
        XCTAssertEqual(timeLeft.listeningSeconds, 3600)
        XCTAssertTrue(timeLeft.adjustsForRate)
    }

    func testSlowerPlaybackLengthensListeningTime() {
        let timeLeft = make(duration: 1800, rate: 0.5)
        XCTAssertEqual(timeLeft.listeningSeconds, 3600)
    }

    func testRateOutsideTheSupportedRangeIsClamped() {
        XCTAssertEqual(make(rate: 8).rate, PlaybackRate.maximum)
        XCTAssertEqual(make(rate: 0.1).rate, PlaybackRate.minimum)
        XCTAssertEqual(make(rate: .nan).rate, 1)
    }

    func testNormalRateDoesNotMentionSpeed() {
        let timeLeft = make(duration: 1800, upcoming: [600])
        XCTAssertFalse(timeLeft.adjustsForRate)
        XCTAssertEqual(timeLeft.summarySuffix, "40 min left")
    }

    func testSummarySuffixShowsListeningTimeAtTheCurrentSpeed() {
        XCTAssertEqual(make(duration: 3600, upcoming: [3600], rate: 2).summarySuffix, "1 hr left at 2.0x")
        XCTAssertEqual(make(duration: 1800, rate: 1.5).summarySuffix, "20 min left at 1.5x")
    }

    func testSummarySuffixIsAbsentWhenNothingIsLeftToPlay() {
        XCTAssertNil(make(duration: 600, position: 600).summarySuffix)
        XCTAssertNil(make(hasCurrent: false).summarySuffix)
        XCTAssertNil(make(duration: 600, position: 600).detailText)
    }

    func testDurationTextUsesHoursMinutesAndSeconds() {
        XCTAssertEqual(UpNextTimeLeft.durationText(45), "45 sec")
        XCTAssertEqual(UpNextTimeLeft.durationText(600), "10 min")
        XCTAssertEqual(UpNextTimeLeft.durationText(750), "12 min 30 sec")
        XCTAssertEqual(UpNextTimeLeft.durationText(7200), "2 hr")
        XCTAssertEqual(UpNextTimeLeft.durationText(7200 + 15 * 60), "2 hr 15 min")
        XCTAssertEqual(UpNextTimeLeft.durationText(0), "0 sec")
    }

    func testDurationTextRoundsPartialSecondsUp() {
        XCTAssertEqual(UpNextTimeLeft.durationText(0.2), "1 sec")
        XCTAssertEqual(UpNextTimeLeft.durationText(59.5), "1 min")
    }

    func testDetailTextBreaksDownCurrentUpcomingAndSpeed() {
        let timeLeft = make(duration: 1800, position: 600, upcoming: [900, 300], rate: 2)
        XCTAssertEqual(
            timeLeft.detailText,
            "20 min left in the current track, 20 min in 2 upcoming tracks, about 20 min of listening at 2.0x"
        )
    }

    func testDetailTextUsesSingularForOneUpcomingTrack() {
        XCTAssertEqual(make(duration: 0, upcoming: [300]).detailText, "5 min in 1 upcoming track")
    }
}
