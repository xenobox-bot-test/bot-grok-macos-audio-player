import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ShadowingCoachingGoalsTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var engine: StubAudioEngine!
    private var player: PlayerViewModel!
    private var turns: [SpeakerTurn] = []
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private var shadowing: SpeakerShadowingModel { player.speakerShadowing }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("speaker-shadowing-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Interview", duration: 300, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Panel", duration: 300, kind: .podcast)
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: engine)
        )
        turns = [
            SpeakerTurn(trackID: first.id, speaker: "Alice", start: 10, end: 15, text: "Good morning everyone."),
            SpeakerTurn(trackID: first.id, speaker: "Bob", start: 15, end: 20, text: "Hello."),
            SpeakerTurn(trackID: first.id, speaker: "Alice", start: 30, end: 90, text: "A long explanation."),
            SpeakerTurn(trackID: second.id, speaker: "Ali", start: 20, end: 26, text: "Let us continue."),
            SpeakerTurn(trackID: second.id, speaker: "Alice", start: 40, end: 44, text: "See you next time.")
        ]
        try saveMap(turns)
        XCTAssertTrue(player.speakerSearch.saveAlias(name: "Alice", aliasesText: "Ali"))
        shadowing.playback.automaticMonitoring = false
        shadowing.now = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        clock = calendar.date(from: DateComponents(year: 2027, month: 1, day: 15, hour: 12))!
        shadowing.reviewCalendar = calendar
        shadowing.attach(store())
        shadowing.open(player: player)
    }

    override func tearDown() async throws {
        shadowing.close()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<SpeakerShadowingState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("speaker-shadowing.json"))
    }

    private func saveMap(_ values: [SpeakerTurn]) throws {
        var state = SpeakerMapState()
        state.turns = values
        let mapStore = StudyFileStore<SpeakerMapState>(fileURL: directory.appendingPathComponent("speaker-map.json"))
        try mapStore.save(state)
        player.speakerMap.attach(mapStore)
    }

    private func createDeck(limit: Int = 20) {
        XCTAssertTrue(
            shadowing.createDeck(name: "Daily Practice", speaker: "Alice", maximumDuration: 30, limit: limit),
            shadowing.storage.errorText ?? ""
        )
    }

    private func card(_ deckIndex: Int, _ turnIndex: Int) -> ShadowingCard? {
        shadowing.storage.saved.decks[deckIndex].cards.first { $0.id == turns[turnIndex].id }
    }

    private func key(_ deckIndex: Int, _ turnIndex: Int) -> ShadowingReviewKey {
        ShadowingReviewKey(deckID: shadowing.storage.saved.decks[deckIndex].id, cardID: turns[turnIndex].id)
    }

    private func createTwoDecks() {
        createDeck()
        XCTAssertTrue(shadowing.createDeck(name: "Bob Practice", speaker: "Bob", maximumDuration: 30, limit: 20))
    }


    private func practice(_ deckIndex: Int, _ turnIndex: Int, _ rating: ShadowingRating) {
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[deckIndex].id))
        XCTAssertTrue(shadowing.start(cardID: turns[turnIndex].id), shadowing.storage.errorText ?? "")
        XCTAssertTrue(shadowing.rate(rating), shadowing.storage.errorText ?? "")
        shadowing.stop()
    }

    private func prepareCards() {
        createTwoDecks()
        practice(0, 0, .again)
        practice(0, 3, .hard)
        practice(1, 1, .hard)
        practice(0, 4, .hard)
    }

    @discardableResult
    private func save(
        _ text: String,
        deck: Int = 0,
        turn: Int,
        focus: ShadowingCoachingFocus = .pronunciation
    ) -> Bool {
        let target = key(deck, turn)
        let current = shadowing.storage.saved.reviewCard(target)
        return shadowing.saveCoachingNote(
            text,
            focus: focus,
            for: target,
            expectedTurn: current?.turn ?? turns[turn],
            expectedNote: current?.coachingNote
        )
    }


    private func advance(_ seconds: TimeInterval = 60) {
        clock = clock.addingTimeInterval(seconds)
    }

    private func comparison(_ deck: Int = 0, _ turn: Int = 0) throws -> ShadowingCoachingRevisionComparison {
        let target = key(deck, turn)
        let report = try shadowing.learningReport().coachingImpact
        if let current = report.cards.first(where: { $0.id == target }) {
            return current.revisions
        }
        return try XCTUnwrap(report.deletedRevisionCards.first(where: { $0.id == target })).comparison
    }

    private func revision(_ index: Int = 0, deck: Int = 0, turn: Int = 0) throws -> ShadowingCoachingRevision {
        let revisions = try XCTUnwrap(card(deck, turn)?.coachingRevisions)
        return try XCTUnwrap(revisions.indices.contains(index) ? revisions[index] : nil)
    }

    @discardableResult
    private func restore(_ value: ShadowingCoachingRevision, deck: Int = 0, turn: Int = 0) -> Bool {
        let current = card(deck, turn)
        return shadowing.restoreCoachingRevision(
            value,
            for: key(deck, turn),
            expectedTurn: current?.turn ?? turns[turn],
            expectedNote: current?.coachingNote
        )
    }

    @discardableResult
    private func removeNote(deck: Int = 0, turn: Int = 0) -> Bool {
        shadowing.deleteCoachingNote(for: key(deck, turn), expectedNote: card(deck, turn)?.coachingNote)
    }


    private func scenario(
        deck: Int = 0,
        turn: Int,
        previous: String = "Earlier cue.",
        current: String = "Current cue.",
        previousRatings: [ShadowingRating] = [.good, .good],
        currentRatings: [ShadowingRating] = [.hard, .good],
        previousFocus: ShadowingCoachingFocus = .pronunciation,
        currentFocus: ShadowingCoachingFocus = .rhythm
    ) {
        advance()
        XCTAssertTrue(save(previous, deck: deck, turn: turn, focus: previousFocus))
        for rating in previousRatings {
            advance()
            practice(deck, turn, rating)
        }
        advance()
        XCTAssertTrue(save(current, deck: deck, turn: turn, focus: currentFocus))
        for rating in currentRatings {
            advance()
            practice(deck, turn, rating)
        }
    }

    private func options(_ body: (inout ShadowingCoachingRecoveryPreferences) -> Void) {
        var value = shadowing.coachingImpactPreferences.recovery ?? ShadowingCoachingRecoveryPreferences()
        body(&value)
        XCTAssertTrue(shadowing.saveCoachingRecoveryPreferences(value), shadowing.storage.errorText ?? "")
    }


    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) throws -> Date {
        try XCTUnwrap(shadowing.reviewCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
    }

    private func createGoal(_ goal: ShadowingCoachingGoal) {
        XCTAssertTrue(shadowing.saveCoachingGoal(goal), shadowing.storage.errorText ?? "")
    }

    func testWeeklyGoalCountsOnlyMatchingCoachingPractice() throws {
        createTwoDecks()
        practice(0, 0, .good)
        XCTAssertTrue(save("Clear vowels.", turn: 0, focus: .pronunciation))
        advance()
        practice(0, 0, .good)
        advance()
        practice(0, 0, .hard)
        XCTAssertTrue(save("Pause between phrases.", turn: 0, focus: .rhythm))
        advance()
        practice(0, 0, .easy)

        let pronunciation = ShadowingCoachingGoal(
            name: "Pronunciation",
            focus: .pronunciation,
            targetAttempts: 2,
            targetSuccesses: 1,
            targetDays: 1,
            dailyMinimum: 2
        )
        let all = ShadowingCoachingGoal(name: "All coaching", targetAttempts: 10, targetSuccesses: 5, targetDays: 3)
        createGoal(pronunciation)
        createGoal(all)

        let firstReport = try shadowing.coachingGoalReport(pronunciation)
        XCTAssertEqual(firstReport.score.attempts, 2)
        XCTAssertEqual(firstReport.score.successes, 1)
        XCTAssertEqual(firstReport.practiceDays, 1)
        XCTAssertTrue(firstReport.isComplete)
        XCTAssertEqual(firstReport.days.count, 7)

        let allReport = try shadowing.coachingGoalReport(all)
        XCTAssertEqual(allReport.score.attempts, 3)
        XCTAssertEqual(allReport.score.successes, 2)
        XCTAssertFalse(allReport.isComplete)
        XCTAssertEqual(allReport.remainingAttempts, 7)
    }

    func testStreaksPreserveRestDaysAndAllowTodayToFinish() throws {
        createDeck()
        clock = try date(2027, 1, 14)
        XCTAssertTrue(save("Clear vowels.", turn: 0))
        advance()
        practice(0, 0, .good)
        clock = try date(2027, 1, 15)
        practice(0, 0, .hard)
        clock = try date(2027, 1, 17)
        practice(0, 0, .easy)

        let goal = ShadowingCoachingGoal(name: "Streak", restWeekdays: [7])
        createGoal(goal)
        clock = try date(2027, 1, 18)
        var report = try shadowing.coachingGoalReport(goal)
        XCTAssertEqual(report.currentStreak, 3)
        XCTAssertEqual(report.longestStreak, 3)

        clock = try date(2027, 1, 19)
        report = try shadowing.coachingGoalReport(goal)
        XCTAssertEqual(report.currentStreak, 0)
        XCTAssertEqual(report.longestStreak, 3)

        var noRest = goal
        noRest.restWeekdays = []
        XCTAssertTrue(shadowing.saveCoachingGoal(noRest, expected: goal))
        clock = try date(2027, 1, 18)
        report = try shadowing.coachingGoalReport(noRest)
        XCTAssertEqual(report.currentStreak, 1)
        XCTAssertEqual(report.longestStreak, 2)
    }

    func testMonthlyReportUsesCalendarAndPreviousPeriod() throws {
        createDeck()
        clock = try date(2027, 1, 31, hour: 20)
        XCTAssertTrue(save("Clear vowels.", turn: 0))
        advance()
        practice(0, 0, .good)
        clock = try date(2027, 2, 1)
        practice(0, 0, .hard)
        advance()
        practice(0, 0, .good)

        let goal = ShadowingCoachingGoal(
            name: "February",
            period: .monthly,
            targetAttempts: 10,
            targetSuccesses: 5,
            targetDays: 10
        )
        createGoal(goal)
        let current = try shadowing.coachingGoalReport(goal)
        XCTAssertEqual(current.days.count, 28)
        XCTAssertEqual(current.score.attempts, 2)
        XCTAssertEqual(current.previousScore.attempts, 1)
        XCTAssertEqual(current.periodText(calendar: shadowing.reviewCalendar), "2027-02-01 to 2027-02-28")
        XCTAssertEqual(current.currentStreak, 2)

        let previous = try shadowing.coachingGoalReport(goal, periodsAgo: 1)
        XCTAssertEqual(previous.days.count, 31)
        XCTAssertEqual(previous.score.attempts, 1)
        XCTAssertEqual(previous.remainingDays, 0)
        XCTAssertThrowsError(try shadowing.coachingGoalReport(goal, periodsAgo: -1))
        XCTAssertThrowsError(try shadowing.coachingGoalReport(goal, periodsAgo: 25))
    }

    func testGoalsAndSavedReportsPersistAcrossReloadAndUndo() throws {
        createDeck()
        XCTAssertTrue(save("Clear vowels.", turn: 0))
        advance()
        practice(0, 0, .good)
        let goal = ShadowingCoachingGoal(name: "  Weekly   coaching  ")
        createGoal(goal)
        let savedGoal = try XCTUnwrap(shadowing.coachingGoalState.goals.first)
        XCTAssertEqual(savedGoal.name, "Weekly coaching")
        XCTAssertTrue(shadowing.saveCoachingGoalReport(savedGoal, periodsAgo: 0))

        advance()
        practice(0, 0, .hard)
        let snapshot = try XCTUnwrap(shadowing.coachingGoalState.savedReports.first)
        XCTAssertTrue(snapshot.markdown.contains("Practice attempts: 1 of 20"))

        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.saveNote("General note", cardID: turns[0].id))
        XCTAssertTrue(shadowing.undo())
        shadowing.attach(store())
        XCTAssertEqual(shadowing.coachingGoalState.goals, [savedGoal])
        XCTAssertEqual(shadowing.coachingGoalState.savedReports, [snapshot])

        XCTAssertTrue(shadowing.saveCoachingGoalReport(savedGoal, periodsAgo: 0))
        XCTAssertEqual(shadowing.coachingGoalState.savedReports.count, 1)
        let updated = try XCTUnwrap(shadowing.coachingGoalState.savedReports.first)
        XCTAssertEqual(updated.id, snapshot.id)
        XCTAssertTrue(updated.markdown.contains("Practice attempts: 2 of 20"))

        XCTAssertTrue(shadowing.deleteCoachingGoal(savedGoal))
        XCTAssertTrue(shadowing.coachingGoalState.goals.isEmpty)
        let output = directory.appendingPathComponent("goal.md")
        XCTAssertTrue(shadowing.exportSavedCoachingGoalReport(to: output, id: updated.id))
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), updated.markdown)
        XCTAssertFalse(shadowing.exportCoachingGoalReport(to: output, goal: savedGoal, periodsAgo: 0))
        XCTAssertTrue(shadowing.deleteSavedCoachingGoalReport(updated.id))
        XCTAssertTrue(shadowing.coachingGoalState.savedReports.isEmpty)
    }

    func testInvalidStaleAndFailedGoalChangesAreRejected() throws {
        createDeck()
        let goal = ShadowingCoachingGoal(name: "Daily habit")
        createGoal(goal)
        var before = shadowing.storage.saved

        XCTAssertFalse(shadowing.saveCoachingGoal(ShadowingCoachingGoal(name: "daily HABIT")))
        XCTAssertFalse(shadowing.saveCoachingGoal(ShadowingCoachingGoal(name: "   ")))
        XCTAssertFalse(shadowing.saveCoachingGoal(ShadowingCoachingGoal(name: "Too many", targetAttempts: 2, targetSuccesses: 3)))
        XCTAssertFalse(shadowing.saveCoachingGoal(ShadowingCoachingGoal(name: "Rest", restWeekdays: [1, 2, 3, 4, 5])))
        XCTAssertFalse(shadowing.saveCoachingGoal(ShadowingCoachingGoal(name: "Days", targetDays: 8)))
        XCTAssertEqual(shadowing.storage.saved, before)

        XCTAssertTrue(shadowing.setCoachingGoalPaused(goal, paused: true))
        XCTAssertFalse(shadowing.saveCoachingGoal(goal, expected: goal))
        XCTAssertFalse(shadowing.deleteCoachingGoal(goal))

        let paused = try XCTUnwrap(shadowing.coachingGoalState.goals.first)
        let savedData = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        before = shadowing.storage.saved
        XCTAssertFalse(shadowing.setCoachingGoalPaused(paused, paused: false))
        XCTAssertFalse(shadowing.saveCoachingGoalReport(paused, periodsAgo: 0))
        XCTAssertEqual(shadowing.storage.saved, before)
        try FileManager.default.removeItem(at: store().fileURL)
        try savedData.write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertEqual(shadowing.storage.saved, before)
    }

    func testGoalPracticePrioritizesDifficultCardsAndRespectsPause() throws {
        createTwoDecks()
        let goal = ShadowingCoachingGoal(name: "Pronunciation", focus: .pronunciation, targetAttempts: 20, targetSuccesses: 5)
        createGoal(goal)
        XCTAssertFalse(shadowing.startCoachingGoalPractice(goal))

        XCTAssertTrue(save("Clear vowels.", turn: 0, focus: .pronunciation))
        XCTAssertTrue(save("Finish each word.", turn: 3, focus: .pronunciation))
        XCTAssertTrue(save("Bob rhythm.", deck: 1, turn: 1, focus: .rhythm))
        advance()
        practice(0, 0, .good)
        advance()
        practice(0, 3, .again)

        XCTAssertTrue(shadowing.setCoachingGoalPaused(goal, paused: true))
        let paused = try XCTUnwrap(shadowing.coachingGoalState.goals.first)
        XCTAssertFalse(shadowing.startCoachingGoalPractice(paused))
        XCTAssertTrue(shadowing.setCoachingGoalPaused(paused, paused: false))

        let report = try shadowing.learningReport()
        let view = NSHostingView(rootView: ShadowingCoachingImpactView(shadowing: shadowing, report: report))
        view.frame = NSRect(x: 0, y: 0, width: 900, height: 900)
        view.layoutSubtreeIfNeeded()

        advance()
        XCTAssertTrue(shadowing.startCoachingGoalPractice(goal), shadowing.storage.errorText ?? "")
        XCTAssertEqual(shadowing.dailyReview.session?.items.map { $0.key }, [key(0, 3), key(0, 0)])
        XCTAssertFalse(shadowing.startCoachingGoalPractice(goal))
        XCTAssertTrue(shadowing.endDailyReview())

        let output = directory.appendingPathComponent("export.md")
        XCTAssertTrue(shadowing.exportCoachingGoalReport(to: output, goal: goal, periodsAgo: 0))
        let markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Focus: Pronunciation"))
        XCTAssertFalse(markdown.contains("Good morning everyone."))
    }

}
