import XCTest
@testable import AudioPlayerCore

final class WakeUpAlarmTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(day: Int, hour: Int, minute: Int, second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    func testDefaultsAreWeekdayMorningAlarmWithFadeAndSnooze() {
        let settings = WakeUpAlarmSettings.standard
        XCTAssertFalse(settings.isEnabled)
        XCTAssertEqual(settings.minutesFromMidnight, 420)
        XCTAssertEqual(settings.activeWeekdays, [.monday, .tuesday, .wednesday, .thursday, .friday])
        XCTAssertEqual(settings.source, .currentTrack)
        XCTAssertEqual(settings.fadeInSeconds, 30)
        XCTAssertEqual(settings.snoozeMinutes, 9)
        XCTAssertEqual(settings.graceMinutes, 15)
    }

    func testInitializerNormalizesOutOfRangeValues() {
        let settings = WakeUpAlarmSettings(
            minutesFromMidnight: -30,
            activeWeekdays: [.friday, .monday, .friday],
            fadeInSeconds: 500,
            snoozeMinutes: 0,
            graceMinutes: 0
        )
        XCTAssertEqual(settings.minutesFromMidnight, 1410)
        XCTAssertEqual(settings.activeWeekdays, [.monday, .friday])
        XCTAssertEqual(settings.fadeInSeconds, 120)
        XCTAssertEqual(settings.snoozeMinutes, 1)
        XCTAssertEqual(settings.graceMinutes, 1)
        XCTAssertEqual(WakeUpAlarmSettings(activeWeekdays: []).activeWeekdays, WakeUpAlarmWeekday.allCases)
    }

    func testDecodingPartialJSONUsesDefaultsAndDropsSnoozeOccurrenceWithoutSnooze() throws {
        let json = Data(#"{"isEnabled": true, "snoozeOccurrenceID": "2026-12-28"}"#.utf8)
        let settings = try JSONDecoder().decode(WakeUpAlarmSettings.self, from: json)
        XCTAssertTrue(settings.isEnabled)
        XCTAssertEqual(settings.minutesFromMidnight, 420)
        XCTAssertNil(settings.snoozeOccurrenceID)
    }

    func testDecember2026WeekdaysMatchCalendar() {
        XCTAssertEqual(calendar.component(.weekday, from: date(day: 26, hour: 0, minute: 0)), WakeUpAlarmWeekday.saturday.rawValue)
        XCTAssertEqual(calendar.component(.weekday, from: date(day: 28, hour: 0, minute: 0)), WakeUpAlarmWeekday.monday.rawValue)
    }

    func testNextOccurrenceSkipsInactiveWeekendDays() {
        let settings = WakeUpAlarmSettings(isEnabled: true)
        let next = WakeUpAlarmScheduler.nextOccurrence(after: date(day: 26, hour: 12, minute: 0), settings: settings, calendar: calendar)
        XCTAssertEqual(next?.date, date(day: 28, hour: 7, minute: 0))
        XCTAssertEqual(next?.id, "2026-12-28")
    }

    func testNextOccurrenceIsNilWhenAlarmIsOff() {
        XCTAssertNil(WakeUpAlarmScheduler.nextOccurrence(after: date(day: 28, hour: 6, minute: 0), settings: .standard, calendar: calendar))
    }

    func testNextOccurrenceLaterSameDayWhenAlarmTimeHasNotPassed() {
        let settings = WakeUpAlarmSettings(isEnabled: true)
        let next = WakeUpAlarmScheduler.nextOccurrence(after: date(day: 28, hour: 6, minute: 30), settings: settings, calendar: calendar)
        XCTAssertEqual(next?.date, date(day: 28, hour: 7, minute: 0))
    }

    func testDecisionRingsInsideGraceWindowOnlyOncePerDay() {
        var settings = WakeUpAlarmSettings(isEnabled: true)
        XCTAssertEqual(
            WakeUpAlarmScheduler.decision(settings: settings, isRinging: false, at: date(day: 28, hour: 7, minute: 5), calendar: calendar),
            .ring(occurrenceID: "2026-12-28", isSnoozeReturn: false)
        )
        settings.lastHandledOccurrenceID = "2026-12-28"
        XCTAssertEqual(
            WakeUpAlarmScheduler.decision(settings: settings, isRinging: false, at: date(day: 28, hour: 7, minute: 6), calendar: calendar),
            .idle
        )
    }

    func testDecisionIsIdleBeforeAlarmTimeAndOnInactiveDays() {
        let settings = WakeUpAlarmSettings(isEnabled: true)
        XCTAssertEqual(WakeUpAlarmScheduler.decision(settings: settings, isRinging: false, at: date(day: 28, hour: 6, minute: 59), calendar: calendar), .idle)
        XCTAssertEqual(WakeUpAlarmScheduler.decision(settings: settings, isRinging: false, at: date(day: 27, hour: 7, minute: 1), calendar: calendar), .idle)
        XCTAssertEqual(WakeUpAlarmScheduler.decision(settings: settings, isRinging: true, at: date(day: 28, hour: 7, minute: 1), calendar: calendar), .idle)
    }

    func testDecisionReportsMissedAlarmAfterGraceWindow() {
        let settings = WakeUpAlarmSettings(isEnabled: true, graceMinutes: 15)
        XCTAssertEqual(
            WakeUpAlarmScheduler.decision(settings: settings, isRinging: false, at: date(day: 28, hour: 7, minute: 15), calendar: calendar),
            .ring(occurrenceID: "2026-12-28", isSnoozeReturn: false)
        )
        XCTAssertEqual(
            WakeUpAlarmScheduler.decision(settings: settings, isRinging: false, at: date(day: 28, hour: 7, minute: 16), calendar: calendar),
            .missed(occurrenceID: "2026-12-28")
        )
    }

    func testSnoozeReturnRingsWhenSnoozeEndsEvenOnInactiveDay() {
        var settings = WakeUpAlarmSettings(isEnabled: true, activeWeekdays: [.monday])
        settings.snoozedUntil = date(day: 27, hour: 8, minute: 0)
        settings.snoozeOccurrenceID = "2026-12-27"
        XCTAssertEqual(WakeUpAlarmScheduler.decision(settings: settings, isRinging: false, at: date(day: 27, hour: 7, minute: 59), calendar: calendar), .idle)
        XCTAssertEqual(
            WakeUpAlarmScheduler.decision(settings: settings, isRinging: false, at: date(day: 27, hour: 8, minute: 0), calendar: calendar),
            .ring(occurrenceID: "2026-12-27", isSnoozeReturn: true)
        )
    }

    func testFadeInVolumeRampsLinearlyFromQuietStartToTarget() {
        XCTAssertEqual(WakeUpAlarmScheduler.fadeInVolume(elapsed: 0, fadeInSeconds: 30, targetVolume: 0.85), 0.05, accuracy: 0.0001)
        XCTAssertEqual(WakeUpAlarmScheduler.fadeInVolume(elapsed: 15, fadeInSeconds: 30, targetVolume: 0.85), 0.45, accuracy: 0.0001)
        XCTAssertEqual(WakeUpAlarmScheduler.fadeInVolume(elapsed: 45, fadeInSeconds: 30, targetVolume: 0.85), 0.85, accuracy: 0.0001)
        XCTAssertEqual(WakeUpAlarmScheduler.fadeInVolume(elapsed: 0, fadeInSeconds: 0, targetVolume: 0.6), 0.6, accuracy: 0.0001)
        XCTAssertEqual(WakeUpAlarmScheduler.fadeInVolume(elapsed: 0, fadeInSeconds: 30, targetVolume: 0.02), 0.02, accuracy: 0.0001)
    }

    func testWeekdaySummaryNamesCommonPatterns() {
        XCTAssertEqual(WakeUpAlarmScheduler.weekdaySummary(for: .standard), "Weekdays")
        XCTAssertEqual(WakeUpAlarmScheduler.weekdaySummary(for: WakeUpAlarmSettings(activeWeekdays: WakeUpAlarmWeekday.allCases)), "Every day")
        XCTAssertEqual(WakeUpAlarmScheduler.weekdaySummary(for: WakeUpAlarmSettings(activeWeekdays: [.sunday, .saturday])), "Weekends")
        XCTAssertEqual(WakeUpAlarmScheduler.weekdaySummary(for: WakeUpAlarmSettings(activeWeekdays: [.tuesday, .thursday])), "Tue Thu")
        XCTAssertEqual(WakeUpAlarmScheduler.formatMinutes(7 * 60 + 5), "07:05")
    }

    func testFileStoreRoundTripsAndBacksUpCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("wake-up-alarm.json")
        let store = FileWakeUpAlarmStore(fileURL: fileURL)

        XCTAssertEqual(store.loadWakeUpAlarmSettingsWithRecovery(), WakeUpAlarmStoreLoadResult(settings: .standard))

        let chosen = UUID()
        var settings = WakeUpAlarmSettings(isEnabled: true, minutesFromMidnight: 6 * 60 + 45, source: .chosenTrack, chosenTrackID: chosen)
        settings.snoozedUntil = date(day: 28, hour: 7, minute: 9)
        settings.snoozeOccurrenceID = "2026-12-28"
        store.saveWakeUpAlarmSettings(settings)
        XCTAssertEqual(store.loadWakeUpAlarmSettingsWithRecovery().settings, settings)

        try Data("{ not json".utf8).write(to: fileURL)
        let recovered = store.loadWakeUpAlarmSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Wake-up alarm settings were corrupted and backed up to wake-up-alarm.json.corrupt.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: fileURL).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }
}
