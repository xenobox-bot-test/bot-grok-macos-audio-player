import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ShadowingRestorationResultsTests: XCTestCase {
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


    private func restoreFirst(deck: Int = 0, turn: Int = 0) throws {
        advance()
        let firstRevision = try revision(0, deck: deck, turn: turn)
        XCTAssertTrue(restore(firstRevision, deck: deck, turn: turn), shadowing.storage.errorText ?? "")
    }

    private func result(_ deck: Int = 0, _ turn: Int = 0) throws -> ShadowingRestorationResult {
        let target = key(deck, turn)
        return try XCTUnwrap(try shadowing.restorationResults().current.first { $0.key == target })
    }

    private func replacement(_ value: ShadowingRestorationResult, index: Int = 0) throws -> ShadowingRestorationReplacement {
        let alternative = try XCTUnwrap(value.alternatives.indices.contains(index) ? value.alternatives[index] : nil)
        return ShadowingRestorationReplacement(result: value, revision: try XCTUnwrap(alternative.revision))
    }

    func testComparesPracticeBeforeAndAfterRestoring() throws {
        createTwoDecks()
        scenario(turn: 0, previousRatings: [.good, .good], currentRatings: [.hard, .good])
        scenario(deck: 1, turn: 1, previousRatings: [.good], currentRatings: [.good, .good])
        try restoreFirst(turn: 0)
        try restoreFirst(deck: 1, turn: 1)

        var alice = try result()
        XCTAssertEqual(alice.before.description, "50% (1/2)")
        XCTAssertEqual(alice.restored.score.attempts, 0)
        XCTAssertEqual(alice.outcome, .waiting)

        advance()
        practice(0, 0, .good)
        XCTAssertEqual(try result().outcome, .waiting)
        advance()
        practice(0, 0, .easy)
        alice = try result()
        XCTAssertEqual(alice.outcome, .improved)
        XCTAssertEqual(alice.restored.score.description, "100% (2/2)")
        XCTAssertFalse(alice.canReplace)

        advance()
        practice(1, 1, .again)
        advance()
        practice(1, 1, .hard)
        let bob = try result(1, 1)
        XCTAssertEqual(bob.outcome, .declined)
        XCTAssertTrue(bob.canReplace)
        XCTAssertEqual(bob.alternatives.map { $0.note.text }, ["Current cue."])

        let report = try shadowing.restorationResults()
        var preferences = shadowing.restorationPreferences
        preferences.filter = .ineffective
        XCTAssertEqual(report.visible(preferences: preferences).map { $0.key }, [key(1, 1)])
        preferences.filter = .improved
        XCTAssertEqual(report.visible(preferences: preferences).map { $0.key }, [key(0, 0)])
    }

    func testReplacesIneffectiveRestorationsAndKeepsHistory() throws {
        createTwoDecks()
        scenario(turn: 0, previousRatings: [.good], currentRatings: [.hard])
        scenario(deck: 1, turn: 1, previousRatings: [.good], currentRatings: [.hard])
        try restoreFirst(turn: 0)
        try restoreFirst(deck: 1, turn: 1)
        for _ in 0..<2 {
            advance()
            practice(0, 0, .again)
            advance()
            practice(1, 1, .hard)
        }
        let alice = try result()
        let bob = try result(1, 1)
        XCTAssertEqual(alice.outcome, .unchanged)
        XCTAssertEqual(bob.outcome, .unchanged)
        let progress = ShadowingProgress(try XCTUnwrap(card(0, 0)))

        advance()
        XCTAssertTrue(
            shadowing.replaceRestoredCoachingNotes([try replacement(alice), try replacement(bob)]),
            shadowing.storage.errorText ?? ""
        )
        XCTAssertEqual(card(0, 0)?.coachingNote?.text, "Current cue.")
        XCTAssertEqual(card(1, 1)?.coachingNote?.text, "Current cue.")
        XCTAssertEqual(ShadowingProgress(try XCTUnwrap(card(0, 0))), progress)
        XCTAssertEqual(try result().outcome, .waiting)
        XCTAssertEqual(try result().before.description, "0% (0/2)")

        var preferences = shadowing.restorationPreferences
        preferences.filter = .historical
        XCTAssertTrue(shadowing.saveRestorationFilters(preferences))
        shadowing.attach(store())
        XCTAssertEqual(shadowing.restorationPreferences.filter, .historical)
        let historical = try shadowing.restorationResults().visible(preferences: shadowing.restorationPreferences)
        XCTAssertEqual(historical.count, 2)
        XCTAssertTrue(historical.allSatisfy { $0.restored.note.text == "Earlier cue." && !$0.canReplace })
    }

    func testKeptDecisionPersistsUntilMorePractice() throws {
        createDeck()
        scenario(turn: 0, currentRatings: [.good, .hard])
        try restoreFirst()
        XCTAssertFalse(shadowing.setRestorationKept(try result(), kept: true))
        advance()
        practice(0, 0, .good)
        advance()
        practice(0, 0, .hard)
        let unchanged = try result()
        XCTAssertEqual(unchanged.outcome, .unchanged)
        XCTAssertTrue(shadowing.setRestorationKept(unchanged, kept: true))

        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.saveNote("General note", cardID: turns[0].id))
        XCTAssertTrue(shadowing.undo())
        shadowing.attach(store())
        XCTAssertTrue(try result().kept)

        var preferences = shadowing.restorationPreferences
        preferences.filter = .kept
        XCTAssertTrue(shadowing.saveRestorationFilters(preferences))
        XCTAssertEqual(try shadowing.restorationResults().visible(preferences: preferences).count, 1)

        advance()
        practice(0, 0, .again)
        XCTAssertFalse(try result().kept)
        XCTAssertEqual(try result().outcome, .declined)
        XCTAssertTrue(shadowing.setRestorationKept(try result(), kept: true))
        XCTAssertTrue(shadowing.setRestorationKept(try result(), kept: false))
        XCTAssertFalse(try result().kept)
    }

    func testRestoringDeletedNoteUsesOnlyTheLastDeletedPeriod() throws {
        createDeck()
        scenario(turn: 0, previousRatings: [.good], currentRatings: [.good])
        advance()
        XCTAssertTrue(removeNote())
        advance()
        practice(0, 0, .good)
        try restoreFirst()
        advance()
        practice(0, 0, .hard)
        advance()
        practice(0, 0, .hard)

        let firstResult = try result()
        XCTAssertEqual(firstResult.beforeTitle, "Before restoring, without a note")
        XCTAssertEqual(firstResult.before.description, "100% (1/1)")
        XCTAssertEqual(firstResult.outcome, .declined)

        advance()
        XCTAssertTrue(removeNote())
        advance()
        practice(0, 0, .again)
        try restoreFirst()
        advance()
        practice(0, 0, .good)
        advance()
        practice(0, 0, .good)
        let secondResult = try result()
        XCTAssertEqual(secondResult.before.description, "0% (0/1)")
        XCTAssertEqual(secondResult.outcome, .improved)
    }

    func testStaleAndFailedReplacementsChangeNothing() throws {
        createTwoDecks()
        scenario(turn: 0, currentRatings: [.good])
        scenario(deck: 1, turn: 1, currentRatings: [.good])
        try restoreFirst(turn: 0)
        try restoreFirst(deck: 1, turn: 1)
        for _ in 0..<2 {
            advance()
            practice(0, 0, .again)
            advance()
            practice(1, 1, .again)
        }
        let alice = try replacement(try result())
        let bob = try replacement(try result(1, 1))
        XCTAssertFalse(shadowing.replaceRestoredCoachingNotes([]))
        XCTAssertFalse(shadowing.replaceRestoredCoachingNotes([alice, alice]))

        advance()
        practice(1, 1, .hard)
        var before = shadowing.storage.saved
        XCTAssertFalse(shadowing.replaceRestoredCoachingNotes([alice, bob]))
        XCTAssertEqual(shadowing.storage.saved, before)

        let freshBob = try replacement(try result(1, 1))
        var changed = turns
        changed[1].text = "Hello there."
        try saveMap(changed)
        XCTAssertFalse(shadowing.replaceRestoredCoachingNotes([alice, freshBob]))
        XCTAssertEqual(shadowing.storage.saved, before)
        try saveMap(turns)

        let savedData = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        before = shadowing.storage.saved
        XCTAssertFalse(shadowing.replaceRestoredCoachingNotes([alice, freshBob]))
        XCTAssertFalse(shadowing.setRestorationKept(alice.result, kept: true))
        XCTAssertEqual(shadowing.storage.saved, before)
        try FileManager.default.removeItem(at: store().fileURL)
        try savedData.write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertEqual(shadowing.storage.saved, before)

        var invalid = shadowing.restorationPreferences
        invalid.minimumAttempts = 0
        XCTAssertFalse(shadowing.saveRestorationFilters(invalid))
        XCTAssertEqual(shadowing.storage.saved, before)
    }

    func testExportRespectsFiltersAndHiddenTranscriptsAndStartsPractice() throws {
        createTwoDecks()
        scenario(turn: 0, previous: "Clear vowels.", previousFocus: .pronunciation)
        scenario(deck: 1, turn: 1, previous: "Connect the words.", previousFocus: .linking)
        try restoreFirst(turn: 0)
        try restoreFirst(deck: 1, turn: 1)

        let output = directory.appendingPathComponent("restored.md")
        XCTAssertFalse(shadowing.exportRestorationResults(to: output, search: "morning"))
        XCTAssertTrue(shadowing.exportRestorationResults(to: output, search: ""))
        var markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Clear vowels."))
        XCTAssertTrue(markdown.contains("Connect the words."))
        XCTAssertTrue(markdown.contains("Transcript hidden"))
        XCTAssertFalse(markdown.contains("Good morning everyone."))

        var preferences = shadowing.restorationPreferences
        preferences.focus = .pronunciation
        XCTAssertTrue(shadowing.saveRestorationFilters(preferences))
        var settings = shadowing.dailyReview.settings
        settings.hideTranscript = false
        XCTAssertTrue(shadowing.updateReviewSettings(settings))
        XCTAssertTrue(shadowing.exportRestorationResults(to: output, search: "morning"))
        markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Good morning everyone."))
        XCTAssertFalse(markdown.contains("Connect the words."))
        XCTAssertFalse(shadowing.exportRestorationResults(to: directory.appendingPathComponent("restored.txt"), search: ""))

        let report = try shadowing.learningReport()
        let view = NSHostingView(rootView: ShadowingCoachingImpactView(shadowing: shadowing, report: report))
        view.frame = NSRect(x: 0, y: 0, width: 900, height: 900)
        view.layoutSubtreeIfNeeded()

        let alice = try result()
        advance()
        XCTAssertTrue(shadowing.startRestorationPractice([alice]), shadowing.storage.errorText ?? "")
        XCTAssertEqual(shadowing.dailyReview.session?.items.map { $0.key }, [key(0, 0)])
        XCTAssertFalse(shadowing.startRestorationPractice([alice]))
        XCTAssertTrue(shadowing.endDailyReview())
    }

}
