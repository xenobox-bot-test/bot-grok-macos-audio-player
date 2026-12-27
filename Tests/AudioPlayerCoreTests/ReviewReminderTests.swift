import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewReminderTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func date(_ day: Int = 15, _ hour: Int = 9, _ minute: Int = 0, month: Int = 1, year: Int = 2027) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func clip(_ title: String, duration: TimeInterval = 30) -> ReviewReplayClip {
        ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: UUID(), episodeTitle: "Episode \(title)", show: "Show", timestamp: 0),
            start: 0,
            end: duration
        )
    }

    private func replay(_ clips: [ReviewReplayClip]) -> ReviewReplayState {
        var value = ReviewReplayState()
        let playlist = ReviewReplayPlaylist(title: "Review", clips: clips, createdAt: date())
        value.playlists = [playlist]
        value.selectedID = playlist.id
        return value
    }

    private func enabled(_ change: (inout ReviewReminderPreferences) -> Void = { _ in }) throws -> ReviewReminderState {
        var preferences = ReviewReminderPreferences()
        preferences.enabled = true
        change(&preferences)
        var value = ReviewReminderState()
        try value.configure(preferences, at: date(15, 8), calendar: calendar)
        return value
    }

    private func check(
        _ reminder: inout ReviewReminderState,
        _ replay: ReviewReplayState,
        _ at: Date,
        playing: Bool = false,
        available: Bool = true
    ) {
        reminder.evaluate(replay: replay, at: at, calendar: calendar, isPlaying: playing) { _ in available }
    }

    private func summary(_ reminder: ReviewReminderState, _ replay: ReviewReplayState, _ at: Date) -> ReviewReminderSummary {
        reminder.summary(replay, at: at) { _ in true }
    }

    func testDisabledByDefaultAndTriggersOnceAtChosenTime() throws {
        let data = replay([clip("One", duration: 30), clip("Two", duration: 90)])
        var disabled = ReviewReminderState()
        check(&disabled, data, date(15, 12))
        XCTAssertNil(disabled.active)
        XCTAssertTrue(disabled.history.isEmpty)

        var reminder = try enabled {
            $0.hour = 10
            $0.minute = 30
        }
        check(&reminder, data, date(15, 10, 29))
        XCTAssertNil(reminder.active)
        XCTAssertEqual(reminder.nextReminder(replay: data, at: date(15, 8), calendar: calendar) { _ in true }, date(15, 10, 30))

        check(&reminder, data, date(15, 10, 30))
        let delivery = try XCTUnwrap(reminder.active)
        let value = summary(reminder, data, date(15, 10, 30))
        XCTAssertEqual(value.items.count, 2)
        XCTAssertEqual(value.newCount, 2)
        XCTAssertEqual(value.listeningTime, 120)
        XCTAssertTrue(reminder.showsBanner(at: date(15, 10, 30), calendar: calendar, summary: value))

        check(&reminder, data, date(15, 11))
        XCTAssertEqual(reminder.active, delivery)
        XCTAssertEqual(reminder.history.count, 1)

        try reminder.dismiss(at: date(15, 11), calendar: calendar, count: 2)
        check(&reminder, data, date(15, 18))
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(16, 10, 29))
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(16, 10, 30))
        XCTAssertNotNil(reminder.active)
        XCTAssertNotEqual(reminder.active?.id, delivery.id)
    }

    func testMissedReminderCatchesUpLaterSameDayAndExpiresNextDay() throws {
        let data = replay([clip("One")])
        var reminder = try enabled()
        check(&reminder, data, date(15, 16))
        XCTAssertEqual(reminder.active?.triggeredAt, date(15, 16))

        let value = summary(reminder, data, date(16, 8))
        XCTAssertFalse(reminder.showsBanner(at: date(16, 8), calendar: calendar, summary: value))
        check(&reminder, data, date(16, 8))
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(16, 9))
        XCTAssertEqual(reminder.active?.triggeredAt, date(16, 9))
    }

    func testQuietDaysCarryReviewsForward() throws {
        let data = replay([clip("One")])
        var reminder = try enabled { $0.quietWeekdays = [6, 7, 1] }
        check(&reminder, data, date(15, 9))
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(16, 9))
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(17, 9))
        XCTAssertNil(reminder.active)
        XCTAssertEqual(reminder.nextReminder(replay: data, at: date(15, 8), calendar: calendar) { _ in true }, date(18, 9))

        let days = reminder.forecast(replay: data, at: date(15, 8), calendar: calendar) { _ in true }
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.prefix(3).map(\.status), ["Quiet day", "Quiet day", "Quiet day"])
        XCTAssertEqual(days[3].status, "Scheduled")
        XCTAssertEqual(days[3].reminderAt, date(18, 9))

        check(&reminder, data, date(18, 9))
        XCTAssertNotNil(reminder.active)
    }

    func testOvernightQuietHoursDelayReminderUntilMorning() throws {
        let data = replay([clip("One")])
        var reminder = try enabled {
            $0.hour = 23
            $0.quietHoursEnabled = true
            $0.quietStartHour = 22
            $0.quietEndHour = 7
        }
        check(&reminder, data, date(15, 23))
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(16, 6, 59))
        XCTAssertNil(reminder.active)
        XCTAssertEqual(reminder.nextReminder(replay: data, at: date(15, 23), calendar: calendar) { _ in true }, date(16, 7))
        check(&reminder, data, date(16, 7))
        XCTAssertEqual(reminder.active?.triggeredAt, date(16, 7))
        try reminder.dismiss(at: date(16, 7), calendar: calendar, count: 1)
        check(&reminder, data, date(16, 23))
        XCTAssertNil(reminder.active)
        XCTAssertEqual(reminder.nextReminder(replay: data, at: date(16, 23), calendar: calendar) { _ in true }, date(17, 7))

        var morning = try enabled {
            $0.hour = 6
            $0.quietHoursEnabled = true
            $0.quietStartHour = 22
            $0.quietEndHour = 7
        }
        check(&morning, data, date(15, 6))
        XCTAssertNil(morning.active)
        XCTAssertEqual(morning.nextReminder(replay: data, at: date(15, 5), calendar: calendar) { _ in true }, date(15, 7))
        check(&morning, data, date(15, 7))
        XCTAssertNotNil(morning.active)

        let late = summary(morning, data, date(15, 22))
        XCTAssertFalse(morning.showsBanner(at: date(15, 22), calendar: calendar, summary: late))
    }

    func testSnoozeReturnsAndCanCrossIntoTomorrow() throws {
        let data = replay([clip("One")])
        var reminder = try enabled()
        check(&reminder, data, date(15, 9))
        try reminder.snooze(minutes: 15, at: date(15, 9), calendar: calendar, count: 1)
        XCTAssertNil(reminder.active)
        XCTAssertEqual(reminder.snoozedUntil, date(15, 9, 15))
        check(&reminder, data, date(15, 9, 14))
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(15, 9, 15))
        XCTAssertNotNil(reminder.active)
        XCTAssertNil(reminder.snoozedUntil)

        try reminder.snoozeUntilTomorrow(at: date(15, 10), calendar: calendar, count: 1)
        XCTAssertEqual(reminder.snoozedUntil, date(16, 9))
        check(&reminder, data, date(16, 8, 59))
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(16, 9))
        XCTAssertNotNil(reminder.active)

        try reminder.snooze(minutes: 60, at: date(16, 9), calendar: calendar, count: 1)
        try reminder.cancelSnooze(at: date(16, 9, 5))
        check(&reminder, data, date(16, 9, 5))
        XCTAssertNotNil(reminder.active)
        XCTAssertEqual(reminder.history.first?.action, .shown)
        try reminder.validate()
    }

    func testPauseAndResumeAndRearm() throws {
        let data = replay([clip("One")])
        var reminder = try enabled()
        check(&reminder, data, date(15, 9))
        try reminder.pause(days: 3, at: date(15, 9), calendar: calendar, count: 1)
        XCTAssertEqual(reminder.pausedUntil, date(18, 0))
        for day in 15...17 {
            check(&reminder, data, date(day, 12))
            XCTAssertNil(reminder.active)
        }
        let days = reminder.forecast(replay: data, at: date(15, 12), calendar: calendar) { _ in true }
        XCTAssertEqual(days.prefix(3).map(\.status), ["Paused", "Paused", "Paused"])
        XCTAssertEqual(days[3].reminderAt, date(18, 9))

        try reminder.resume()
        check(&reminder, data, date(16, 12))
        XCTAssertNotNil(reminder.active)
        try reminder.dismiss(at: date(16, 12), calendar: calendar, count: 1, openingReview: true)
        XCTAssertEqual(reminder.history.first?.action, .opened)
        try reminder.rearmToday()
        check(&reminder, data, date(16, 13))
        XCTAssertNotNil(reminder.active)
    }

    func testNoReminderWithoutAvailableDueClipsAndLaterDueClipsTrigger() throws {
        let first = clip("One")
        var data = replay([first])
        try data.updateRecall(ReviewRecallKey(first)) { try $0.rated(.again, at: date(15, 9)) }
        var reminder = try enabled()
        check(&reminder, data, date(15, 9))
        XCTAssertNil(reminder.active)
        XCTAssertEqual(reminder.nextReminder(replay: data, at: date(15, 9), calendar: calendar) { _ in true }, date(15, 9, 10))

        check(&reminder, data, date(15, 9, 10), available: false)
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(15, 9, 10))
        XCTAssertNotNil(reminder.active)

        try data.updateRecall(ReviewRecallKey(first)) { $0.withSuspended(true) }
        check(&reminder, data, date(15, 9, 11))
        XCTAssertNil(reminder.active)
        XCTAssertEqual(reminder.history.first?.action, .completed)
        check(&reminder, data, date(16, 9))
        XCTAssertNil(reminder.active)
    }

    func testFiltersThresholdListeningLimitAndPlaybackDeferral() throws {
        let first = clip("First", duration: 60)
        let second = clip("Second", duration: 240)
        let third = clip("Third", duration: 600)
        var data = replay([first, second])
        let other = ReviewReplayPlaylist(title: "Other", clips: [second, third], createdAt: date())
        data.playlists.append(other)
        try data.updateRecall(ReviewRecallKey(second)) { try $0.dueNow(at: date(15, 8)) }

        var reminder = try enabled {
            $0.playlistID = other.id
            $0.minimumClips = 2
            $0.deferWhilePlaying = true
        }
        let value = summary(reminder, data, date())
        XCTAssertEqual(value.items.map { $0.clip.title }, ["Second", "Third"])
        check(&reminder, data, date(), playing: true)
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(), playing: false)
        XCTAssertNotNil(reminder.active)

        var limited = try enabled {
            $0.listeningMinutes = 5
            $0.minimumClips = 3
        }
        let limitedValue = summary(limited, data, date())
        XCTAssertEqual(limitedValue.items.map { $0.clip.title }, ["Second", "First"])
        XCTAssertEqual(limitedValue.excludedByLimit, 1)
        check(&limited, data, date())
        XCTAssertNil(limited.active)

        let reviewedOnly = try enabled { $0.includeNewClips = false }
        XCTAssertTrue(summary(reviewedOnly, data, date()).items.isEmpty)

        data.playlists.removeAll { $0.id == other.id }
        XCTAssertTrue(summary(reminder, data, date()).items.isEmpty)
    }

    func testChangingTimeReschedulesActiveReminderAndDisablingClearsIt() throws {
        let data = replay([clip("One")])
        var reminder = try enabled()
        check(&reminder, data, date(15, 9))
        var preferences = reminder.preferences
        preferences.hour = 18
        try reminder.configure(preferences, at: date(15, 10), calendar: calendar)
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(15, 17))
        XCTAssertNil(reminder.active)
        check(&reminder, data, date(15, 18))
        XCTAssertNotNil(reminder.active)

        preferences.enabled = false
        try reminder.configure(preferences, at: date(15, 18), calendar: calendar)
        XCTAssertNil(reminder.active)
        XCTAssertNil(reminder.snoozedUntil)
        check(&reminder, data, date(16, 18))
        XCTAssertNil(reminder.active)
    }

    func testDaylightSavingKeepsLocalReminderTime() throws {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let data = replay([clip("One")])
        var reminder = try enabled()
        let before = try XCTUnwrap(local.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 10)))
        reminder.evaluate(replay: data, at: before, calendar: local) { _ in true }
        XCTAssertNotNil(reminder.active)
        try reminder.dismiss(at: before, calendar: local, count: 1)
        let next = try XCTUnwrap(reminder.nextReminder(replay: data, at: before, calendar: local) { _ in true })
        XCTAssertEqual(local.component(.day, from: next), 14)
        XCTAssertEqual(local.component(.hour, from: next), 9)

        let previous = reminder.scheduledTime(on: before, calendar: local)
        XCTAssertEqual(next.timeIntervalSince(previous), 23 * 3_600)
    }

    func testValidationPersistenceAndHistoryLimit() throws {
        var invalid = ReviewReminderPreferences()
        invalid.quietWeekdays = Set(1...7)
        XCTAssertThrowsError(try invalid.validate())
        invalid.quietWeekdays = []
        invalid.hour = 24
        XCTAssertThrowsError(try invalid.validate())
        invalid.hour = 9
        invalid.quietHoursEnabled = true
        invalid.quietStartHour = 7
        invalid.quietEndHour = 7
        XCTAssertThrowsError(try invalid.validate())

        var reminder = try enabled()
        XCTAssertThrowsError(try reminder.snooze(minutes: 5, at: date(), calendar: calendar, count: 1))
        XCTAssertThrowsError(try reminder.dismiss(at: date(), calendar: calendar, count: 1))
        XCTAssertThrowsError(try reminder.pause(days: 0, at: date(), calendar: calendar, count: 1))

        let data = replay([clip("One")])
        for offset in 0..<12 {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: date()))
            check(&reminder, data, day)
            try reminder.dismiss(at: day, calendar: calendar, count: 1)
        }
        XCTAssertEqual(reminder.history.count, 20)
        let encoded = try JSONEncoder().encode(reminder)
        let decoded = try JSONDecoder().decode(ReviewReminderState.self, from: encoded)
        XCTAssertEqual(decoded, reminder)
        try decoded.validate()
        reminder.clearHistory()
        XCTAssertTrue(reminder.history.isEmpty)
        XCTAssertEqual(reminder.handledDay, decoded.handledDay)
    }

    func testPlaylistReminderUsesItsOwnCopiesOfSharedClips() throws {
        let shared = clip("Shared", duration: 400)
        var slow = ReviewReplayPlaylist(title: "Slow", clips: [shared], createdAt: date())
        slow.speed = 0.5
        var fastClip = ReviewReplayClip(
            title: "Fast copy",
            source: shared.source,
            notes: "Notes for the fast playlist",
            start: shared.start,
            end: shared.end
        )
        fastClip.impact = 5
        let duplicate = ReviewReplayClip(title: "Duplicate", source: shared.source, start: shared.start, end: shared.end)
        var fast = ReviewReplayPlaylist(title: "Fast", clips: [fastClip, duplicate], createdAt: date())
        fast.speed = 2
        var data = ReviewReplayState()
        data.playlists = [slow, fast]
        data.selectedID = slow.id

        var reminder = try enabled {
            $0.playlistID = fast.id
            $0.listeningMinutes = 5
        }
        let value = summary(reminder, data, date())
        XCTAssertEqual(value.items.count, 1)
        let item = try XCTUnwrap(value.items.first)
        XCTAssertEqual(item.playlistID, fast.id)
        XCTAssertEqual(item.playlistTitle, "Fast")
        XCTAssertEqual(item.clip, fastClip)
        XCTAssertEqual(item.speed, 2)
        XCTAssertEqual(value.listeningTime, 200)
        XCTAssertEqual(value.excludedByLimit, 0)

        XCTAssertEqual(reminder.nextReminder(replay: data, at: date(15, 8), calendar: calendar) { _ in true }, date(15, 9))
        let days = reminder.forecast(replay: data, at: date(15, 8), calendar: calendar) { _ in true }
        XCTAssertEqual(days.first?.reminderAt, date(15, 9))
        XCTAssertEqual(days.first?.summary.items, value.items)

        check(&reminder, data, date(15, 9))
        let delivery = try XCTUnwrap(reminder.active)
        XCTAssertEqual(reminder.history.first?.clipCount, 1)

        var preferences = reminder.preferences
        preferences.playlistID = slow.id
        try reminder.configure(preferences, at: date(15, 9, 1), calendar: calendar)
        let slowValue = summary(reminder, data, date(15, 9, 1))
        XCTAssertTrue(slowValue.items.isEmpty)
        XCTAssertEqual(slowValue.excludedByLimit, 1)

        preferences.playlistID = fast.id
        try reminder.configure(preferences, at: date(15, 9, 2), calendar: calendar)
        data.playlists[1].title = "Renamed Fast"
        data.playlists[1].clips[0].speed = 1
        data.selectedID = fast.id
        let overridden = summary(reminder, data, date(15, 9, 2))
        XCTAssertTrue(overridden.items.isEmpty)
        XCTAssertEqual(overridden.excludedByLimit, 1)
        XCTAssertEqual(overridden.listeningTime, 0)
        XCTAssertEqual(reminder.scopedItems(data).first?.playlistTitle, "Renamed Fast")
        XCTAssertEqual(reminder.scopedItems(data).first?.speed, 1)

        data.playlists[1].clips[0].speed = nil
        data.playlists[1].speed = nil
        let inherited = reminder.summary(data, defaultSpeed: 1.6, at: date(15, 9, 2)) { _ in true }
        XCTAssertEqual(inherited.items.first?.speed, 1.6)
        XCTAssertEqual(inherited.listeningTime, 250)

        data.playlists[1].speed = 2
        data.selectedID = slow.id
        check(&reminder, data, date(15, 9, 3))
        XCTAssertEqual(reminder.active, delivery)

        preferences.playlistID = nil
        preferences.listeningMinutes = 0
        try reminder.configure(preferences, at: date(15, 9, 4), calendar: calendar)
        let all = summary(reminder, data, date(15, 9, 4))
        XCTAssertEqual(all.items.count, 1)
        XCTAssertEqual(all.items.first?.playlistID, slow.id)
        XCTAssertEqual(all.listeningTime, 800)
    }

    func testPlaylistReminderKeepsSharedReviewProgressAndHandlesDeletion() throws {
        let shared = clip("Shared", duration: 120)
        var data = replay([shared])
        let original = data.playlists[0].id
        var copy = shared
        copy.speed = 2
        let other = ReviewReplayPlaylist(title: "Other", clips: [copy], createdAt: date())
        data.playlists.append(other)
        try data.updateRecall(ReviewRecallKey(shared)) { try $0.rated(.again, at: date(15, 9)) }

        var reminder = try enabled {
            $0.playlistID = other.id
            $0.includeNewClips = false
        }
        XCTAssertTrue(summary(reminder, data, date(15, 9)).items.isEmpty)
        XCTAssertEqual(reminder.nextReminder(replay: data, at: date(15, 9), calendar: calendar) { _ in true }, date(15, 9, 10))
        let due = summary(reminder, data, date(15, 9, 10))
        XCTAssertEqual(due.items.first?.playlistID, other.id)
        XCTAssertEqual(due.items.first?.clip.id, copy.id)
        XCTAssertEqual(due.items.first?.schedule, data.recallSchedule(for: shared))
        XCTAssertEqual(due.listeningTime, 60)

        try data.updateRecall(ReviewRecallKey(shared)) { $0.withSuspended(true) }
        XCTAssertTrue(summary(reminder, data, date(15, 9, 10)).items.isEmpty)
        try data.updateRecall(ReviewRecallKey(shared)) { $0.withSuspended(false) }
        check(&reminder, data, date(15, 9, 10))
        XCTAssertNotNil(reminder.active)

        data.playlists.removeAll { $0.id == other.id }
        XCTAssertEqual(data.selectedID, original)
        XCTAssertTrue(reminder.scopedItems(data).isEmpty)
        check(&reminder, data, date(15, 9, 11))
        XCTAssertNil(reminder.active)
    }
}
