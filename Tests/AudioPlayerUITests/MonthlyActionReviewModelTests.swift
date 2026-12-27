import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class MonthlyActionReviewModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var clock: Date!

    private var reviews: WeeklyActionReviewModel { player.weeklyActionReview }
    private var actions: PodcastActionModel { player.podcastActions }
    private var monthly: MonthlyActionReviewModel { player.monthlyActionReview }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("monthly-review-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", album: "Ideas", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", album: "Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        clock = date(2027, 1, 6)
        player.currentDate = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        actions.attach(actionStore())
        reviews.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: first.id))
        actions.open(player: player)
        reviews.open(player: player)
        monthly.attach(monthlyStore())
        monthly.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        PodcastActionDay(year: year, month: month, day: day).date()
    }

    private func store() -> StudyFileStore<WeeklyReviewState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("reviews.json"))
    }

    private func monthlyStore() -> StudyFileStore<MonthlyReviewState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("monthly.json"))
    }

    private func actionStore() -> StudyFileStore<PodcastActionState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("actions.json"))
    }

    @discardableResult
    private func seed(
        _ title: String,
        track: AudioTrack? = nil,
        created: Date? = nil,
        completed: Date? = nil,
        status: PodcastActionStatus? = nil,
        priority: PodcastActionPriority = .normal,
        repeats: PodcastActionRepeat = .never,
        tags: [String] = []
    ) throws -> UUID {
        let createdAt = created ?? clock!
        var state = actions.saved
        let item = PodcastActionItem(
            title: title,
            source: try PodcastGlossarySource(track: track ?? first, timestamp: 90),
            priority: priority,
            due: repeats == .never ? nil : PodcastActionDay(createdAt),
            repeats: repeats,
            tags: tags,
            createdAt: createdAt
        )
        state.items.append(item)
        if let completed {
            try state.setStatus(.completed, for: [item.id], now: completed)
        } else if let status {
            try state.setStatus(status, for: [item.id], now: createdAt)
        }
        try actionStore().save(state)
        actions.reload()
        return item.id
    }

    private func saveWeek(
        _ day: Date,
        wins: String = "",
        challenges: String = "",
        reflections: [WeeklyEpisodeReflection] = [],
        finalized: Bool = false
    ) throws {
        let week = ReviewWeek(day)
        var value = WeeklyActionReview(week: week)
        value.wins = wins
        value.challenges = challenges
        value.reflections = reflections
        if finalized {
            value.finalizedAt = clock
            value.snapshot = WeeklyReviewSnapshot.make(week: week, actions: actions.saved.items)
        }
        var state = reviews.saved
        try state.put(value)
        try StudyFileStore<WeeklyReviewState>(fileURL: directory.appendingPathComponent("reviews.json")).save(state)
        reviews.reload()
    }

    private func reflection(
        track: AudioTrack? = nil,
        text: String = "Useful practice",
        impact: Int = 4,
        outcome: WeeklyReviewOutcome = .applied,
        nextStep: String = "",
        time: TimeInterval = 120
    ) throws -> WeeklyEpisodeReflection {
        var value = WeeklyEpisodeReflection(
            source: try PodcastGlossarySource(track: track ?? first, timestamp: time),
            updatedAt: clock
        )
        value.reflection = text
        value.impact = impact
        value.outcome = outcome
        value.nextStep = nextStep
        return value
    }

    private func writeSummary(_ text: String = "A productive month", target: Int = 10) {
        XCTAssertTrue(monthly.beginSummary(), monthly.errorText ?? "")
        guard case .summary(var value) = monthly.draft else {
            return XCTFail("Expected monthly summary")
        }
        value.reflection = text
        value.lessons = "Small steps helped"
        value.nextTarget = target
        monthly.draft = .summary(value)
        XCTAssertTrue(monthly.saveDraft(), monthly.errorText ?? "")
    }

    @discardableResult
    private func addFocus(_ title: String, track: AudioTrack? = nil, timestamp: String = "0:30") -> UUID? {
        XCTAssertTrue(monthly.beginFocus(), monthly.errorText ?? "")
        if let track {
            XCTAssertTrue(monthly.chooseFocusEpisode(track.id), monthly.errorText ?? "")
        }
        guard case .focus(var value, _) = monthly.draft else {
            XCTFail("Expected focus draft")
            return nil
        }
        value.title = title
        monthly.draft = .focus(value, timestamp: timestamp)
        XCTAssertTrue(monthly.saveDraft(), monthly.errorText ?? "")
        return value.id
    }

    func testCalendarMonthsHandleLeapYearsAndYearBoundaries() {
        let december = ReviewMonth(year: 2026, month: 12)
        XCTAssertEqual(december.offset(by: 1), ReviewMonth(year: 2027, month: 1))
        XCTAssertEqual(december.offset(by: 1).offset(by: -1), december)
        XCTAssertEqual(december.offset(by: -12), ReviewMonth(year: 2025, month: 12))
        XCTAssertEqual(ReviewMonth(year: 2024, month: 2).dayCount, 29)
        XCTAssertEqual(ReviewMonth(year: 2027, month: 2).dayCount, 28)
        XCTAssertFalse(ReviewMonth(year: 2027, month: 13).isValid)
        XCTAssertEqual(december.title, "December 2026")

        let february = ReviewMonth(year: 2027, month: 2)
        XCTAssertEqual(february.weeks.first?.start, PodcastActionDay(year: 2027, month: 2, day: 1))
        XCTAssertEqual(february.weeks.count, 4)
        XCTAssertEqual(february.weeks.last?.end, february.end)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let march = ReviewMonth(year: 2027, month: 3)
        let beginning = calendar.startOfDay(for: march.start.date(calendar: calendar))
        XCTAssertEqual(ReviewMonth(beginning, calendar: calendar), march)
        XCTAssertEqual(ReviewMonth(beginning.addingTimeInterval(-1), calendar: calendar), february)
    }

    func testMonthlyAggregationSplitsBoundaryWeeksByCompletionDate() throws {
        let december = try seed("December finish", created: date(2026, 12, 28), completed: date(2026, 12, 31))
        let january = try seed("January finish", created: date(2026, 12, 29), completed: date(2027, 1, 2))
        let later = try seed("Finish in February", track: second, created: date(2027, 1, 3), completed: date(2027, 2, 2))
        let urgent = try seed("Urgent", track: second, created: date(2027, 1, 4), priority: .urgent)
        let dismissed = try seed("Dismissed", created: date(2027, 1, 4), status: .dismissed)
        let future = try seed("Future action", created: date(2027, 2, 1))

        try saveWeek(date(2026, 12, 30), wins: "Started a routine")
        let data = monthly.snapshot
        XCTAssertEqual(data.completed.map(\.id), [january])
        XCTAssertEqual(data.carriedOver.map(\.id), [urgent, later])
        XCTAssertEqual(data.completionRate, 1.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(data.dailyCompletions.count, 31)
        XCTAssertEqual(data.dailyCompletions[1], 1)
        XCTAssertEqual(data.activeDays, 1)
        XCTAssertFalse((data.completed + data.carriedOver).contains { [december, dismissed, future].contains($0.id) })
        XCTAssertEqual(data.weeks.first?.wins, "Started a routine")
        XCTAssertEqual(data.weeks.first?.crossesBoundary, true)
        XCTAssertEqual(data.weeks.first?.completed, 1)
        XCTAssertEqual(data.weeks.first?.weeklyCompleted, 2)

        XCTAssertTrue(monthly.select(ReviewMonth(year: 2026, month: 12)))
        XCTAssertEqual(monthly.snapshot.completed.map(\.id), [december])
        XCTAssertEqual(monthly.snapshot.carriedOver.map(\.id), [january])
        XCTAssertEqual(monthly.snapshot.weeks.last?.wins, "Started a routine")
        XCTAssertFalse(monthly.select(ReviewMonth(year: 2027, month: 2)))
        XCTAssertEqual(monthly.selectedMonth, ReviewMonth(year: 2026, month: 12))
    }

    func testFinalizedWeeklyReviewsPreserveDeletedCompletions() throws {
        let id = try seed("Remember this", created: date(2027, 1, 4), completed: date(2027, 1, 5))
        try saveWeek(date(2027, 1, 5), wins: "Finished", finalized: true)
        XCTAssertTrue(actions.delete([id]))
        XCTAssertEqual(monthly.snapshot.completed.map(\.id), [id])
        XCTAssertEqual(monthly.snapshot.weeks.filter(\.finalized).count, 1)
    }

    func testMonthlyReviewIncludesActionsCompletedAfterWeeklyFinalization() throws {
        let earlier = try seed("Finished before weekly review", created: date(2027, 1, 4), completed: date(2027, 1, 5))
        let later = try seed("Finish later", created: date(2027, 1, 5))
        try saveWeek(date(2027, 1, 6), wins: "Started early", finalized: true)
        let savedWeek = reviews.saved

        clock = date(2027, 1, 8)
        XCTAssertTrue(actions.setStatus(.completed, for: [later]))
        let createdLater = try seed("Created and finished later", track: second, created: date(2027, 1, 8), completed: date(2027, 1, 9))
        XCTAssertTrue(actions.delete([earlier]))

        let data = monthly.snapshot
        XCTAssertEqual(data.completed.map(\.id), [earlier, later, createdLater])
        XCTAssertTrue(data.carriedOver.isEmpty)
        XCTAssertEqual(data.dailyCompletions[4], 1)
        XCTAssertEqual(data.dailyCompletions[7], 1)
        XCTAssertEqual(data.dailyCompletions[8], 1)
        XCTAssertEqual(data.completionRate, 1, accuracy: 0.001)
        let week = try XCTUnwrap(data.weeks.first { $0.week == ReviewWeek(date(2027, 1, 6)) })
        XCTAssertEqual(week.completed, 3)
        XCTAssertEqual(week.weeklyCompleted, 3)
        XCTAssertEqual(monthly.trends.last?.completed, 3)
        XCTAssertEqual(reviews.saved, savedWeek)

        writeSummary()
        XCTAssertTrue(monthly.finalize(), monthly.errorText ?? "")
        let frozen = monthly.snapshot
        clock = date(2027, 1, 10)
        try seed("Finished after monthly review", created: clock, completed: clock)
        XCTAssertEqual(monthly.snapshot, frozen)
        XCTAssertTrue(monthly.hasChangedSinceFinalizing)
        XCTAssertTrue(monthly.reopen())
        XCTAssertEqual(monthly.snapshot.completed.count, 4)
    }

    func testLaterCompletionsAcrossBoundaryWeekBelongToTheirOwnMonth() throws {
        clock = date(2026, 12, 30)
        try saveWeek(clock, wins: "Year-end review", finalized: true)
        let december = try seed("December completion", created: date(2026, 12, 30), completed: date(2026, 12, 31))
        let january = try seed("January completion", created: date(2026, 12, 30), completed: date(2027, 1, 2))

        clock = date(2027, 1, 6)
        XCTAssertTrue(monthly.select(ReviewMonth(year: 2026, month: 12)))
        XCTAssertEqual(monthly.snapshot.completed.map(\.id), [december])
        XCTAssertEqual(monthly.snapshot.carriedOver.map(\.id), [january])
        XCTAssertEqual(monthly.snapshot.weeks.last?.weeklyCompleted, 2)

        XCTAssertTrue(monthly.select(ReviewMonth(year: 2027, month: 1)))
        XCTAssertEqual(monthly.snapshot.completed.map(\.id), [january])
        XCTAssertTrue(monthly.snapshot.carriedOver.isEmpty)
        XCTAssertEqual(monthly.snapshot.weeks.first?.weeklyCompleted, 2)
    }

    func testMonthEndCarryOverIncludesChangesAfterEarlyWeeklyFinalization() throws {
        clock = date(2027, 2, 23)
        let dismissed = try seed("Dismiss before month end", created: clock)
        let deleted = try seed("Delete after weekly review", created: clock)
        let retained = try seed("Finish in March", created: clock)
        try saveWeek(clock, wins: "February review", finalized: true)

        clock = date(2027, 2, 25)
        XCTAssertTrue(actions.setStatus(.dismissed, for: [dismissed]))
        XCTAssertTrue(actions.delete([deleted]))
        let added = try seed("Created after weekly review", created: clock)
        let finished = try seed("Created and finished after weekly review", created: clock, completed: date(2027, 2, 26))
        let march = try seed("March action", created: date(2027, 3, 1))

        clock = date(2027, 3, 2)
        XCTAssertTrue(actions.setStatus(.completed, for: [retained]))
        XCTAssertTrue(monthly.select(ReviewMonth(year: 2027, month: 2)))
        let data = monthly.snapshot
        XCTAssertEqual(Set(data.carriedOver.map(\.id)), Set([deleted, retained, added]))
        XCTAssertEqual(data.completed.map(\.id), [finished])
        XCTAssertFalse(data.carriedOver.contains { $0.id == dismissed || $0.id == march })
    }

    func testEpisodesRankByAverageImpactAndSupportSearchAndFilters() throws {
        try saveWeek(date(2026, 12, 30), reflections: [
            try reflection(text: "Morning practice", impact: 3, time: 100),
            try reflection(track: second, text: "Blocked by travel", impact: 2, outcome: .blocked)
        ])
        try saveWeek(date(2027, 1, 4), reflections: [
            try reflection(text: "Excellent café experiment", impact: 5, nextStep: "Repeat the experiment", time: 240),
            try reflection(track: second, text: "Still interrupted", impact: 4, outcome: .partial)
        ])
        let data = monthly.snapshot
        XCTAssertEqual(data.episodes.map(\.id), [first.id, second.id])
        XCTAssertEqual(try XCTUnwrap(data.episodes.first?.averageImpact), 4, accuracy: 0.001)
        XCTAssertEqual(data.episodes.first?.source.timestamp, 240)
        XCTAssertEqual(try XCTUnwrap(data.averageImpact), 3.5, accuracy: 0.001)

        monthly.episodeFilter = .highImpact
        XCTAssertEqual(monthly.visibleEpisodes.map(\.id), [first.id])
        monthly.episodeFilter = .blocked
        XCTAssertEqual(monthly.visibleEpisodes.map(\.id), [second.id])
        monthly.episodeFilter = .carriedOver
        XCTAssertTrue(monthly.visibleEpisodes.isEmpty)
        monthly.episodeFilter = .all
        monthly.search = "CAFE experiment"
        XCTAssertEqual(monthly.visibleEpisodes.map(\.id), [first.id])
        monthly.search = "unmatched phrase"
        XCTAssertTrue(monthly.visibleEpisodes.isEmpty)

        XCTAssertTrue(monthly.addEpisodeFocus(first.id))
        XCTAssertEqual(monthly.review.focus.first?.title, "Repeat the experiment")
        XCTAssertEqual(monthly.review.focus.first?.source?.timestamp, 240)
        XCTAssertFalse(monthly.addEpisodeFocus(first.id))
        XCTAssertFalse(monthly.addEpisodeFocus(UUID()))
    }

    func testRecurringBlockersAndThemesCombineWeeklyNotesAndTags() throws {
        try seed("Read chapter", completed: clock, tags: ["Learning"])
        try seed("Read another chapter", track: second, tags: ["learning"])
        try saveWeek(
            date(2026, 12, 28),
            wins: "Morning reading",
            challenges: "Too many meetings\nForgot notebook"
        )
        try saveWeek(
            date(2027, 1, 4),
            wins: "Evening reading",
            challenges: "TOO MANY MEETINGS",
            reflections: [
                try reflection(track: second, text: "Phone interruptions stopped practice", impact: 2, outcome: .blocked, time: 200),
                try reflection(text: "More interruptions during dinner", impact: 3, outcome: .partial)
            ]
        )
        let data = monthly.snapshot
        let meetings = try XCTUnwrap(data.blockers.first { $0.label == "Too many meetings" })
        XCTAssertEqual(meetings.occurrences, 2)
        XCTAssertEqual(meetings.weeks.count, 2)
        XCTAssertTrue(meetings.isRecurring)
        let interruptions = try XCTUnwrap(data.blockers.first { $0.label == "interruptions" })
        XCTAssertEqual(interruptions.occurrences, 2)
        XCTAssertEqual(interruptions.sources.count, 2)
        XCTAssertTrue(data.blockers.contains { $0.label == "Forgot notebook" && !$0.isRecurring })

        let reading = try XCTUnwrap(data.themes.first { $0.label == "reading" })
        XCTAssertEqual(reading.occurrences, 2)
        let tag = try XCTUnwrap(data.themes.first { $0.id == "tag:learning" })
        XCTAssertEqual(tag.occurrences, 2)

        XCTAssertTrue(monthly.addPatternFocus(interruptions, blocker: true))
        XCTAssertEqual(monthly.review.focus.first?.title, "Address: interruptions")
        XCTAssertEqual(monthly.review.focus.first?.source?.trackID, second.id)
        XCTAssertTrue(monthly.addPatternFocus(reading, blocker: false))
        XCTAssertEqual(monthly.review.focus.last?.title, "Continue: reading")
        XCTAssertFalse(monthly.addPatternFocus(reading, blocker: false))
    }

    func testNextMonthPlanCarriesGoalsAndTracksFocusProgress() throws {
        XCTAssertTrue(monthly.select(ReviewMonth(year: 2026, month: 12)))
        writeSummary("December reflection", target: 2)
        let a = try XCTUnwrap(addFocus("Practice listening", track: second))
        let b = try XCTUnwrap(addFocus("Share a lesson"))
        XCTAssertTrue(monthly.moveFocus(b, by: -1))
        XCTAssertEqual(monthly.review.focus.map(\.id), [b, a])
        XCTAssertFalse(monthly.moveFocus(b, by: -1))
        XCTAssertTrue(monthly.finalize(), monthly.errorText ?? "")

        XCTAssertTrue(monthly.select(ReviewMonth(year: 2027, month: 1)))
        XCTAssertEqual(monthly.snapshot.incoming.target, 2)
        XCTAssertEqual(monthly.snapshot.incoming.focus.map(\.id), [b, a])
        XCTAssertTrue(monthly.toggleIncomingFocus(b))
        let shared = try XCTUnwrap(monthly.snapshot.incoming.focus.first { $0.id == b })
        XCTAssertTrue(monthly.isAchieved(shared))

        XCTAssertTrue(monthly.continueUnfinishedFocus())
        XCTAssertEqual(monthly.review.focus.map(\.title), ["Practice listening"])
        XCTAssertNotEqual(monthly.review.focus.first?.id, a)
        XCTAssertFalse(monthly.continueUnfinishedFocus())

        let continued = try XCTUnwrap(monthly.review.focus.first?.id)
        XCTAssertTrue(monthly.createAction(for: continued), monthly.errorText ?? "")
        let action = try XCTUnwrap(actions.saved.items.first)
        XCTAssertEqual(action.title, "Practice listening")
        XCTAssertEqual(action.source.trackID, second.id)
        XCTAssertEqual(action.priority, .high)
        XCTAssertEqual(action.due, PodcastActionDay(year: 2027, month: 2, day: 1))
        XCTAssertFalse(monthly.createAction(for: continued))

        XCTAssertTrue(monthly.removeFocus(continued))
        XCTAssertTrue(monthly.review.focus.isEmpty)
        XCTAssertTrue(monthly.undo())
        XCTAssertEqual(monthly.review.focus.first?.linkedActionID, action.id)
    }

    func testLinkedActionsCompleteIncomingFocusAndFreezeOnFinalizing() throws {
        XCTAssertTrue(monthly.select(ReviewMonth(year: 2026, month: 12)))
        let focus = try XCTUnwrap(addFocus("Try the exercise", track: first))
        XCTAssertTrue(monthly.createAction(for: focus))
        let action = try XCTUnwrap(actions.saved.items.first)
        XCTAssertEqual(action.due, PodcastActionDay(clock))

        XCTAssertTrue(monthly.select(monthly.currentMonth))
        XCTAssertTrue(actions.setStatus(.completed, for: [action.id]))
        let incoming = try XCTUnwrap(monthly.snapshot.incoming.focus.first)
        XCTAssertTrue(monthly.isAchieved(incoming))
        XCTAssertFalse(monthly.toggleIncomingFocus(incoming.id))
        writeSummary()
        XCTAssertTrue(monthly.finalize())
        XCTAssertTrue(actions.delete([action.id]))
        XCTAssertTrue(monthly.isAchieved(incoming))
    }

    func testInvalidDraftsRemainEditableAndBlockNavigation() throws {
        XCTAssertTrue(monthly.beginFocus())
        XCTAssertFalse(monthly.saveDraft())
        XCTAssertNotNil(monthly.draft)
        XCTAssertFalse(monthly.select(ReviewMonth(year: 2026, month: 12)))
        XCTAssertFalse(monthly.beginSummary())
        XCTAssertFalse(monthly.export(to: directory.appendingPathComponent("draft.md")))

        XCTAssertTrue(monthly.chooseFocusEpisode(second.id))
        guard case .focus(var value, _) = monthly.draft else { return XCTFail("Expected focus draft") }
        value.title = "Listen again"
        monthly.draft = .focus(value, timestamp: "20:00")
        XCTAssertFalse(monthly.saveDraft())
        monthly.draft = .focus(value, timestamp: "invalid")
        XCTAssertFalse(monthly.saveDraft())
        monthly.draft = .focus(value, timestamp: "2:05")
        XCTAssertTrue(monthly.saveDraft())
        XCTAssertEqual(monthly.review.focus.first?.source?.timestamp, 125)

        XCTAssertTrue(monthly.beginFocus())
        guard case .focus(var duplicate, _) = monthly.draft else { return XCTFail("Expected focus draft") }
        duplicate.title = "LISTEN AGAIN"
        monthly.draft = .focus(duplicate, timestamp: "0:00")
        XCTAssertFalse(monthly.saveDraft())
        monthly.cancelDraft()

        XCTAssertTrue(monthly.beginSummary())
        guard case .summary(var summary) = monthly.draft else { return XCTFail("Expected summary") }
        summary.nextTarget = 0
        monthly.draft = .summary(summary)
        XCTAssertFalse(monthly.saveDraft())
        monthly.cancelDraft()
        XCTAssertEqual(monthly.review.nextTarget, 10)

        let unlinked = try XCTUnwrap(addFocus("No episode needed"))
        XCTAssertFalse(monthly.createAction(for: unlinked))
    }

    func testFocusLimitRejectsAdditionalItems() throws {
        var state = MonthlyReviewState()
        var value = MonthlyActionReview(month: monthly.currentMonth)
        value.focus = (1...20).map { MonthlyFocus(title: "Focus \($0)") }
        try state.put(value)
        try monthlyStore().save(state)
        monthly.reload()
        XCTAssertFalse(monthly.beginFocus())
        let id = try seed("Another action")
        XCTAssertFalse(monthly.carryForward([id], reschedule: true))
        XCTAssertNil(actions.saved.items.first(where: { $0.id == id })?.due)
        XCTAssertEqual(monthly.review.focus.count, 20)
    }

    func testCarryForwardAddsFocusAndSchedulesNextMonth() throws {
        let a = try seed("Plan this", repeats: .monthly)
        let b = try seed("Leave this", track: second)
        let c = try seed("Finish this")
        XCTAssertTrue(monthly.carryForward([a], reschedule: false))
        XCTAssertEqual(monthly.review.focus.first?.linkedActionID, a)
        XCTAssertEqual(actions.saved.items.first(where: { $0.id == a })?.due, PodcastActionDay(clock))

        XCTAssertTrue(monthly.carryForward([a], reschedule: true))
        XCTAssertEqual(monthly.review.focus.count, 1)
        let scheduled = try XCTUnwrap(actions.saved.items.first { $0.id == a })
        XCTAssertEqual(scheduled.due, PodcastActionDay(year: 2027, month: 2, day: 1))
        XCTAssertEqual(scheduled.repeatAnchor, 1)
        XCTAssertNil(actions.saved.items.first(where: { $0.id == b })?.due)

        XCTAssertTrue(monthly.completeAction(c))
        XCTAssertEqual(monthly.snapshot.completed.map(\.id), [c])
        XCTAssertFalse(monthly.completeAction(c))
        XCTAssertFalse(monthly.carryForward([], reschedule: false))
        XCTAssertFalse(monthly.carryForward([c], reschedule: true))

        let old = try seed("Old action", created: date(2026, 11, 20))
        XCTAssertTrue(monthly.select(ReviewMonth(year: 2026, month: 11)))
        XCTAssertTrue(monthly.carryForward([old], reschedule: true))
        XCTAssertEqual(actions.saved.items.first(where: { $0.id == old })?.due, PodcastActionDay(clock))
    }

    func testTrendsCompareSixMonthsAcrossYearBoundary() throws {
        try seed("November", created: date(2026, 11, 10), completed: date(2026, 11, 10))
        try seed("December", created: date(2026, 12, 10), completed: date(2026, 12, 10))
        try seed("January one", completed: clock)
        try seed("January two", track: second, completed: clock)
        try seed("Open")
        try saveWeek(date(2027, 1, 4), reflections: [try reflection(impact: 5)])

        let trends = monthly.trends
        XCTAssertEqual(trends.count, 6)
        XCTAssertEqual(trends.first?.month, ReviewMonth(year: 2026, month: 8))
        XCTAssertEqual(trends.last?.month, ReviewMonth(year: 2027, month: 1))
        XCTAssertEqual(trends.map(\.completed), [0, 0, 0, 1, 1, 2])
        XCTAssertEqual(trends.last?.carriedOver, 1)
        XCTAssertEqual(trends.last?.averageImpact, 5)
        XCTAssertEqual(trends[2].carriedOver, 0)
    }

    func testFinalizingPreservesActionsAndWeeklyReflectionsUntilReopened() throws {
        XCTAssertFalse(monthly.finalize())
        let done = try seed("Done", completed: clock)
        try saveWeek(date(2027, 1, 4), challenges: "Lack of sleep", reflections: [try reflection(text: "Original reflection")])
        writeSummary()
        XCTAssertTrue(monthly.finalize(), monthly.errorText ?? "")
        let frozen = monthly.snapshot
        XCTAssertTrue(monthly.review.isFinalized)
        XCTAssertFalse(monthly.beginSummary())
        XCTAssertFalse(monthly.beginFocus())
        XCTAssertFalse(monthly.finalize())

        XCTAssertTrue(actions.delete([done]))
        try saveWeek(date(2027, 1, 4), challenges: "Changed challenge")
        XCTAssertEqual(monthly.snapshot, frozen)
        XCTAssertTrue(monthly.hasChangedSinceFinalizing)

        let reopened = MonthlyActionReviewModel()
        reopened.attach(monthlyStore())
        reopened.open(player: player)
        XCTAssertEqual(reopened.snapshot, frozen)

        XCTAssertTrue(monthly.reopen())
        XCTAssertTrue(monthly.snapshot.completed.isEmpty)
        XCTAssertFalse(monthly.hasChangedSinceFinalizing)
        XCTAssertFalse(monthly.reopen())
        XCTAssertTrue(monthly.undo())
        XCTAssertEqual(monthly.snapshot, frozen)
    }

    func testPlaybackUsesSavedEpisodeMomentAndRejectsMissingSources() throws {
        let id = try seed("Listen again", track: second, completed: clock)
        XCTAssertTrue(player.playFromLibrary(trackID: second.id))
        XCTAssertTrue(player.seek(to: 260))
        XCTAssertTrue(monthly.beginFocus())
        XCTAssertFalse(monthly.chooseFocusEpisode(first.id, useCurrentMoment: true))
        XCTAssertTrue(monthly.chooseFocusEpisode(second.id, useCurrentMoment: true))
        guard case .focus(var focus, let time) = monthly.draft else { return XCTFail("Expected focus draft") }
        focus.title = "Replay science explanation"
        monthly.draft = .focus(focus, timestamp: time)
        XCTAssertTrue(monthly.saveDraft())
        XCTAssertTrue(actions.delete([id]))

        XCTAssertTrue(player.playFromLibrary(trackID: first.id))
        let source = try XCTUnwrap(monthly.review.focus.first?.source)
        XCTAssertTrue(monthly.play(source))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 260, accuracy: 0.01)

        var missing = source
        missing.trackID = UUID()
        XCTAssertFalse(monthly.play(missing))
        missing = source
        missing.timestamp = 1_000
        XCTAssertFalse(monthly.play(missing))
        XCTAssertNotNil(monthly.errorText)
    }

    func testOpeningFromWeekSelectsRequestedMonthAndKeepsDraft() {
        let december = ReviewMonth(year: 2026, month: 12)
        monthly.open(player: player, month: december)
        XCTAssertEqual(monthly.selectedMonth, december)
        XCTAssertTrue(monthly.beginSummary())
        monthly.open(player: player, month: monthly.currentMonth)
        XCTAssertEqual(monthly.selectedMonth, december)
        monthly.cancelDraft()
        monthly.open(player: player, month: ReviewMonth(year: 2028, month: 1))
        XCTAssertEqual(monthly.selectedMonth, monthly.currentMonth)
    }

    func testCorruptStorageBlocksWritesAndRestoresPreviousBackup() throws {
        writeSummary("First reflection")
        writeSummary("Second reflection")
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: monthlyStore().fileURL)
        monthly.reload()
        XCTAssertTrue(monthly.loadFailed)
        XCTAssertFalse(monthly.beginSummary())
        XCTAssertFalse(monthly.finalize())
        XCTAssertFalse(monthly.export(to: directory.appendingPathComponent("blocked.md")))
        XCTAssertEqual(try Data(contentsOf: monthlyStore().fileURL), corrupt)

        XCTAssertTrue(monthly.recover())
        XCTAssertFalse(monthly.loadFailed)
        XCTAssertEqual(monthly.review.reflection, "First reflection")
        let archives = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("monthly.json.corrupt-") }
        XCTAssertEqual(archives.count, 1)
        let archive = try XCTUnwrap(archives.first)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(archive)), corrupt)
        XCTAssertFalse(monthly.recover())
    }

    func testInvalidPersistedMonthWithoutBackupStartsFreshAndKeepsArchive() throws {
        var invalid = MonthlyReviewState()
        var review = MonthlyActionReview(month: monthly.currentMonth)
        review.nextTarget = 0
        invalid.reviews = [review]
        try JSONEncoder().encode(invalid).write(to: monthlyStore().fileURL)
        monthly.reload()
        XCTAssertTrue(monthly.loadFailed)
        XCTAssertTrue(monthly.recover())
        XCTAssertEqual(monthly.saved, MonthlyReviewState())
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .contains { $0.hasPrefix("monthly.json.corrupt-") })
    }

    func testFailedSavePreservesStateAndDraft() throws {
        writeSummary()
        XCTAssertTrue(monthly.beginSummary())
        guard case .summary(var value) = monthly.draft else { return XCTFail("Expected summary") }
        value.reflection = "Unsaved"
        monthly.draft = .summary(value)
        let file = monthlyStore().fileURL
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let before = monthly.saved
        let undoCount = monthly.undoStack.count
        XCTAssertFalse(monthly.saveDraft())
        XCTAssertEqual(monthly.saved, before)
        XCTAssertEqual(monthly.undoStack.count, undoCount)
        XCTAssertNotNil(monthly.draft)
        XCTAssertNotNil(monthly.errorText)
    }

    func testUnreadableSourceDataPreventsFinalizingIncompleteMonth() throws {
        writeSummary()
        try Data("broken".utf8).write(to: directory.appendingPathComponent("reviews.json"))
        reviews.reload()
        XCTAssertTrue(reviews.loadFailed)
        XCTAssertFalse(monthly.finalize())
        XCTAssertFalse(monthly.review.isFinalized)
        XCTAssertFalse(monthly.export(to: directory.appendingPathComponent("blocked.md")))
    }

    func testMarkdownExportIncludesMonthComparisonPlansAndProtectsAudio() throws {
        try seed("December action", created: date(2026, 12, 10), completed: date(2026, 12, 10))
        try seed("Send *notes*", completed: clock)
        let open = try seed("Continue practice", track: second)
        try saveWeek(
            date(2027, 1, 4),
            challenges: "Too many meetings",
            reflections: [try reflection(text: "Helped me focus", impact: 4)]
        )
        writeSummary("Finished important work", target: 12)
        XCTAssertTrue(monthly.carryForward([open], reschedule: false))
        XCTAssertTrue(monthly.finalize())

        let url = directory.appendingPathComponent("monthly.md")
        XCTAssertTrue(monthly.export(to: url), monthly.errorText ?? "")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("# Monthly Action Review: January 2027"))
        XCTAssertTrue(text.contains("Status: Finalized"))
        XCTAssertTrue(text.contains("## Compared with December 2026"))
        XCTAssertTrue(text.contains("- [x] **Send \\*notes\\*** at 1:30"))
        XCTAssertTrue(text.contains("- [ ] **Continue practice**"))
        XCTAssertTrue(text.contains("Helped me focus"))
        XCTAssertTrue(text.contains("Too many meetings"))
        XCTAssertTrue(text.contains("## Plan for February 2027"))
        XCTAssertTrue(text.contains("Completion goal: 12 actions"))
        XCTAssertFalse(monthly.export(to: directory.appendingPathComponent("monthly.txt")))

        let audio = AudioTrack(url: directory.appendingPathComponent("recording.md"), title: "Recording", duration: 100, kind: .podcast)
        let other = PlayerViewModel(
            library: [audio],
            controller: PlaybackController(playlist: Playlist(tracks: [audio], currentTrackID: audio.id), engine: StubAudioEngine())
        )
        other.monthlyActionReview.attach(monthlyStore())
        other.monthlyActionReview.open(player: other)
        try Data("audio".utf8).write(to: audio.url)
        XCTAssertFalse(other.monthlyActionReview.export(to: audio.url))
        XCTAssertEqual(try Data(contentsOf: audio.url), Data("audio".utf8))
    }

    func testLauncherFindsMonthlyActionReview() {
        let matches = ToolLauncher.search(query: "Monthly Action Review")
        XCTAssertTrue(matches.contains { $0.tool == .monthlyActionReview })
        XCTAssertEqual(ToolLauncher.entries.filter { $0.tool == .monthlyActionReview }.count, 1)
    }
}
