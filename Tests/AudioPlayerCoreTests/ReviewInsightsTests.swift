import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewInsightsTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ day: Int, hour: Int = 8) -> Date {
        let cal = calendar
        let base = cal.startOfDay(for: now)
        let shifted = cal.date(byAdding: .day, value: day, to: base)!
        return cal.date(byAdding: .hour, value: hour, to: shifted)!
    }

    private func clip(_ title: String, duration: TimeInterval = 30) -> ReviewReplayClip {
        ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: UUID(), episodeTitle: "Episode", show: "Show", timestamp: 10),
            start: 10,
            end: 10 + duration
        )
    }

    private func state(_ clips: [ReviewReplayClip]) -> ReviewReplayState {
        var value = ReviewReplayState()
        let playlist = ReviewReplayPlaylist(title: "Review", clips: clips, createdAt: now)
        value.playlists = [playlist]
        value.selectedID = playlist.id
        return value
    }

    private func rate(
        _ value: inout ReviewReplayState,
        _ clip: ReviewReplayClip,
        _ rating: ReviewRecallRating,
        day: Int = 0
    ) throws {
        let date = at(day)
        try value.recordInsightRating(ReviewRecallKey(clip), rating: rating, at: date)
    }

    private func report(_ value: ReviewReplayState, weeksAgo: Int = 0) -> ReviewInsightReport {
        value.insightReport(at: now, weeksAgo: weeksAgo, calendar: calendar)
    }

    func testEmptyReportHasSevenDaysAndNoRetention() {
        let value = state([clip("New")])
        let result = report(value)
        XCTAssertEqual(result.days.count, 7)
        XCTAssertEqual(result.days.first?.date, at(-6, hour: 0))
        XCTAssertEqual(result.days.last?.date, at(0, hour: 0))
        XCTAssertEqual(result.total, 0)
        XCTAssertNil(result.retention)
        XCTAssertNil(result.retentionChange)
        XCTAssertEqual(result.currentStreak, 0)
        XCTAssertTrue(result.difficult.isEmpty)
    }

    func testWeeklyBreakdownComparesPreviousWeekAndIgnoresFutureRatings() throws {
        let a = clip("A")
        let b = clip("B")
        var value = state([a, b])
        try rate(&value, a, .again, day: -13)
        try rate(&value, a, .good, day: -7)
        try rate(&value, a, .again, day: -6)
        try rate(&value, b, .hard, day: -2)
        try rate(&value, b, .good, day: -1)
        try rate(&value, a, .easy, day: 0)
        try rate(&value, b, .again, day: 1)

        let result = report(value)
        XCTAssertEqual(result.total, 4)
        XCTAssertEqual(result.uniqueClips, 2)
        XCTAssertEqual(result.remembered, 3)
        XCTAssertEqual(result.lapses, 1)
        XCTAssertEqual(try XCTUnwrap(result.retention), 0.75, accuracy: 0.0001)
        XCTAssertEqual(result.previousTotal, 2)
        XCTAssertEqual(try XCTUnwrap(result.previousRetention), 0.5, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(result.retentionChange), 0.25, accuracy: 0.0001)
        XCTAssertEqual(result.days[0].again, 1)
        XCTAssertEqual(result.days[4].hard, 1)
        XCTAssertEqual(result.days[5].good, 1)
        XCTAssertEqual(result.days[6].easy, 1)
        XCTAssertEqual(result.count(.again), 1)

        let previous = report(value, weeksAgo: 1)
        XCTAssertEqual(previous.total, 2)
        XCTAssertEqual(previous.days.first?.again, 1)
        XCTAssertEqual(previous.days.last?.good, 1)
        XCTAssertEqual(previous.currentStreak, 3)
    }

    func testStreakSurvivesUntilYesterdayEndsAndLongestStreakRemains() throws {
        let a = clip("A")
        var value = state([a])
        for day in [-12, -11, -10, -9, -3, -2, -1] {
            try rate(&value, a, .good, day: day)
        }
        try rate(&value, a, .hard, day: -1)
        var result = report(value)
        XCTAssertEqual(result.currentStreak, 3)
        XCTAssertEqual(result.longestStreak, 4)
        XCTAssertEqual(result.todayCount, 0)

        try rate(&value, a, .easy)
        result = report(value)
        XCTAssertEqual(result.currentStreak, 4)
        XCTAssertEqual(result.longestStreak, 4)
        XCTAssertEqual(result.todayCount, 1)

        let later = value.insightReport(at: at(2), calendar: calendar)
        XCTAssertEqual(later.currentStreak, 0)
        XCTAssertEqual(later.longestStreak, 4)
    }

    func testDaylightSavingAndTimeZonesUseLocalCalendarDays() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        func local(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
            try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute)))
        }
        let a = clip("A")
        var value = state([a])
        let key = ReviewRecallKey(a)
        let dates = [
            try local(7, 23, 30),
            try local(8, 0, 30),
            try local(8, 23, 30),
            try local(9, 0, 15)
        ]
        for date in dates {
            try value.recordInsightRating(key, rating: .good, at: date)
        }
        let result = value.insightReport(at: try local(9, 12), calendar: cal)
        XCTAssertEqual(result.currentStreak, 3)
        XCTAssertEqual(result.days.map(\.total), [0, 0, 0, 0, 1, 2, 1])
        XCTAssertEqual(result.days[6].date.timeIntervalSince(result.days[5].date), 23 * 3_600)

        let utc = value.insightReport(at: try local(9, 12), calendar: calendar)
        XCTAssertEqual(utc.total, 4)
        XCTAssertNotEqual(utc.days.map(\.total), result.days.map(\.total))
    }

    func testLegacyHistoryMigratesOnceAndSurvivesTruncationAndDeletion() throws {
        let a = clip("A")
        let b = clip("B")
        var value = state([a, b])
        let key = ReviewRecallKey(a)
        let initial = at(-3)
        try value.updateRecall(key) { try $0.rated(.good, at: initial) }
        let second = at(-2)
        try value.updateRecall(key) { try $0.rated(.again, at: second) }
        let legacy = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(value))
        XCTAssertNil(legacy.insights)
        XCTAssertEqual(report(legacy).total, 2)
        XCTAssertEqual(report(legacy).lapses, 1)

        for _ in 0..<25 {
            try rate(&value, a, .good)
        }
        XCTAssertEqual(value.recallSchedule(for: a)?.history.count, 20)
        XCTAssertEqual(value.insights?.events.count, 27)
        XCTAssertEqual(report(value).total, 27)

        value.playlists[0].clips = [b]
        value.playlists[0].currentClipID = b.id
        try rate(&value, b, .again)
        XCTAssertNil(value.recallSchedule(for: a))
        XCTAssertEqual(report(value).total, 28)
        XCTAssertEqual(report(value).difficult.map(\.id), [ReviewRecallKey(b)])

        let restored = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(value))
        XCTAssertEqual(restored, value)
        try restored.validate()
    }

    func testHistoryLimitKeepsNewestEventsWithoutRestoringTrimmedLegacyEvents() throws {
        let a = clip("A")
        var value = state([a])
        let key = ReviewRecallKey(a)
        let date = now
        try value.updateRecall(key) { try $0.rated(.good, at: date) }
        var data = value.insightData()
        let original = try XCTUnwrap(data.events.first)
        data.events += (1..<ReviewInsightsState.maximumEvents).map { _ in
            ReviewInsightEvent(id: UUID(), key: key, rating: .good, date: date, lapse: false, focused: false)
        }
        value.insights = data
        let added = try value.recordInsightRating(key, rating: .again, at: date)
        XCTAssertEqual(value.insights?.events.count, ReviewInsightsState.maximumEvents)
        XCTAssertEqual(value.insights?.events.last?.id, added.id)
        XCTAssertFalse(value.insightData().events.contains(where: { $0.id == original.id }))
        try value.validate()
    }

    func testDifficultClipsRankLeechesAndRecoverAfterThreeSuccessfulReviews() throws {
        let hard = clip("Hard")
        let once = clip("Once")
        let leech = clip("Leech")
        let easy = clip("Easy")
        var value = state([hard, once, leech, easy])
        try rate(&value, hard, .hard, day: -4)
        try rate(&value, hard, .hard, day: -3)
        try rate(&value, once, .again, day: -4)
        try rate(&value, leech, .good, day: -4)
        try rate(&value, leech, .again, day: -3)
        try rate(&value, leech, .again, day: -2)
        try rate(&value, easy, .easy, day: -1)

        var result = report(value)
        XCTAssertEqual(result.difficult.map(\.item.clip.title), ["Leech", "Once", "Hard"])
        XCTAssertEqual(result.difficult.map(\.isLeech), [true, false, false])
        XCTAssertEqual(result.difficult[0].lapses, 1)
        XCTAssertEqual(result.difficult[0].forgotten, 2)

        value.insights?.preferences.leechThreshold = 3
        XCTAssertFalse(report(value).difficult.contains(where: \.isLeech))

        try rate(&value, leech, .good, day: -1)
        try rate(&value, leech, .good, day: -1)
        XCTAssertTrue(report(value).difficult.contains(where: { $0.id == ReviewRecallKey(leech) }))
        try rate(&value, leech, .easy)
        result = report(value)
        XCTAssertFalse(result.difficult.contains(where: { $0.id == ReviewRecallKey(leech) }))
        XCTAssertEqual(result.recovered.map(\.id), [ReviewRecallKey(leech)])

        try rate(&value, leech, .again)
        XCTAssertTrue(report(value).difficult.contains(where: { $0.id == ReviewRecallKey(leech) }))
        XCTAssertTrue(report(value).recovered.isEmpty)
    }

    func testPlaylistScopeUsesItsOwnClipsAndPlaybackSpeed() throws {
        let shared = clip("Shared", duration: 120)
        let other = clip("Other")
        var value = state([shared, other])
        var copy = shared
        copy.speed = 2
        let second = ReviewReplayPlaylist(title: "Evening", clips: [copy], createdAt: now)
        value.playlists.append(second)
        try rate(&value, shared, .again, day: -1)
        try rate(&value, other, .again, day: -1)

        let all = report(value)
        XCTAssertEqual(all.total, 2)
        let scoped = value.insightReport(at: now, playlistID: second.id, calendar: calendar)
        XCTAssertEqual(scoped.total, 1)
        XCTAssertEqual(scoped.difficult.count, 1)
        XCTAssertEqual(scoped.difficult.first?.item.playlistTitle, "Evening")
        XCTAssertEqual(scoped.difficult.first?.item.listeningTime, 60)

        let missing = value.insightReport(at: now, playlistID: UUID(), calendar: calendar)
        XCTAssertEqual(missing.total, 0)
        XCTAssertTrue(missing.difficult.isEmpty)
    }

    func testDrillPlanIncludesEarlyReviewsAndRespectsAvailabilityAndLimits() throws {
        let a = clip("A", duration: 240)
        let b = clip("B", duration: 400)
        let c = clip("C", duration: 60)
        let suspended = clip("Suspended")
        let unavailable = clip("Unavailable")
        let fresh = clip("Fresh")
        var value = state([a, b, c, suspended, unavailable, fresh])
        for item in [a, b, c, suspended, unavailable] {
            try rate(&value, item, .again, day: -1)
            try rate(&value, item, .hard, day: -1)
        }
        let suspendedKey = ReviewRecallKey(suspended)
        try value.updateRecall(suspendedKey) { $0.withSuspended(true) }
        value.insights?.preferences.listeningMinutes = 5

        let plan = value.drillPlan(at: now) { $0.id != unavailable.id }
        XCTAssertEqual(plan.items.map(\.clip.title), ["A", "C"])
        XCTAssertEqual(plan.listeningTime, 300)
        XCTAssertEqual(plan.suspended, 1)
        XCTAssertEqual(plan.unavailable, 1)
        XCTAssertEqual(plan.excludedByLimit, 1)
        XCTAssertFalse(try XCTUnwrap(plan.items.first).isDue(at: now))

        value.insights?.preferences.listeningMinutes = 0
        value.insights?.preferences.maximumClips = 1
        let limited = value.drillPlan(at: now) { _ in true }
        XCTAssertEqual(limited.items.count, 1)
        XCTAssertEqual(limited.excludedByLimit, 3)
    }

    func testFocusedDrillRepeatsMissedClipsOnlyOnceAndUpdatesSchedule() throws {
        let a = clip("A")
        let b = clip("B")
        var value = state([a, b])
        let ka = ReviewRecallKey(a)
        let kb = ReviewRecallKey(b)
        try rate(&value, a, .again, day: -1)
        try rate(&value, a, .again, day: -1)
        try rate(&value, b, .again, day: -1)
        let date = now
        try value.startFocusedDrill(at: date) { _ in true }
        XCTAssertEqual(value.insights?.drill?.queue, [ka, kb])

        XCTAssertThrowsError(try value.rateFocusedDrill(kb, rating: .good, at: date))
        try value.rateFocusedDrill(ka, rating: .again, at: date)
        XCTAssertEqual(value.insights?.drill?.queue, [kb, ka])
        try value.rateFocusedDrill(kb, rating: .good, at: date)
        XCTAssertEqual(value.insights?.drill?.queue, [ka])
        try value.rateFocusedDrill(ka, rating: .hard, at: date)

        let drill = try XCTUnwrap(value.insights?.drill)
        XCTAssertTrue(drill.queue.isEmpty)
        XCTAssertEqual(drill.answers.count, 3)
        XCTAssertEqual(drill.rememberedCount, 2)
        XCTAssertEqual(drill.finalMissedKeys, [ka])
        XCTAssertNil(value.currentDrillItem())
        XCTAssertEqual(value.recallSchedule(for: b)?.dueAt, date.addingTimeInterval(3 * 86_400))
        XCTAssertEqual(report(value).focused, 3)
        try value.validate()
    }

    func testDrillUndoRestoresRatingScheduleAndQueue() throws {
        let a = clip("A")
        var value = state([a])
        let key = ReviewRecallKey(a)
        try rate(&value, a, .again, day: -1)
        let before = value.recallSchedule(for: a)
        let date = now
        value.insights?.preferences.repeatMissed = false
        try value.startFocusedDrill(at: date, only: key) { _ in true }
        try value.rateFocusedDrill(key, rating: .again, at: date)
        XCTAssertTrue(try XCTUnwrap(value.insights?.drill).queue.isEmpty)
        XCTAssertTrue(value.canUndoFocusedDrill())

        try value.undoFocusedDrill()
        XCTAssertEqual(value.recallSchedule(for: a), before)
        XCTAssertEqual(value.insights?.drill?.queue, [key])
        XCTAssertEqual(value.insights?.events.count, 1)
        XCTAssertFalse(value.canUndoFocusedDrill())

        try value.rateFocusedDrill(key, rating: .good, at: date)
        try value.recordInsightRating(key, rating: .easy, at: date)
        let changed = value
        XCTAssertFalse(value.canUndoFocusedDrill())
        XCTAssertThrowsError(try value.undoFocusedDrill())
        XCTAssertEqual(value, changed)
    }

    func testSkippingSuspendingAndDeletingClipsDuringDrill() throws {
        let a = clip("A")
        let b = clip("B")
        let c = clip("C")
        var value = state([a, b, c])
        let ka = ReviewRecallKey(a)
        let kb = ReviewRecallKey(b)
        let kc = ReviewRecallKey(c)
        for item in [a, b, c] { try rate(&value, item, .again, day: -1) }
        let date = now
        try value.startFocusedDrill(at: date) { _ in true }

        try value.skipFocusedDrill(ka)
        XCTAssertEqual(value.insights?.drill?.queue, [kb, kc, ka])
        XCTAssertEqual(value.insights?.events.count, 3)

        try value.skipFocusedDrill(kb, suspend: true)
        XCTAssertEqual(value.recallSchedule(for: b)?.suspended, true)

        value.playlists[0].clips.removeAll { $0.id == c.id }
        XCTAssertEqual(value.currentDrillItem()?.id, ka)
        try value.rateFocusedDrill(ka, rating: .good, at: date)
        XCTAssertNil(value.currentDrillItem())
        XCTAssertEqual(Set(try XCTUnwrap(value.insights?.drill).removed), Set([kb, kc]))
        try value.validate()
    }

    func testDailyGoalsAndInvalidSavedData() throws {
        let a = clip("A")
        var value = state([a])
        try rate(&value, a, .again, day: -1)
        try rate(&value, a, .good, day: -1)
        try rate(&value, a, .good)
        value.insights?.preferences.dailyGoal = 2
        XCTAssertEqual(report(value).goalDays, 1)

        var invalid = value
        invalid.insights?.preferences.dailyGoal = 0
        XCTAssertThrowsError(try invalid.validate())

        invalid = value
        let event = try XCTUnwrap(value.insights?.events.first)
        invalid.insights?.events.append(event)
        XCTAssertThrowsError(try invalid.validate())

        let date = now
        try value.startFocusedDrill(at: date) { _ in true }
        invalid = value
        invalid.insights?.drill?.queue.append(ReviewRecallKey(clip("Unknown")))
        XCTAssertThrowsError(try invalid.validate())

        let before = value
        XCTAssertThrowsError(try value.recordInsightRating(
            ReviewRecallKey(a), rating: .good, at: Date(timeIntervalSince1970: .infinity)
        ))
        XCTAssertEqual(value, before)

        var empty = state([clip("New")])
        XCTAssertThrowsError(try empty.startFocusedDrill(at: date) { _ in true })
        XCTAssertNil(empty.insights?.drill)
    }
}
