import XCTest
@testable import AudioPlayerCore

final class FinishTimeEstimateTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testTrackAtNormalSpeedTakesItsRemainingLength() {
        let track = FinishTimeTrack(duration: 3600, startPosition: 600, rate: 1)
        XCTAssertEqual(track.listeningSeconds, 3000, accuracy: 0.001)
    }

    func testDoubleSpeedHalvesListeningTime() {
        let track = FinishTimeTrack(duration: 3600, startPosition: 0, rate: 2)
        XCTAssertEqual(track.listeningSeconds, 1800, accuracy: 0.001)
    }

    func testOutroSkipEndsTheTrackAtTheOutroStart() {
        let track = FinishTimeTrack(duration: 3600, startPosition: 3000, rate: 1, outroSeconds: 120)
        XCTAssertEqual(track.listeningSeconds, 480, accuracy: 0.001)
    }

    func testPositionInsideOutroKeepsPlayingToTheFileEnd() {
        let track = FinishTimeTrack(duration: 3600, startPosition: 3500, rate: 1, outroSeconds: 120, keepsPositionInsideOutro: true)
        XCTAssertEqual(track.listeningSeconds, 100, accuracy: 0.001)
    }

    func testIntroSkipShortensATrackThatStartsAtTheBeginning() {
        let track = FinishTimeTrack(duration: 1800, startPosition: 0, rate: 1, introSeconds: 60)
        XCTAssertEqual(track.listeningSeconds, 1740, accuracy: 0.001)
    }

    func testIntroSkipDoesNotApplyWhenResumingPastTheBeginning() {
        let track = FinishTimeTrack(duration: 1800, startPosition: 30, rate: 1, introSeconds: 60)
        XCTAssertEqual(track.listeningSeconds, 1770, accuracy: 0.001)
    }

    func testInvalidDurationOrPositionCountsAsZero() {
        XCTAssertEqual(FinishTimeTrack(duration: .nan, rate: 1).listeningSeconds, 0)
        XCTAssertEqual(FinishTimeTrack(duration: 100, startPosition: 500, rate: 1).listeningSeconds, 0)
        XCTAssertEqual(FinishTimeTrack(duration: 100, startPosition: -20, rate: 1).listeningSeconds, 100, accuracy: 0.001)
    }

    func testQueueFinishAddsCurrentTrackAndUpcomingTracksAtTheirOwnSpeeds() {
        let estimate = FinishTimeEstimate(
            currentTrack: FinishTimeTrack(duration: 1800, startPosition: 0, rate: 1),
            upcomingTracks: [
                FinishTimeTrack(duration: 3600, rate: 2),
                FinishTimeTrack(duration: 600, rate: 1)
            ]
        )
        XCTAssertEqual(estimate.currentTrackListeningSeconds ?? -1, 1800, accuracy: 0.001)
        XCTAssertEqual(estimate.queueListeningSeconds, 4200, accuracy: 0.001)
        XCTAssertEqual(estimate.upcomingTrackCount, 2)
        XCTAssertTrue(estimate.showsQueueFinish)
    }

    func testNoUpcomingTracksHidesQueueFinish() {
        let estimate = FinishTimeEstimate(currentTrack: FinishTimeTrack(duration: 600, rate: 1), upcomingTracks: [])
        XCTAssertFalse(estimate.showsQueueFinish)
        XCTAssertNil(estimate.queueFinish(from: Date()))
    }

    func testRepeatOneIgnoresUpcomingTracksForQueueFinish() {
        let estimate = FinishTimeEstimate(
            currentTrack: FinishTimeTrack(duration: 600, rate: 1),
            upcomingTracks: [FinishTimeTrack(duration: 600, rate: 1)],
            repeatsCurrentTrack: true
        )
        XCTAssertFalse(estimate.showsQueueFinish)
        XCTAssertEqual(estimate.queueListeningSeconds, 600, accuracy: 0.001)
    }

    func testFinishedCurrentTrackStillShowsQueueFinishFromUpcomingTracks() {
        let estimate = FinishTimeEstimate(
            currentTrack: FinishTimeTrack(duration: 600, startPosition: 600, rate: 1),
            upcomingTracks: [FinishTimeTrack(duration: 300, rate: 1)]
        )
        XCTAssertNil(estimate.currentTrackListeningSeconds)
        XCTAssertEqual(estimate.queueListeningSeconds, 300, accuracy: 0.001)
        XCTAssertTrue(estimate.showsQueueFinish)
    }

    func testZeroLengthUpcomingTracksAreNotCounted() {
        let estimate = FinishTimeEstimate(
            currentTrack: FinishTimeTrack(duration: 600, rate: 1),
            upcomingTracks: [FinishTimeTrack(duration: 0, rate: 1)]
        )
        XCTAssertEqual(estimate.upcomingTrackCount, 0)
        XCTAssertFalse(estimate.showsQueueFinish)
    }

    func testFinishDatesAreOffsetFromNowByListeningSeconds() {
        let now = date(2026, 12, 25, 10, 0)
        let estimate = FinishTimeEstimate(
            currentTrack: FinishTimeTrack(duration: 1800, rate: 1),
            upcomingTracks: [FinishTimeTrack(duration: 900, rate: 1)]
        )
        XCTAssertEqual(estimate.currentTrackFinish(from: now), date(2026, 12, 25, 10, 30))
        XCTAssertEqual(estimate.queueFinish(from: now), date(2026, 12, 25, 10, 45))
    }

    func testClockTextOnTheSameDayShowsOnlyTheTime() {
        let text = FinishTimeFormatting.clockText(
            for: date(2026, 12, 25, 18, 42),
            relativeTo: date(2026, 12, 25, 17, 0),
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(text.replacingOccurrences(of: "\u{202F}", with: " "), "6:42 PM")
    }

    func testClockTextAfterMidnightSaysTomorrow() {
        let text = FinishTimeFormatting.clockText(
            for: date(2026, 12, 26, 0, 15),
            relativeTo: date(2026, 12, 25, 23, 30),
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        XCTAssertEqual(text.replacingOccurrences(of: "\u{202F}", with: " "), "12:15 AM tomorrow")
    }

    func testClockTextMoreThanOneDayLaterShowsTheWeekdayAndDate() {
        let text = FinishTimeFormatting.clockText(
            for: date(2026, 12, 27, 9, 5),
            relativeTo: date(2026, 12, 25, 23, 30),
            calendar: calendar,
            locale: Locale(identifier: "en_US")
        )
        let normalized = text.replacingOccurrences(of: "\u{202F}", with: " ")
        XCTAssertTrue(normalized.hasPrefix("9:05 AM "), normalized)
        XCTAssertTrue(normalized.contains("Sun"), normalized)
        XCTAssertTrue(normalized.contains("27"), normalized)
        XCTAssertFalse(normalized.contains("tomorrow"), normalized)
    }

    func testPausedPlaybackSaysTheFinishAssumesResuming() {
        XCTAssertEqual(FinishTimeFormatting.currentTrackText(clock: "6:42 PM", isPlaying: true), "Ends 6:42 PM")
        XCTAssertEqual(FinishTimeFormatting.currentTrackText(clock: "6:42 PM", isPlaying: false), "Ends 6:42 PM if resumed")
        XCTAssertEqual(FinishTimeFormatting.queueText(clock: "7:15 PM", isPlaying: true), "Queue ends 7:15 PM")
        XCTAssertEqual(FinishTimeFormatting.queueText(clock: "7:15 PM", isPlaying: false), "Queue ends 7:15 PM if resumed")
    }
}
