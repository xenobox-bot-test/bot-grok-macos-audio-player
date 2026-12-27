import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ShadowingCoachingImpactTests: XCTestCase {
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

    private func impact(_ deck: Int, _ turn: Int) throws -> ShadowingCoachingImpactCard {
        let target = key(deck, turn)
        return try XCTUnwrap(shadowing.learningReport().coachingImpact.cards.first { $0.id == target })
    }

    private func prepareImpact() {
        prepareCards()
        advance()
        XCTAssertTrue(save("Make the greeting clear.", turn: 0, focus: .pronunciation))
        XCTAssertTrue(save("Connect let and us.", turn: 3, focus: .linking))
        XCTAssertTrue(save("Stress the first syllable.", deck: 1, turn: 1, focus: .stress))
        XCTAssertTrue(save("Lower your voice.", turn: 4, focus: .intonation))
        advance()
    }

    private func setPreferences(_ body: (inout ShadowingCoachingImpactPreferences) -> Void) {
        var preferences = shadowing.coachingImpactPreferences
        body(&preferences)
        XCTAssertTrue(shadowing.saveCoachingImpactPreferences(preferences), shadowing.storage.errorText ?? "")
    }

    func testComparesBeforeAndAfterAndGroupsFocusAreas() throws {
        prepareImpact()
        practice(0, 0, .good)
        practice(0, 3, .hard)
        practice(1, 1, .good)
        practice(1, 1, .again)

        let improved = try impact(0, 0)
        XCTAssertEqual(improved.outcome, .improved)
        XCTAssertEqual(improved.before.attempts, 1)
        XCTAssertEqual(improved.before.successes, 0)
        XCTAssertEqual(improved.after.attempts, 1)
        XCTAssertEqual(improved.after.successes, 1)
        XCTAssertEqual(improved.changeDescription, "+100 percentage points")
        XCTAssertEqual(try impact(0, 3).outcome, .stillDifficult)
        XCTAssertEqual(try impact(1, 1).outcome, .stillDifficult)
        XCTAssertEqual(try impact(0, 4).outcome, .notPracticed)

        let report = try shadowing.learningReport().coachingImpact
        XCTAssertEqual(report.cards.count, 4)
        XCTAssertEqual(report.focuses.map { $0.focus }, [.pronunciation, .stress, .linking, .intonation])
        let stress = try XCTUnwrap(report.focuses.first { $0.focus == .stress })
        XCTAssertEqual(stress.before.attempts, 1)
        XCTAssertEqual(stress.after.attempts, 2)
        XCTAssertEqual(stress.after.successes, 1)
        XCTAssertEqual(stress.stillDifficult, 1)
        XCTAssertEqual(report.focuses.first { $0.focus == .intonation }?.after.rate, nil)

        clock = clock.addingTimeInterval(40 * 86_400)
        XCTAssertEqual(try shadowing.learningReport().totals.attempts, 0)
        XCTAssertEqual(try shadowing.learningReport().coachingImpact, report)
    }

    func testMaintainedDeclinedAndCardsWithoutEarlierPractice() throws {
        createTwoDecks()
        practice(0, 0, .good)
        practice(0, 3, .easy)
        advance()
        XCTAssertTrue(save("Keep a steady rhythm.", turn: 0, focus: .rhythm))
        XCTAssertTrue(save("Pause after let.", turn: 3, focus: .rhythm))
        XCTAssertTrue(save("Try a rising ending.", turn: 4, focus: .intonation))
        XCTAssertTrue(save("Say hello clearly.", deck: 1, turn: 1))
        advance()
        practice(0, 0, .easy)
        practice(0, 3, .hard)
        practice(0, 3, .good)
        practice(0, 4, .good)
        practice(1, 1, .again)

        XCTAssertEqual(try impact(0, 0).outcome, .maintained)
        XCTAssertEqual(try impact(0, 3).outcome, .stillDifficult)
        XCTAssertEqual(try impact(0, 3).after.description, "50% (1/2)")
        XCTAssertEqual(try impact(0, 4).outcome, .improved)
        XCTAssertEqual(try impact(0, 4).before.attempts, 0)
        XCTAssertEqual(try impact(1, 1).outcome, .stillDifficult)

        let report = try shadowing.learningReport().coachingImpact
        var preferences = ShadowingCoachingImpactPreferences()
        let settings = shadowing.dailyReview.settings
        XCTAssertEqual(
            Set(try report.plan(preferences: preferences, settings: settings).items.map { $0.key }),
            Set([key(0, 3), key(1, 1)])
        )
        preferences.filter = .maintained
        XCTAssertEqual(try report.plan(preferences: preferences, settings: settings).items.map { $0.key }, [key(0, 0)])
        preferences.filter = .improved
        XCTAssertTrue(try report.plan(preferences: preferences, settings: settings).items.isEmpty)
    }

    func testSameTimeRecordsEditsDeletionAndLegacyHistory() throws {
        createTwoDecks()
        practice(0, 0, .again)
        XCTAssertTrue(save("Pronounce every word.", turn: 0))
        XCTAssertEqual(try impact(0, 0).outcome, .notPracticed)
        practice(0, 0, .good)
        XCTAssertEqual(try impact(0, 0).before.attempts, 1)
        XCTAssertEqual(try impact(0, 0).after.attempts, 1)

        XCTAssertTrue(save("Pronounce every word.", turn: 0))
        XCTAssertEqual(try impact(0, 0).outcome, .improved)
        XCTAssertTrue(save("Connect good and morning.", turn: 0, focus: .linking))
        XCTAssertEqual(try impact(0, 0).outcome, .improved)
        setPreferences { $0.basis = .latestEdit }
        XCTAssertEqual(try impact(0, 0).outcome, .notPracticed)
        XCTAssertEqual(try impact(0, 0).before.attempts, 2)

        practice(0, 0, .hard)
        XCTAssertEqual(try impact(0, 0).outcome, .stillDifficult)
        shadowing.attach(store())
        XCTAssertEqual(try impact(0, 0).after.attempts, 1)

        let target = key(0, 0)
        XCTAssertTrue(shadowing.deleteCoachingNote(for: target, expectedNote: card(0, 0)?.coachingNote))
        XCTAssertTrue(try shadowing.learningReport().coachingImpact.cards.isEmpty)
        XCTAssertTrue(save("Start again.", turn: 0, focus: .rhythm))
        XCTAssertEqual(try impact(0, 0).outcome, .notPracticed)
        XCTAssertEqual(try impact(0, 0).before.attempts, 3)

        setPreferences { $0.basis = .original }
        XCTAssertTrue(shadowing.storage.change(nil, recordUndo: false) { state in
            for index in state.review.history.indices {
                state.review.history[index].coachingContext = nil
            }
            try state.modifyDeck(target.deckID) { deck in
                let index = try XCTUnwrap(deck.cards.firstIndex { $0.id == target.cardID })
                deck.cards[index].coachingNote?.identity = nil
                deck.cards[index].coachingNote?.revision = nil
            }
        })
        advance()
        practice(0, 0, .good)
        shadowing.attach(store())
        XCTAssertFalse(shadowing.storage.loadFailed)
        let legacy = try impact(0, 0)
        XCTAssertEqual(legacy.before.attempts, 3)
        XCTAssertEqual(legacy.after.attempts, 1)
        XCTAssertEqual(legacy.outcome, .improved)
    }

    func testStartsSelectedPracticeAndUndoRestoresImpact() throws {
        prepareImpact()
        practice(0, 0, .good)
        setPreferences { $0.filter = .needsPractice }

        let report = try shadowing.learningReport()
        let preferences = report.coachingPreferences
        let omitted: Set<ShadowingReviewKey> = [key(1, 1)]
        let plan = try report.coachingImpact.plan(
            preferences: preferences,
            settings: shadowing.dailyReview.settings,
            omitted: omitted
        )
        XCTAssertEqual(Set(plan.items.map { $0.key }), Set([key(0, 3), key(0, 4)]))
        XCTAssertTrue(shadowing.startCoachingImpactPractice(
            preferences: preferences,
            omitted: omitted,
            expected: plan
        ), shadowing.storage.errorText ?? "")
        XCTAssertEqual(shadowing.dailyReview.session?.focusedTitle, "Coaching Impact")
        let firstItem = try XCTUnwrap(shadowing.activeReviewItem)
        XCTAssertNotNil(shadowing.activeReviewCard?.coachingNote)
        XCTAssertFalse(shadowing.startCoachingImpactPractice(preferences: preferences))

        advance()
        XCTAssertTrue(shadowing.rateDailyReview(.easy))
        let firstDeck = firstItem.key.deckID == shadowing.storage.saved.decks[0].id ? 0 : 1
        let firstTurn = try XCTUnwrap(turns.firstIndex { $0.id == firstItem.key.cardID })
        XCTAssertEqual(try impact(firstDeck, firstTurn).outcome, .improved)
        XCTAssertEqual(shadowing.dailyReview.history.last?.focused, true)

        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertEqual(try impact(firstDeck, firstTurn).outcome, .notPracticed)
        shadowing.attach(store())
        XCTAssertEqual(shadowing.coachingImpactPreferences, preferences)
        XCTAssertEqual(shadowing.dailyReview.session?.items.map { $0.key }, plan.items.map { $0.key })
        XCTAssertTrue(shadowing.endDailyReview())

        setPreferences {
            $0.focus = .stress
            $0.filter = .all
        }
        let filtered = try shadowing.learningReport().coachingImpact
        XCTAssertEqual(filtered.visibleCards(shadowing.coachingImpactPreferences).map { $0.id }, [key(1, 1)])
        XCTAssertTrue(shadowing.startCoachingImpactPractice(preferences: shadowing.coachingImpactPreferences))
        XCTAssertEqual(shadowing.dailyReview.session?.items.map { $0.key }, [key(1, 1)])
        XCTAssertEqual(shadowing.dailyReview.session?.focusedTitle, "Coaching Impact: Word stress")
    }

    func testRejectsStalePlansAndLimitsDuplicateCards() throws {
        prepareImpact()
        XCTAssertTrue(shadowing.createDeck(name: "Alice Duplicate", speaker: "Alice", maximumDuration: 30, limit: 1))
        let duplicateDeck = shadowing.storage.saved.decks.count - 1
        let duplicate = try XCTUnwrap(shadowing.storage.saved.decks[duplicateDeck].cards.first)
        let duplicateTurn = try XCTUnwrap(turns.firstIndex { $0.id == duplicate.id })
        XCTAssertTrue(save("Duplicate deck note.", deck: duplicateDeck, turn: duplicateTurn))

        let preferences = shadowing.coachingImpactPreferences
        let report = try shadowing.learningReport().coachingImpact
        XCTAssertEqual(report.cards.count, 5)
        let plan = try report.plan(preferences: preferences, settings: shadowing.dailyReview.settings)
        XCTAssertEqual(plan.items.count, 4)
        XCTAssertEqual(Set(plan.items.map { $0.key.cardID }).count, 4)

        var limited = preferences
        limited.limit = 2
        XCTAssertEqual(try report.plan(preferences: limited, settings: shadowing.dailyReview.settings).items.count, 2)
        var timed = shadowing.dailyReview.settings
        timed.sessionMinutes = 1
        timed.repetitions = 5
        let timedPlan = try report.plan(preferences: preferences, settings: timed)
        XCTAssertGreaterThan(timedPlan.items.count, 0)
        XCTAssertLessThanOrEqual(timedPlan.items.count, 4)

        XCTAssertTrue(save("Changed advice.", turn: 0))
        let before = shadowing.storage.saved
        XCTAssertFalse(shadowing.startCoachingImpactPractice(preferences: preferences, expected: plan))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertNotNil(shadowing.storage.errorText)

        setPreferences { $0.focus = .stress }
        XCTAssertFalse(shadowing.startCoachingImpactPractice(preferences: preferences))
        XCTAssertTrue(shadowing.startCoachingImpactPractice(
            preferences: shadowing.coachingImpactPreferences,
            only: key(0, 4)
        ))
        XCTAssertEqual(shadowing.dailyReview.session?.items.map { $0.key }, [key(0, 4)])
    }

    func testChangedTurnsExcludedDecksAndResetProgress() throws {
        prepareImpact()
        practice(0, 0, .hard)
        let target = key(0, 0)

        var changed = turns
        changed[0].text = "Good afternoon everyone."
        try saveMap(changed)
        var current = try impact(0, 0)
        XCTAssertNotNil(current.entry.problem)
        let unavailable = try shadowing.learningReport().coachingImpact.plan(
            preferences: ShadowingCoachingImpactPreferences(),
            settings: shadowing.dailyReview.settings,
            only: target
        )
        XCTAssertTrue(unavailable.items.isEmpty)
        XCTAssertEqual(unavailable.unavailable, 1)

        XCTAssertTrue(shadowing.storage.change(nil, recordUndo: false) { state in
            _ = try state.changeReviewCard(target) { card in
                card.turn = changed[0]
            }
        })
        current = try impact(0, 0)
        XCTAssertTrue(current.noteIsOutdated)
        XCTAssertEqual(current.ignoredAttempts, 2)
        XCTAssertEqual(current.outcome, .notPracticed)
        XCTAssertTrue(shadowing.saveCoachingNote(
            "Use the afternoon greeting.",
            focus: .pronunciation,
            for: target,
            expectedTurn: changed[0],
            expectedNote: current.note
        ))
        XCTAssertFalse(try impact(0, 0).noteIsOutdated)

        XCTAssertTrue(shadowing.setReviewDeck(shadowing.storage.saved.decks[1].id, included: false))
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.toggleSuspended(turns[3].id))
        let excluded = try shadowing.learningReport().coachingImpact
        XCTAssertEqual(excluded.excludedCards, 2)
        XCTAssertEqual(Set(excluded.cards.map { $0.id }), Set([key(0, 0), key(0, 4)]))

        practice(0, 4, .good)
        XCTAssertEqual(try impact(0, 4).outcome, .improved)
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.resetProgress())
        XCTAssertEqual(try impact(0, 4).outcome, .notPracticed)
        XCTAssertEqual(try impact(0, 4).before.attempts, 0)
        advance()
        practice(0, 4, .hard)
        let afterReset = try impact(0, 4)
        XCTAssertEqual(afterReset.before.attempts, 0)
        XCTAssertEqual(afterReset.after.attempts, 1)
        XCTAssertEqual(afterReset.outcome, .stillDifficult)
    }

    func testPreferenceAndSessionSaveFailuresPreserveSavedData() throws {
        prepareImpact()
        setPreferences { $0.focus = .linking }
        let before = shadowing.storage.saved
        let savedData = try Data(contentsOf: store().fileURL)

        var invalid = shadowing.coachingImpactPreferences
        invalid.limit = 0
        XCTAssertFalse(shadowing.saveCoachingImpactPreferences(invalid))
        XCTAssertEqual(shadowing.storage.saved, before)

        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        var next = shadowing.coachingImpactPreferences
        next.focus = .stress
        XCTAssertFalse(shadowing.saveCoachingImpactPreferences(next))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertFalse(shadowing.startCoachingImpactPractice(preferences: shadowing.coachingImpactPreferences))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertNil(shadowing.activeReviewItem)
        XCTAssertNotNil(shadowing.storage.errorText)

        try FileManager.default.removeItem(at: store().fileURL)
        try savedData.write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertEqual(shadowing.coachingImpactPreferences.focus, .linking)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: savedData) as? [String: Any])
        var review = try XCTUnwrap(object["dailyReview"] as? [String: Any])
        review.removeValue(forKey: "coachingImpact")
        object["dailyReview"] = review
        try JSONSerialization.data(withJSONObject: object).write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertFalse(shadowing.storage.loadFailed)
        XCTAssertEqual(shadowing.coachingImpactPreferences, ShadowingCoachingImpactPreferences())
        XCTAssertEqual(try shadowing.learningReport().coachingImpact.cards.count, 4)

        try Data("broken".utf8).write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertTrue(shadowing.storage.loadFailed)
        XCTAssertThrowsError(try shadowing.learningReport())
        XCTAssertFalse(shadowing.saveCoachingImpactPreferences(next))
        XCTAssertFalse(shadowing.exportCoachingImpact(to: directory.appendingPathComponent("blocked.md")))
    }

    func testMarkdownExportsRespectFiltersAndReportErrors() throws {
        createTwoDecks()
        let output = directory.appendingPathComponent("coaching-impact.md")
        XCTAssertFalse(shadowing.exportCoachingImpact(to: output))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        XCTAssertTrue(save("Stress the word continue.\nPause before it.", turn: 3, focus: .stress))
        XCTAssertTrue(save("Say hello clearly.", deck: 1, turn: 1, focus: .pronunciation))
        let learning = directory.appendingPathComponent("learning.md")
        XCTAssertTrue(shadowing.exportLearningReport(to: learning))
        let initial = try String(contentsOf: learning, encoding: .utf8)
        XCTAssertTrue(initial.contains("## Coaching Impact"))
        XCTAssertTrue(initial.contains("Stress the word continue."))

        advance()
        practice(0, 3, .good)
        setPreferences { $0.focus = .stress }
        XCTAssertTrue(shadowing.exportCoachingImpact(to: output))
        let markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.hasPrefix("# Speaker Shadowing Coaching Impact"))
        XCTAssertTrue(markdown.contains("Word stress"))
        XCTAssertTrue(markdown.contains("Improved. Before: No practice. After: 100% (1/1)."))
        XCTAssertTrue(markdown.contains("Pause before it."))
        XCTAssertTrue(markdown.contains("Alice"))
        XCTAssertFalse(markdown.contains("Say hello clearly."))
        XCTAssertFalse(markdown.contains("Let us continue."))

        XCTAssertTrue(shadowing.storage.change(nil, recordUndo: false) { state in
            state.review.settings.hideTranscript = false
        })
        XCTAssertTrue(shadowing.exportCoachingImpact(to: output))
        XCTAssertTrue(try String(contentsOf: output, encoding: .utf8).contains("Let us continue."))
        XCTAssertFalse(shadowing.exportCoachingImpact(to: store().fileURL))
        XCTAssertFalse(shadowing.exportCoachingImpact(to: directory.appendingPathComponent("missing/report.md")))

        setPreferences { $0.filter = .stillDifficult }
        let saved = try String(contentsOf: output, encoding: .utf8)
        XCTAssertFalse(shadowing.exportCoachingImpact(to: output))
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), saved)
    }
}
