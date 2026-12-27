import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ShadowingCoachingRecoveryTests: XCTestCase {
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

    func testCollectsOnlyWorseCardsAndSortsByDrop() throws {
        createTwoDecks()
        scenario(turn: 0)
        scenario(turn: 3, currentRatings: [.again, .hard])
        scenario(turn: 4, previousRatings: [.hard], currentRatings: [.good])
        scenario(deck: 1, turn: 1, previousRatings: [.good], currentRatings: [.easy])

        let result = try shadowing.coachingRecovery()
        XCTAssertEqual(result.suggestions.map { $0.id }, [key(0, 3), key(0, 0)])
        let firstSuggestion = try XCTUnwrap(result.suggestions.first)
        XCTAssertEqual(firstSuggestion.candidates.first?.note.text, "Earlier cue.")
        XCTAssertEqual(firstSuggestion.currentScore.description, "0% (0/2)")
        XCTAssertEqual(firstSuggestion.dropDescription(for: try XCTUnwrap(firstSuggestion.candidates.first)), "100 percentage points lower")

        options { $0.sort = .recentChange }
        XCTAssertEqual(try shadowing.coachingRecovery().suggestions.map { $0.id }, [key(0, 3), key(0, 0)])
        advance()
        XCTAssertTrue(save("Another current cue.", turn: 0))
        advance()
        practice(0, 0, .hard)
        XCTAssertEqual(try shadowing.coachingRecovery().suggestions.map { $0.id }, [key(0, 0), key(0, 3)])
        options { $0.sort = .speaker }
        XCTAssertEqual(try shadowing.coachingRecovery().suggestions.count, 2)
    }

    func testFiltersPersistAndRespectHiddenTranscripts() throws {
        createTwoDecks()
        scenario(turn: 0, previous: "Clear vowels.", previousFocus: .pronunciation)
        scenario(deck: 1, turn: 1, previous: "Connect the words.", currentRatings: [.hard], previousFocus: .linking)
        advance()
        XCTAssertTrue(removeNote(deck: 1, turn: 1))
        advance()
        practice(1, 1, .again)

        var result = try shadowing.coachingRecovery()
        XCTAssertEqual(result.suggestions.count, 2)
        let deleted = try XCTUnwrap(result.suggestions.first { $0.isDeleted })
        XCTAssertEqual(deleted.id, key(1, 1))
        XCTAssertEqual(deleted.currentScore.description, "0% (0/1)")

        options {
            $0.scope = .deleted
        }
        XCTAssertEqual(try shadowing.coachingRecovery().suggestions.map { $0.id }, [key(1, 1)])
        options {
            $0.scope = .all
            $0.minimumAttempts = 2
        }
        result = try shadowing.coachingRecovery()
        XCTAssertEqual(result.suggestions.map { $0.id }, [key(0, 0)])
        XCTAssertEqual(result.waitingForPractice, 1)

        options { $0.minimumDrop = 75 }
        XCTAssertTrue(try shadowing.coachingRecovery().suggestions.isEmpty)
        options {
            $0.minimumDrop = 50
            $0.minimumAttempts = 1
        }
        XCTAssertEqual(try shadowing.coachingRecovery().suggestions.count, 2)

        XCTAssertEqual(try shadowing.coachingRecovery(search: "ALICE vowels").suggestions.map { $0.id }, [key(0, 0)])
        XCTAssertTrue(shadowing.dailyReview.settings.hideTranscript)
        XCTAssertTrue(try shadowing.coachingRecovery(search: "Good morning").suggestions.isEmpty)
        var settings = shadowing.dailyReview.settings
        settings.hideTranscript = false
        XCTAssertTrue(shadowing.updateReviewSettings(settings))
        XCTAssertEqual(try shadowing.coachingRecovery(search: "Good morning").suggestions.map { $0.id }, [key(0, 0)])

        var preferences = shadowing.coachingImpactPreferences
        preferences.focus = .linking
        XCTAssertTrue(shadowing.saveCoachingImpactPreferences(preferences))
        XCTAssertEqual(try shadowing.coachingRecovery().suggestions.map { $0.id }, [key(1, 1)])

        shadowing.attach(store())
        XCTAssertFalse(shadowing.storage.loadFailed)
        XCTAssertEqual(shadowing.coachingImpactPreferences, preferences)

        let legacy = try JSONDecoder().decode(
            ShadowingCoachingImpactPreferences.self,
            from: Data("{\"basis\":\"original\",\"filter\":\"all\",\"limit\":10}".utf8)
        )
        XCTAssertNil(legacy.recovery)

        var invalid = ShadowingCoachingRecoveryPreferences()
        invalid.minimumAttempts = 0
        XCTAssertFalse(shadowing.saveCoachingRecoveryPreferences(invalid))
        XCTAssertEqual(shadowing.coachingImpactPreferences, preferences)
    }

    func testChoosesBestDistinctVersionsAndIgnoresOutdatedTurns() throws {
        createDeck()
        scenario(
            turn: 0,
            previous: "First cue.",
            current: "Second cue.",
            previousRatings: [.good, .hard],
            currentRatings: [.good, .good, .good]
        )
        advance()
        XCTAssertTrue(save("First cue.", turn: 0, focus: .pronunciation))
        for _ in 0..<4 {
            advance()
            practice(0, 0, .good)
        }
        advance()
        XCTAssertTrue(save("Final cue.", turn: 0))
        advance()
        practice(0, 0, .again)

        var suggestion = try XCTUnwrap(try shadowing.coachingRecovery().suggestions.first)
        XCTAssertEqual(suggestion.candidates.map { $0.number }, [3, 2])
        XCTAssertEqual(suggestion.candidates.map { $0.note.text }, ["First cue.", "Second cue."])
        let alternative = try XCTUnwrap(suggestion.candidates.last?.revision)
        XCTAssertEqual(suggestion.request(alternative.id)?.previous.number, 2)
        XCTAssertEqual(suggestion.request(UUID())?.previous.number, 3)

        var changed = turns
        changed[0].text = "Good afternoon everyone."
        try saveMap(changed)
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.synchronizeDeck())
        scenario(turn: 0, previous: "Afternoon cue.", current: "New afternoon cue.")
        suggestion = try XCTUnwrap(try shadowing.coachingRecovery().suggestions.first)
        XCTAssertEqual(suggestion.candidates.map { $0.note.text }, ["Afternoon cue."])

        XCTAssertTrue(shadowing.setReviewDeck(shadowing.storage.saved.decks[0].id, included: false))
        XCTAssertTrue(try shadowing.coachingRecovery().suggestions.isEmpty)
    }

    func testBatchRestorePreservesProgressAndStartsPractice() throws {
        createTwoDecks()
        scenario(turn: 0)
        scenario(deck: 1, turn: 1, previous: "Bob's cue.", previousFocus: .stress)
        let requests = try shadowing.coachingRecovery().suggestions.compactMap { $0.request() }
        XCTAssertEqual(requests.count, 2)
        let progress = ShadowingProgress(try XCTUnwrap(card(0, 0)))

        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.saveNote("General note", cardID: turns[0].id))
        XCTAssertTrue(shadowing.restoreCoachingRecovery(requests), shadowing.storage.errorText ?? "")
        XCTAssertEqual(card(0, 0)?.coachingNote?.text, "Earlier cue.")
        XCTAssertEqual(card(1, 1)?.coachingNote?.text, "Bob's cue.")
        XCTAssertEqual(card(1, 1)?.coachingNote?.focus, .stress)
        XCTAssertEqual(card(0, 0)?.coachingRevisions?.last?.note.text, "Current cue.")
        XCTAssertEqual(card(0, 0)?.note, "General note")
        XCTAssertEqual(ShadowingProgress(try XCTUnwrap(card(0, 0))), progress)
        XCTAssertTrue(try shadowing.coachingRecovery().suggestions.isEmpty)

        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(card(0, 0)?.coachingNote?.text, "Earlier cue.")
        shadowing.attach(store())
        XCTAssertEqual(card(1, 1)?.coachingNote?.text, "Bob's cue.")

        let restored = requests.map { request in
            ShadowingRestoredCoachingCard(
                key: request.id,
                turn: request.suggestion.entry.card.turn,
                note: shadowing.storage.saved.reviewCard(request.id)?.coachingNote
            )
        }
        advance()
        XCTAssertTrue(shadowing.startRestoredCoachingPractice(restored), shadowing.storage.errorText ?? "")
        XCTAssertEqual(shadowing.dailyReview.session?.items.map { $0.key }, requests.map { $0.id })
        XCTAssertEqual(shadowing.dailyReview.session?.focusedTitle, "Restored Coaching Notes")
        XCTAssertFalse(shadowing.startRestoredCoachingPractice(restored))
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        XCTAssertTrue(shadowing.endDailyReview())

        XCTAssertTrue(save("Changed after restoring.", turn: 0))
        XCTAssertTrue(save("Changed Bob after restoring.", deck: 1, turn: 1))
        XCTAssertFalse(shadowing.startRestoredCoachingPractice(restored))
    }

    func testStaleSuggestionsAndFailedWritesRestoreNothing() throws {
        createTwoDecks()
        scenario(turn: 0)
        scenario(deck: 1, turn: 1)
        let requests = try shadowing.coachingRecovery().suggestions.compactMap { $0.request() }
        XCTAssertEqual(requests.count, 2)

        advance()
        practice(1, 1, .good)
        var before = shadowing.storage.saved
        XCTAssertFalse(shadowing.restoreCoachingRecovery(requests))
        XCTAssertEqual(shadowing.storage.saved, before)

        let fresh = try shadowing.coachingRecovery().suggestions.compactMap { $0.request() }
        XCTAssertEqual(fresh.count, 2)
        let duplicate = try XCTUnwrap(fresh.first)
        XCTAssertFalse(shadowing.restoreCoachingRecovery([duplicate, duplicate]))
        XCTAssertFalse(shadowing.restoreCoachingRecovery([]))
        XCTAssertEqual(shadowing.storage.saved, before)

        var changed = turns
        changed[1].text = "Hello there."
        try saveMap(changed)
        XCTAssertFalse(shadowing.restoreCoachingRecovery(fresh))
        XCTAssertEqual(shadowing.storage.saved, before)
        try saveMap(turns)

        var state = shadowing.storage.saved
        let bob = try XCTUnwrap(fresh.first { $0.id == key(1, 1) })
        let index = try XCTUnwrap(state.decks[1].cards.firstIndex { $0.id == bob.id.cardID })
        state.decks[1].cards[index].coachingRevisions = nil
        let unchanged = state
        XCTAssertThrowsError(try state.restoreCoachingRecovery(fresh, at: clock))
        XCTAssertEqual(state, unchanged)

        let savedData = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        before = shadowing.storage.saved
        XCTAssertFalse(shadowing.restoreCoachingRecovery(fresh))
        XCTAssertFalse(shadowing.dismissCoachingRecovery(duplicate.suggestion))
        XCTAssertEqual(shadowing.storage.saved, before)
        try FileManager.default.removeItem(at: store().fileURL)
        try savedData.write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertEqual(shadowing.storage.saved, before)
    }

    func testKeepingCurrentNotePersistsUntilNoteChanges() throws {
        createDeck()
        scenario(turn: 0)
        let suggestion = try XCTUnwrap(try shadowing.coachingRecovery().suggestions.first)
        XCTAssertTrue(shadowing.dismissCoachingRecovery(suggestion), shadowing.storage.errorText ?? "")
        XCTAssertEqual(card(0, 0)?.coachingNote?.text, "Current cue.")

        shadowing.attach(store())
        var result = try shadowing.coachingRecovery()
        XCTAssertTrue(result.suggestions.isEmpty)
        XCTAssertEqual(result.dismissed.map { $0.id }, [key(0, 0)])
        XCTAssertFalse(shadowing.restoreCoachingRecovery([try XCTUnwrap(suggestion.request())]))

        XCTAssertTrue(shadowing.showDismissedCoachingRecovery([key(0, 0)]))
        XCTAssertEqual(try shadowing.coachingRecovery().suggestions.count, 1)
        XCTAssertNil(shadowing.storage.saved.review.coachingRecoveryDismissals)

        XCTAssertTrue(shadowing.dismissCoachingRecovery(try XCTUnwrap(try shadowing.coachingRecovery().suggestions.first)))
        advance()
        XCTAssertTrue(save("Third cue.", turn: 0))
        advance()
        practice(0, 0, .again)
        result = try shadowing.coachingRecovery()
        XCTAssertEqual(result.suggestions.map { $0.id }, [key(0, 0)])
        XCTAssertTrue(result.dismissed.isEmpty)
    }

    func testExportUsesChosenVersionsAndHidesTranscript() throws {
        createDeck()
        scenario(turn: 0, previous: "First cue.", current: "Second cue.", previousRatings: [.good], currentRatings: [.good, .hard])
        advance()
        XCTAssertTrue(save("Third cue.", turn: 0))
        advance()
        practice(0, 0, .again)

        let suggestion = try XCTUnwrap(try shadowing.coachingRecovery().suggestions.first)
        XCTAssertEqual(suggestion.candidates.map { $0.number }, [1, 2])
        let secondVersion = try XCTUnwrap(suggestion.candidates.last?.revision)
        let output = directory.appendingPathComponent("recovery.md")
        XCTAssertTrue(shadowing.exportCoachingRecovery(to: output, search: "", choices: [key(0, 0): secondVersion.id]))
        var markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Suggested version 2"))
        XCTAssertTrue(markdown.contains("Other previous version 1"))
        XCTAssertTrue(markdown.contains("Transcript hidden"))
        XCTAssertFalse(markdown.contains("Good morning everyone."))

        var settings = shadowing.dailyReview.settings
        settings.hideTranscript = false
        XCTAssertTrue(shadowing.updateReviewSettings(settings))
        XCTAssertTrue(shadowing.exportCoachingRecovery(to: output, search: "morning"))
        markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Good morning everyone."))

        XCTAssertFalse(shadowing.exportCoachingRecovery(to: output, search: "No matching card"))
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), markdown)

        let report = try shadowing.learningReport()
        let view = NSHostingView(rootView: ShadowingCoachingImpactView(shadowing: shadowing, report: report))
        view.frame = NSRect(x: 0, y: 0, width: 900, height: 900)
        view.layoutSubtreeIfNeeded()
    }

    private func prepareSearchableVersions() {
        createTwoDecks()
        scenario(
            turn: 0,
            previous: "Clear vowels.",
            current: "Connect neighboring words.",
            previousRatings: [.good, .good],
            currentRatings: [.good, .hard]
        )
        advance()
        XCTAssertTrue(save("Raise your pitch.", turn: 0, focus: .intonation))
        advance()
        practice(0, 0, .again)
        scenario(
            deck: 1,
            turn: 1,
            previous: "Bob keeps this cue.",
            current: "Bob current cue.",
            previousRatings: [.good, .good],
            currentRatings: [.again]
        )
    }

    func testSearchDefaultsToMatchingPreviousVersionForExportAndRestore() throws {
        prepareSearchableVersions()
        let original = try XCTUnwrap(try shadowing.coachingRecovery().suggestions.first { $0.id == key(0, 0) })
        XCTAssertEqual(original.candidates.map { $0.note.text }, ["Clear vowels.", "Connect neighboring words."])

        let found = try XCTUnwrap(try shadowing.coachingRecovery(search: "ALICE neighboring").suggestions.first)
        XCTAssertEqual(found.id, key(0, 0))
        XCTAssertEqual(found.candidates.map { $0.note.text }, ["Connect neighboring words.", "Clear vowels."])
        XCTAssertEqual(found.request()?.previous.number, 2)

        let rhythm = try XCTUnwrap(try shadowing.coachingRecovery(search: "Alice Rhythm and pauses").suggestions.first)
        XCTAssertEqual(rhythm.request()?.previous.number, 2)

        let broad = try XCTUnwrap(try shadowing.coachingRecovery(search: "Alice").suggestions.first)
        XCTAssertEqual(broad.candidates, original.candidates)
        let current = try XCTUnwrap(try shadowing.coachingRecovery(search: "pitch").suggestions.first)
        XCTAssertEqual(current.candidates, original.candidates)
        let split = try XCTUnwrap(try shadowing.coachingRecovery(search: "neighboring words vowels").suggestions.first)
        XCTAssertEqual(split.request()?.previous.number, 2)

        let output = directory.appendingPathComponent("search.md")
        XCTAssertTrue(shadowing.exportCoachingRecovery(to: output, search: "neighboring"))
        var markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Suggested version 2"))
        XCTAssertTrue(markdown.contains("Other previous version 1"))

        let firstVersion = try XCTUnwrap(original.candidates.first?.revision)
        XCTAssertTrue(shadowing.exportCoachingRecovery(
            to: output,
            search: "neighboring",
            choices: [key(0, 0): firstVersion.id]
        ))
        markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Suggested version 1"))

        advance()
        XCTAssertTrue(shadowing.restoreCoachingRecovery([try XCTUnwrap(found.request())]), shadowing.storage.errorText ?? "")
        XCTAssertEqual(card(0, 0)?.coachingNote?.text, "Connect neighboring words.")
        XCTAssertEqual(card(0, 0)?.coachingRevisions?.last?.note.text, "Raise your pitch.")
    }

    func testSearchSpecificVersionCanBeDismissedAndStaleSearchRestoreFails() throws {
        prepareSearchableVersions()
        let found = try XCTUnwrap(try shadowing.coachingRecovery(search: "neighboring").suggestions.first)
        XCTAssertEqual(found.request()?.previous.number, 2)
        advance()
        practice(0, 0, .hard)
        let before = shadowing.storage.saved
        XCTAssertFalse(shadowing.restoreCoachingRecovery([try XCTUnwrap(found.request())]))
        XCTAssertEqual(shadowing.storage.saved, before)

        let fresh = try XCTUnwrap(try shadowing.coachingRecovery(search: "neighboring").suggestions.first)
        XCTAssertTrue(shadowing.dismissCoachingRecovery(fresh), shadowing.storage.errorText ?? "")
        XCTAssertTrue(try shadowing.coachingRecovery(search: "neighboring").suggestions.isEmpty)
        XCTAssertEqual(try shadowing.coachingRecovery().dismissed.map { $0.id }, [key(0, 0)])
    }
}
