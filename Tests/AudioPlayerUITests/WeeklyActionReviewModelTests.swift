import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class WeeklyActionReviewModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var clock: Date!

    private var reviews: WeeklyActionReviewModel { player.weeklyActionReview }
    private var actions: PodcastActionModel { player.podcastActions }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("weekly-review-\(UUID().uuidString)", isDirectory: true)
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
        repeats: PodcastActionRepeat = .never
    ) throws -> UUID {
        let createdAt = created ?? clock!
        var state = actions.saved
        let item = PodcastActionItem(
            title: title,
            source: try PodcastGlossarySource(track: track ?? first, timestamp: 90),
            priority: priority,
            due: repeats == .never ? nil : PodcastActionDay(createdAt),
            repeats: repeats,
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

    private func reflect(
        track: AudioTrack? = nil,
        text: String = "The morning routine helped",
        impact: Int = 4,
        nextStep: String = "",
        outcome: WeeklyReviewOutcome = .applied
    ) throws {
        let episode: AudioTrack = track ?? first
        XCTAssertTrue(reviews.beginEpisode(trackID: episode.id), reviews.errorText ?? "")
        guard case .episode(var value) = reviews.draft else {
            XCTFail("Expected an episode reflection")
            return
        }
        value.reflection = text
        value.impact = impact
        value.nextStep = nextStep
        value.outcome = outcome
        reviews.draft = .episode(value)
        XCTAssertTrue(reviews.saveDraft(), reviews.errorText ?? "")
    }

    private func writeSummary(wins: String = "Built a habit", focus: String = "Keep practicing", goal: Int = 2) {
        XCTAssertTrue(reviews.beginSummary(), reviews.errorText ?? "")
        guard case .summary(var value) = reviews.draft else {
            XCTFail("Expected a weekly summary")
            return
        }
        value.wins = wins
        value.nextFocus = focus
        value.goal = goal
        reviews.draft = .summary(value)
        XCTAssertTrue(reviews.saveDraft(), reviews.errorText ?? "")
    }

    func testWeeksRunMondayThroughSundayAcrossYearsAndDaylightSaving() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let sunday = PodcastActionDay(year: 2027, month: 1, day: 3).date(calendar: calendar)
        let week = ReviewWeek(sunday, calendar: calendar)
        XCTAssertEqual(week.start, PodcastActionDay(year: 2026, month: 12, day: 28))
        XCTAssertEqual(week.end, PodcastActionDay(year: 2027, month: 1, day: 3))
        XCTAssertTrue(week.isValid)

        let monday = PodcastActionDay(year: 2027, month: 1, day: 4).date(calendar: calendar)
        XCTAssertEqual(ReviewWeek(monday, calendar: calendar), week.offset(by: 1))

        let spring = ReviewWeek(PodcastActionDay(year: 2027, month: 3, day: 14).date(calendar: calendar), calendar: calendar)
        XCTAssertEqual(spring.start.text, "2027-03-08")
        XCTAssertEqual(spring.end.text, "2027-03-14")
        XCTAssertEqual(spring.offset(by: 1).start.text, "2027-03-15")

        let midnight = calendar.startOfDay(for: monday)
        XCTAssertEqual(ReviewWeek(midnight.addingTimeInterval(-1), calendar: calendar), week)
        XCTAssertEqual(ReviewWeek(midnight, calendar: calendar), week.offset(by: 1))
    }

    func testWeeklySnapshotSeparatesCompletedCarriedDismissedAndFutureActions() throws {
        let previous = try seed("Previous completion", created: date(2026, 12, 28), completed: date(2027, 1, 3))
        let done = try seed("Completed this week", created: date(2026, 12, 30), completed: date(2027, 1, 4))
        let open = try seed("Still open", created: date(2027, 1, 5), priority: .low)
        let urgent = try seed("Urgent carry over", track: second, created: date(2027, 1, 5), priority: .urgent)
        let dismissed = try seed("Dismissed", status: .dismissed)
        let future = try seed("Future", created: date(2027, 1, 11))

        let data = reviews.snapshot
        XCTAssertEqual(data.completed.map(\.id), [done])
        XCTAssertEqual(data.carriedOver.map(\.id), [urgent, open])
        XCTAssertEqual(data.completionRate, 1.0 / 3.0, accuracy: 0.001)
        XCTAssertFalse((data.completed + data.carriedOver).contains { [previous, dismissed, future].contains($0.id) })
    }

    func testHistoricalWeekRetainsActionsCompletedLater() throws {
        let id = try seed("Finish later", created: date(2026, 12, 29), completed: date(2027, 1, 5))
        let current = reviews.currentWeek
        XCTAssertTrue(reviews.select(current.offset(by: -1)))
        XCTAssertEqual(reviews.snapshot.carriedOver.map(\.id), [id])
        XCTAssertTrue(reviews.snapshot.completed.isEmpty)
        XCTAssertTrue(reviews.openCarryOver.isEmpty)
        XCTAssertFalse(reviews.carryForward([id], reschedule: true))

        XCTAssertTrue(reviews.select(current))
        XCTAssertEqual(reviews.snapshot.completed.map(\.id), [id])
        XCTAssertFalse(reviews.select(current.offset(by: 1)))
        XCTAssertEqual(reviews.selectedWeek, current)
    }

    func testEpisodeReflectionsPersistUpdateAndDeleteWithUndo() throws {
        XCTAssertTrue(player.seek(to: 125))
        XCTAssertTrue(reviews.beginEpisode(trackID: first.id, useCurrentMoment: true))
        guard case .episode(var value) = reviews.draft else { return XCTFail("Expected reflection draft") }
        XCTAssertEqual(value.source.timestamp, 125)
        value.reflection = "  Tried the technique  "
        value.impact = 5
        reviews.draft = .episode(value)
        XCTAssertTrue(reviews.saveDraft())

        try reflect(track: second, text: "Could not find time", impact: 1, outcome: .blocked)
        XCTAssertEqual(reviews.review.reflections.count, 2)
        XCTAssertEqual(try XCTUnwrap(reviews.review.averageImpact), 3, accuracy: 0.001)

        try reflect(text: "Worked even better", impact: 3)
        XCTAssertEqual(reviews.review.reflections.count, 2)
        XCTAssertEqual(reviews.review.reflections.first?.reflection, "Worked even better")
        XCTAssertEqual(reviews.review.reflections.first?.source.timestamp, 125)

        let reopened = WeeklyActionReviewModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.saved, reviews.saved)

        XCTAssertTrue(reviews.deleteReflection(second.id))
        XCTAssertEqual(reviews.review.reflections.count, 1)
        XCTAssertTrue(reviews.undo())
        XCTAssertEqual(reviews.review.reflections.count, 2)
        XCTAssertFalse(reviews.deleteReflection(UUID()))
    }

    func testInvalidDraftsRemainEditableAndBlockNavigation() throws {
        XCTAssertTrue(reviews.beginEpisode(trackID: first.id))
        XCTAssertFalse(reviews.saveDraft())
        XCTAssertNotNil(reviews.draft)
        XCTAssertFalse(reviews.select(reviews.currentWeek.offset(by: -1)))
        XCTAssertFalse(reviews.beginSummary())
        XCTAssertFalse(reviews.export(to: directory.appendingPathComponent("draft.md")))

        guard case .episode(var value) = reviews.draft else { return XCTFail("Expected reflection draft") }
        value.reflection = "Valid reflection"
        value.impact = 6
        reviews.draft = .episode(value)
        XCTAssertFalse(reviews.saveDraft())
        value.impact = 3
        value.nextStep = String(repeating: "a", count: 301)
        reviews.draft = .episode(value)
        XCTAssertFalse(reviews.saveDraft())
        reviews.cancelDraft()
        XCTAssertTrue(reviews.saved.reviews.isEmpty)

        XCTAssertTrue(reviews.beginSummary())
        guard case .summary(var summary) = reviews.draft else { return XCTFail("Expected summary draft") }
        summary.goal = 0
        reviews.draft = .summary(summary)
        XCTAssertFalse(reviews.saveDraft())
        reviews.cancelDraft()
        XCTAssertFalse(reviews.beginEpisode(trackID: UUID()))
        XCTAssertFalse(reviews.beginEpisode(trackID: second.id, useCurrentMoment: true))
    }

    func testFinalizingPreservesSnapshotAndReopeningUsesLatestActions() throws {
        XCTAssertFalse(reviews.finalize())
        let done = try seed("Done", completed: clock)
        let open = try seed("Open")
        writeSummary()
        XCTAssertTrue(reviews.finalize(), reviews.errorText ?? "")
        let frozen = reviews.snapshot
        XCTAssertTrue(reviews.review.isFinalized)
        XCTAssertFalse(reviews.beginSummary())
        XCTAssertFalse(reviews.beginEpisode(trackID: first.id))
        XCTAssertFalse(reviews.carryForward([open], reschedule: false))

        XCTAssertTrue(actions.delete([done]))
        XCTAssertTrue(actions.toggleCompletion(open))
        XCTAssertEqual(reviews.snapshot, frozen)
        XCTAssertTrue(reviews.hasChangedSinceFinalizing)

        let reopened = WeeklyActionReviewModel()
        reopened.attach(store())
        reopened.open(player: player)
        XCTAssertEqual(reopened.snapshot, frozen)

        XCTAssertTrue(reviews.reopen())
        XCTAssertEqual(reviews.snapshot.completed.map(\.id), [open])
        XCTAssertFalse(reviews.hasChangedSinceFinalizing)
        XCTAssertFalse(reviews.reopen())
    }

    func testCarryForwardPlansAndReschedulesWithoutChangingOtherActions() throws {
        let a = try seed("Plan this", created: date(2026, 12, 29))
        let b = try seed("Leave this", created: date(2026, 12, 29))
        XCTAssertTrue(reviews.select(reviews.currentWeek.offset(by: -1)))
        XCTAssertTrue(reviews.carryForward([a], reschedule: false))
        XCTAssertEqual(reviews.review.plannedCarryOver, [a])
        XCTAssertNil(actions.saved.items.first(where: { $0.id == a })?.due)

        XCTAssertTrue(reviews.carryForward([a], reschedule: true))
        XCTAssertEqual(reviews.review.plannedCarryOver, [a])
        XCTAssertEqual(actions.saved.items.first(where: { $0.id == a })?.due, PodcastActionDay(clock))
        XCTAssertNil(actions.saved.items.first(where: { $0.id == b })?.due)

        XCTAssertTrue(reviews.removeFromPlan(a))
        XCTAssertTrue(reviews.review.plannedCarryOver.isEmpty)
        XCTAssertFalse(reviews.carryForward([], reschedule: false))

        XCTAssertTrue(reviews.select(reviews.currentWeek))
        XCTAssertTrue(reviews.carryForward([b], reschedule: true))
        XCTAssertEqual(actions.saved.items.first(where: { $0.id == b })?.due, PodcastActionDay(year: 2027, month: 1, day: 11))
        XCTAssertTrue(reviews.completeAction(b))
        XCTAssertEqual(reviews.snapshot.completed.map(\.id), [b])
        XCTAssertFalse(reviews.completeAction(b))
    }

    func testMonthlyCarryOverUpdatesRepeatAnchorAndRejectsClosedActions() throws {
        let id = try seed("Monthly practice", repeats: .monthly)
        var state = actions.saved
        try state.scheduleCarryOver([id], from: reviews.currentWeek, now: clock)
        XCTAssertEqual(state.items[0].due, PodcastActionDay(year: 2027, month: 1, day: 11))
        XCTAssertEqual(state.items[0].repeatAnchor, 11)
        try state.setStatus(.dismissed, for: [id], now: clock)
        XCTAssertThrowsError(try state.scheduleCarryOver([id], from: reviews.currentWeek, now: clock))
    }

    func testFollowUpCreatesOneActionLinkedToReflection() throws {
        try reflect(impact: 5, nextStep: "Share the routine")
        XCTAssertTrue(reviews.createFollowUp(for: first.id), reviews.errorText ?? "")
        let item = try XCTUnwrap(actions.saved.items.first)
        XCTAssertEqual(item.title, "Share the routine")
        XCTAssertEqual(item.notes, "The morning routine helped")
        XCTAssertEqual(item.priority, .high)
        XCTAssertEqual(item.source.trackID, first.id)
        XCTAssertEqual(item.due, PodcastActionDay(year: 2027, month: 1, day: 11))
        XCTAssertEqual(reviews.review.reflections.first?.followUpActionID, item.id)
        XCTAssertFalse(reviews.createFollowUp(for: first.id))

        try reflect(text: "Updated reflection", impact: 5, nextStep: "Share the routine")
        XCTAssertEqual(reviews.review.reflections.first?.followUpActionID, item.id)
        XCTAssertEqual(actions.saved.items.count, 1)

        XCTAssertTrue(actions.delete([item.id]))
        XCTAssertTrue(reviews.createFollowUp(for: first.id))
        try reflect(track: second)
        XCTAssertFalse(reviews.createFollowUp(for: second.id))
    }

    func testTrendsAndStreaksAllowUnfinishedCurrentWeekAndBreakOnGaps() throws {
        try seed("Three weeks ago", created: date(2026, 12, 16), completed: date(2026, 12, 16))
        try seed("Two weeks ago", created: date(2026, 12, 23), completed: date(2026, 12, 23))
        try seed("Last week", created: date(2026, 12, 30), completed: date(2026, 12, 30))
        XCTAssertEqual(reviews.completionStreak, 3)
        XCTAssertEqual(reviews.trends.count, 8)
        XCTAssertEqual(reviews.trends.last?.week, reviews.currentWeek)
        XCTAssertEqual(reviews.trends.suffix(4).map(\.completed), [1, 1, 1, 0])

        try seed("This week", completed: clock)
        try reflect(impact: 4)
        writeSummary(goal: 1)
        XCTAssertEqual(reviews.completionStreak, 4)
        XCTAssertEqual(reviews.trends.last?.metGoal, true)
        XCTAssertEqual(reviews.trends.last?.averageImpact, 4)

        clock = date(2027, 1, 20)
        XCTAssertTrue(reviews.select(reviews.currentWeek))
        XCTAssertEqual(reviews.completionStreak, 0)
        XCTAssertEqual(reviews.saved.longestCompletionStreak(actions: actions.saved.items), 4)
    }

    func testReviewStreakCountsFinalizedWeeksAndPreviousFocusCanBeContinued() throws {
        let current = reviews.currentWeek
        XCTAssertFalse(reviews.usePreviousFocus())
        XCTAssertTrue(reviews.select(current.offset(by: -1)))
        writeSummary(focus: "Read every morning")
        XCTAssertTrue(reviews.finalize())
        XCTAssertTrue(reviews.select(current))
        XCTAssertEqual(reviews.reviewStreak, 1)
        XCTAssertTrue(reviews.usePreviousFocus())
        XCTAssertEqual(reviews.review.nextFocus, "Read every morning")
        XCTAssertFalse(reviews.usePreviousFocus())
        XCTAssertTrue(reviews.finalize())
        XCTAssertEqual(reviews.reviewStreak, 2)

        let previousID = try seed("Frozen result", completed: clock)
        XCTAssertEqual(reviews.snapshot.completed.count, 0)
        XCTAssertTrue(reviews.reopen())
        XCTAssertEqual(reviews.snapshot.completed.map(\.id), [previousID])
    }

    func testEpisodeGroupingSearchAndFilters() throws {
        try seed("Write notes", completed: clock)
        try seed("Run experiment", track: second)
        try reflect(text: "Very useful café discussion")

        XCTAssertEqual(reviews.episodes.map(\.source.episodeTitle), ["Learning Habits", "Science Weekly"])
        reviews.search = "CAFE useful"
        XCTAssertEqual(reviews.visibleEpisodes.map(\.id), [first.id])
        reviews.search = ""
        reviews.episodeFilter = .unreviewed
        XCTAssertEqual(reviews.visibleEpisodes.map(\.id), [second.id])
        reviews.episodeFilter = .reviewed
        XCTAssertEqual(reviews.visibleEpisodes.map(\.id), [first.id])
        reviews.episodeFilter = .carriedOver
        XCTAssertEqual(reviews.visibleEpisodes.map(\.id), [second.id])
        reviews.search = "nothing matches"
        XCTAssertTrue(reviews.visibleEpisodes.isEmpty)
    }

    func testPlaybackUsesSavedReflectionAfterActionDeletion() throws {
        let id = try seed("Listen again", track: second, completed: clock)
        XCTAssertTrue(player.playFromLibrary(trackID: second.id))
        XCTAssertTrue(player.seek(to: 260))
        XCTAssertTrue(reviews.beginEpisode(trackID: second.id, useCurrentMoment: true))
        guard case .episode(var value) = reviews.draft else { return XCTFail("Expected reflection draft") }
        value.reflection = "Return to this explanation"
        reviews.draft = .episode(value)
        XCTAssertTrue(reviews.saveDraft())
        XCTAssertTrue(actions.delete([id]))

        XCTAssertTrue(player.playFromLibrary(trackID: first.id))
        let source = try XCTUnwrap(reviews.review.reflections.first?.source)
        XCTAssertTrue(reviews.play(source))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 260, accuracy: 0.01)

        var missing = source
        missing.trackID = UUID()
        XCTAssertFalse(reviews.play(missing))
        XCTAssertNotNil(reviews.errorText)
        missing = source
        missing.timestamp = 1_000
        XCTAssertFalse(reviews.play(missing))
    }

    func testCorruptStorageBlocksWritesAndRestoresPreviousBackup() throws {
        try reflect(text: "First reflection")
        try reflect(text: "Second reflection")
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: store().fileURL)
        reviews.reload()
        XCTAssertTrue(reviews.loadFailed)
        XCTAssertFalse(reviews.beginSummary())
        XCTAssertFalse(reviews.finalize())
        XCTAssertFalse(reviews.export(to: directory.appendingPathComponent("blocked.md")))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)

        XCTAssertTrue(reviews.recover())
        XCTAssertFalse(reviews.loadFailed)
        XCTAssertEqual(reviews.review.reflections.first?.reflection, "First reflection")
        let archives = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("reviews.json.corrupt-") }
        XCTAssertEqual(archives.count, 1)
        let archive = try XCTUnwrap(archives.first)
        XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(archive)), corrupt)
        XCTAssertFalse(reviews.recover())
    }

    func testInvalidPersistedReviewWithoutBackupStartsFreshAndKeepsArchive() throws {
        var invalid = WeeklyReviewState()
        var review = WeeklyActionReview(week: reviews.currentWeek)
        review.goal = 0
        invalid.reviews = [review]
        let data = try JSONEncoder().encode(invalid)
        try data.write(to: store().fileURL)
        reviews.reload()
        XCTAssertTrue(reviews.loadFailed)
        XCTAssertTrue(reviews.recover())
        XCTAssertEqual(reviews.saved, WeeklyReviewState())
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .contains { $0.hasPrefix("reviews.json.corrupt-") })
    }

    func testFailedSavePreservesStateAndDraft() throws {
        try reflect()
        XCTAssertTrue(reviews.beginSummary())
        guard case .summary(var value) = reviews.draft else { return XCTFail("Expected summary draft") }
        value.wins = "Unsaved"
        reviews.draft = .summary(value)
        let file = store().fileURL
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let before = reviews.saved
        let undoCount = reviews.undoStack.count
        XCTAssertFalse(reviews.saveDraft())
        XCTAssertEqual(reviews.saved, before)
        XCTAssertEqual(reviews.undoStack.count, undoCount)
        XCTAssertNotNil(reviews.draft)
        XCTAssertNotNil(reviews.errorText)
    }

    func testMarkdownExportIncludesWeeklyResultsAndProtectsAudio() throws {
        try seed("Send *notes*", completed: clock)
        let open = try seed("Continue practice", track: second)
        try reflect(text: "Helped me focus", impact: 4, nextStep: "Repeat tomorrow")
        writeSummary(wins: "Finished the first task", focus: "Practice daily")
        XCTAssertTrue(reviews.carryForward([open], reschedule: false))
        XCTAssertTrue(reviews.finalize())

        let url = directory.appendingPathComponent("review.md")
        XCTAssertTrue(reviews.export(to: url), reviews.errorText ?? "")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("# Weekly Action Review: 2027-01-04 to 2027-01-10"))
        XCTAssertTrue(text.contains("Status: Finalized"))
        XCTAssertTrue(text.contains("- [x] **Send \\*notes\\*** at 1:30"))
        XCTAssertTrue(text.contains("- [ ] **Continue practice**"))
        XCTAssertTrue(text.contains("planned for next week"))
        XCTAssertTrue(text.contains("Impact: 4/5"))
        XCTAssertTrue(text.contains("Helped me focus"))
        XCTAssertTrue(text.contains("Practice daily"))
        XCTAssertFalse(reviews.export(to: directory.appendingPathComponent("review.txt")))

        let audio = AudioTrack(url: directory.appendingPathComponent("recording.md"), title: "Recording", duration: 100, kind: .podcast)
        let other = PlayerViewModel(
            library: [audio],
            controller: PlaybackController(playlist: Playlist(tracks: [audio], currentTrackID: audio.id), engine: StubAudioEngine())
        )
        other.weeklyActionReview.attach(store())
        other.weeklyActionReview.open(player: other)
        try Data("audio".utf8).write(to: audio.url)
        XCTAssertFalse(other.weeklyActionReview.export(to: audio.url))
        XCTAssertEqual(try Data(contentsOf: audio.url), Data("audio".utf8))
    }

    func testLauncherFindsWeeklyActionReview() {
        let matches = ToolLauncher.search(query: "Weekly Action Review")
        XCTAssertTrue(matches.contains { $0.tool == .weeklyActionReview })
        XCTAssertEqual(ToolLauncher.entries.filter { $0.tool == .weeklyActionReview }.count, 1)
    }
}
