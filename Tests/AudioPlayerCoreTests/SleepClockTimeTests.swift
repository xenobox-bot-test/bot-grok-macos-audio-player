import XCTest
@testable import AudioPlayerCore

final class SleepClockTimeTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(day: Int = 26, hour: Int, minute: Int, second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    func testParseAcceptsTwentyFourHourTimes() {
        XCTAssertEqual(SleepClockTimeInput.parse("23:30"), .valid(SleepClockTime(hour: 23, minute: 30)))
        XCTAssertEqual(SleepClockTimeInput.parse(" 7:05 "), .valid(SleepClockTime(hour: 7, minute: 5)))
        XCTAssertEqual(SleepClockTimeInput.parse("00:00"), .valid(SleepClockTime(hour: 0, minute: 0)))
        XCTAssertEqual(SleepClockTimeInput.parse("0:15"), .valid(SleepClockTime(hour: 0, minute: 15)))
    }

    func testParseConvertsTwelveHourTimesWithMeridiem() {
        XCTAssertEqual(SleepClockTimeInput.parse("11:30 PM"), .valid(SleepClockTime(hour: 23, minute: 30)))
        XCTAssertEqual(SleepClockTimeInput.parse("11:30pm"), .valid(SleepClockTime(hour: 23, minute: 30)))
        XCTAssertEqual(SleepClockTimeInput.parse("12:00 AM"), .valid(SleepClockTime(hour: 0, minute: 0)))
        XCTAssertEqual(SleepClockTimeInput.parse("12:15 pm"), .valid(SleepClockTime(hour: 12, minute: 15)))
        XCTAssertEqual(SleepClockTimeInput.parse("6:45 AM"), .valid(SleepClockTime(hour: 6, minute: 45)))
    }

    func testParseRejectsEmptyAndMalformedTimes() {
        XCTAssertEqual(SleepClockTimeInput.parse(""), .invalid(SleepClockTimeInput.emptyMessage))
        XCTAssertEqual(SleepClockTimeInput.parse("   "), .invalid(SleepClockTimeInput.emptyMessage))
        XCTAssertEqual(SleepClockTimeInput.parse("later"), .invalid(SleepClockTimeInput.invalidMessage))
        XCTAssertEqual(SleepClockTimeInput.parse("2330"), .invalid(SleepClockTimeInput.invalidMessage))
        XCTAssertEqual(SleepClockTimeInput.parse("23:3"), .invalid(SleepClockTimeInput.invalidMessage))
        XCTAssertEqual(SleepClockTimeInput.parse("23:30:00"), .invalid(SleepClockTimeInput.invalidMessage))
        XCTAssertEqual(SleepClockTimeInput.parse("-1:30"), .invalid(SleepClockTimeInput.invalidMessage))
    }

    func testParseRejectsOutOfRangeHoursAndMinutes() {
        XCTAssertEqual(SleepClockTimeInput.parse("24:00"), .invalid(SleepClockTimeInput.invalidMessage))
        XCTAssertEqual(SleepClockTimeInput.parse("23:60"), .invalid(SleepClockTimeInput.invalidMessage))
        XCTAssertEqual(SleepClockTimeInput.parse("0:30 PM"), .invalid(SleepClockTimeInput.invalidMessage))
        XCTAssertEqual(SleepClockTimeInput.parse("13:00 AM"), .invalid(SleepClockTimeInput.invalidMessage))
    }

    func testClockTimeLabelUsesTwoDigitTwentyFourHourClock() {
        XCTAssertEqual(SleepClockTime(hour: 7, minute: 5).label, "07:05")
        XCTAssertEqual(SleepClockTime(hour: 23, minute: 30).label, "23:30")
    }

    func testSecondsUntilLaterTimeToday() {
        let now = date(hour: 22, minute: 0)
        let seconds = SleepClockTimeInput.secondsUntilNextOccurrence(of: SleepClockTime(hour: 23, minute: 30), after: now, calendar: calendar)
        XCTAssertEqual(seconds ?? -1, 90 * 60, accuracy: 0.001)
        XCTAssertFalse(SleepClockTimeInput.stopsTomorrow(SleepClockTime(hour: 23, minute: 30), after: now, calendar: calendar))
    }

    func testSecondsUntilTimeAlreadyPassedRollsToTomorrow() {
        let now = date(hour: 23, minute: 45)
        let time = SleepClockTime(hour: 23, minute: 30)
        let seconds = SleepClockTimeInput.secondsUntilNextOccurrence(of: time, after: now, calendar: calendar)
        XCTAssertEqual(seconds ?? -1, 23 * 3600 + 45 * 60, accuracy: 0.001)
        XCTAssertTrue(SleepClockTimeInput.stopsTomorrow(time, after: now, calendar: calendar))
        XCTAssertEqual(SleepClockTimeInput.nextOccurrence(of: time, after: now, calendar: calendar), date(day: 27, hour: 23, minute: 30))
    }

    func testSecondsUntilCurrentMinuteRollsToTomorrowInsteadOfStoppingNow() {
        let now = date(hour: 23, minute: 30)
        let seconds = SleepClockTimeInput.secondsUntilNextOccurrence(of: SleepClockTime(hour: 23, minute: 30), after: now, calendar: calendar)
        XCTAssertEqual(seconds ?? -1, 24 * 3600, accuracy: 0.001)
    }

    func testSecondsUntilKeepsPartialMinuteBeforeTarget() {
        let now = date(hour: 23, minute: 29, second: 30)
        let seconds = SleepClockTimeInput.secondsUntilNextOccurrence(of: SleepClockTime(hour: 23, minute: 30), after: now, calendar: calendar)
        XCTAssertEqual(seconds ?? -1, 30, accuracy: 0.001)
    }

    func testClockSleepTimerCountsDownAndExpires() {
        var timer = SleepTimer()
        timer.startAtClockTime(SleepClockTime(hour: 23, minute: 30), remaining: 10, stopsTomorrow: false)
        XCTAssertTrue(timer.isActive)
        XCTAssertEqual(timer.mode, .clockTime)
        XCTAssertEqual(timer.clockTime, SleepClockTime(hour: 23, minute: 30))
        XCTAssertFalse(timer.clockTimeIsTomorrow)
        XCTAssertFalse(timer.advance(by: 4))
        XCTAssertEqual(timer.remaining, 6, accuracy: 0.001)
        XCTAssertTrue(timer.advance(by: 6))
        XCTAssertEqual(timer.state, .expired)
    }

    func testClockSleepTimerIgnoresTrackFinish() {
        var timer = SleepTimer()
        timer.startAtClockTime(SleepClockTime(hour: 1, minute: 0), remaining: 120, stopsTomorrow: true)
        XCTAssertTrue(timer.clockTimeIsTomorrow)
        XCTAssertFalse(timer.trackDidFinish())
        XCTAssertFalse(timer.chapterDidEnd())
        XCTAssertFalse(timer.queueDidEnd())
        XCTAssertTrue(timer.isActive)
    }

    func testExtendingClockSleepTimerTurnsItIntoCountdown() {
        var timer = SleepTimer()
        timer.startAtClockTime(SleepClockTime(hour: 23, minute: 30), remaining: 60, stopsTomorrow: false)
        XCTAssertTrue(timer.extend(by: 300))
        XCTAssertEqual(timer.mode, .countdown)
        XCTAssertNil(timer.clockTime)
        XCTAssertEqual(timer.remaining, 360, accuracy: 0.001)
    }

    func testStartingAnotherSleepModeClearsClockTime() {
        var timer = SleepTimer()
        timer.startAtClockTime(SleepClockTime(hour: 23, minute: 30), remaining: 60, stopsTomorrow: true)
        timer.start(minutes: 15)
        XCTAssertEqual(timer.mode, .countdown)
        XCTAssertNil(timer.clockTime)
        XCTAssertFalse(timer.clockTimeIsTomorrow)
        timer.startAtClockTime(SleepClockTime(hour: 23, minute: 30), remaining: 60, stopsTomorrow: true)
        timer.startAtEndOfTrack()
        XCTAssertNil(timer.clockTime)
        timer.startAtClockTime(SleepClockTime(hour: 23, minute: 30), remaining: 60, stopsTomorrow: true)
        timer.cancel()
        XCTAssertNil(timer.clockTime)
        XCTAssertFalse(timer.isActive)
    }

    func testInvalidClockSleepDurationCancelsTimer() {
        var timer = SleepTimer()
        timer.start(minutes: 15)
        timer.startAtClockTime(SleepClockTime(hour: 23, minute: 30), remaining: 0, stopsTomorrow: false)
        XCTAssertFalse(timer.isActive)
        XCTAssertNil(timer.clockTime)
    }
}
