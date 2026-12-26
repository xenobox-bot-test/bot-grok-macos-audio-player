import Foundation
import XCTest
@testable import AudioPlayerCore

final class QuietHoursScheduleTests: XCTestCase {
    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int, minute: Int) -> Date {
        let components = DateComponents(
            timeZone: TimeZone(secondsFromGMT: 0),
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute
        )
        return utcCalendar.date(from: components)!
    }

    func testOvernightWindowMatchesEveningAndNextMorningFromPreviousActiveWeekday() {
        let policy = QuietHoursPolicy(
            isEnabled: true,
            startMinutesFromMidnight: 23 * 60,
            endMinutesFromMidnight: 7 * 60,
            activeWeekdays: [.friday],
            autoSleepMinutes: 30,
            maxVolume: 0.4,
            maxRate: 1.0
        )
        let fridayNight = makeDate(year: 2026, month: 12, day: 25, hour: 23, minute: 30)
        let saturdayEarly = makeDate(year: 2026, month: 12, day: 26, hour: 6, minute: 15)
        let saturdayDay = makeDate(year: 2026, month: 12, day: 26, hour: 8, minute: 0)

        XCTAssertTrue(QuietHoursEvaluator.evaluate(policy: policy, at: fridayNight, calendar: utcCalendar).isActive)
        XCTAssertTrue(QuietHoursEvaluator.evaluate(policy: policy, at: saturdayEarly, calendar: utcCalendar).isActive)
        XCTAssertFalse(QuietHoursEvaluator.evaluate(policy: policy, at: saturdayDay, calendar: utcCalendar).isActive)
    }

    func testSameDayWindowAndSnoozeOverride() {
        let end = makeDate(year: 2026, month: 12, day: 26, hour: 15, minute: 0)
        var policy = QuietHoursPolicy(
            isEnabled: true,
            startMinutesFromMidnight: 13 * 60,
            endMinutesFromMidnight: 15 * 60,
            activeWeekdays: [.saturday]
        )
        let during = makeDate(year: 2026, month: 12, day: 26, hour: 14, minute: 0)
        XCTAssertTrue(QuietHoursEvaluator.evaluate(policy: policy, at: during, calendar: utcCalendar).isActive)

        policy.snoozedUntil = end
        XCTAssertEqual(
            QuietHoursEvaluator.evaluate(policy: policy, at: during, calendar: utcCalendar),
            .snoozed(until: end)
        )
    }

    func testRecommendGuardsClampsOnlyWhenAboveLimitsAndSleepInactive() {
        let policy = QuietHoursPolicy(
            isEnabled: true,
            startMinutesFromMidnight: 22 * 60,
            endMinutesFromMidnight: 6 * 60,
            activeWeekdays: QuietHoursWeekday.allCases,
            autoSleepMinutes: 25,
            maxVolume: 0.4,
            maxRate: 1.0
        )
        let night = makeDate(year: 2026, month: 12, day: 26, hour: 23, minute: 0)
        let rec = QuietHoursEvaluator.recommendGuards(
            policy: policy,
            at: night,
            currentVolume: 0.8,
            currentRate: 1.5,
            isSleepTimerActive: false,
            calendar: utcCalendar
        )
        XCTAssertEqual(rec.clampedVolume, 0.4)
        XCTAssertEqual(rec.clampedRate, 1.0)
        XCTAssertEqual(rec.sleepTimerMinutesToArm, 25)

        let noOp = QuietHoursEvaluator.recommendGuards(
            policy: policy,
            at: night,
            currentVolume: 0.3,
            currentRate: 1.0,
            isSleepTimerActive: true,
            calendar: utcCalendar
        )
        XCTAssertFalse(noOp.hasChanges)
    }

    func testValidationRejectsInvalidWindowAndBounds() {
        XCTAssertEqual(QuietHoursEvaluator.validateWindow(startMinutes: 600, endMinutes: 600), .identicalStartAndEnd)
        XCTAssertEqual(QuietHoursEvaluator.validateAutoSleepMinutes(3), .invalidAutoSleepMinutes)
        XCTAssertEqual(QuietHoursEvaluator.validateAutoSleepMinutes(300), .invalidAutoSleepMinutes)
        XCTAssertEqual(QuietHoursEvaluator.validateMaxVolume(0.05), .invalidMaxVolume)
        XCTAssertEqual(QuietHoursEvaluator.validateMaxRate(3.0), .invalidMaxRate)
    }

    func testFileStoreRoundTripsAndRecoversFromCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("quiet-hours.json")
        let store = FileQuietHoursStore(fileURL: fileURL)
        let policy = QuietHoursPolicy(
            isEnabled: true,
            startMinutesFromMidnight: 22 * 60 + 30,
            endMinutesFromMidnight: 6 * 60 + 30,
            activeWeekdays: [.monday, .tuesday, .wednesday],
            autoSleepMinutes: 45,
            maxVolume: 0.35,
            maxRate: 1.0
        )
        store.saveQuietHoursPolicy(policy)
        let loaded = store.loadQuietHoursPolicyWithRecovery()
        XCTAssertNil(loaded.recoveryWarning)
        XCTAssertEqual(loaded.policy, policy)

        try Data("corrupt-json!".utf8).write(to: fileURL)
        let recovered = store.loadQuietHoursPolicyWithRecovery()
        XCTAssertEqual(recovered.policy, .standard)
        XCTAssertNotNil(recovered.recoveryWarning)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: fileURL).path))
    }
}
