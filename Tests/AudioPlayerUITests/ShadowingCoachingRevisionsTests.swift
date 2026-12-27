import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ShadowingCoachingRevisionsTests: XCTestCase {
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

    private func setPreferences(_ body: (inout ShadowingCoachingImpactPreferences) -> Void) {
        var preferences = shadowing.coachingImpactPreferences
        body(&preferences)
        XCTAssertTrue(shadowing.saveCoachingImpactPreferences(preferences), shadowing.storage.errorText ?? "")
    }

    func testEditsPersistAndCompareEachVersion() throws {
        createTwoDecks()
        practice(0, 0, .again)
        advance()
        XCTAssertTrue(save("Pronounce every word.", turn: 0))
        let original = try XCTUnwrap(card(0, 0)?.coachingNote)
        XCTAssertNil(card(0, 0)?.coachingRevisions)
        advance()
        practice(0, 0, .hard)
        practice(0, 0, .good)

        advance()
        XCTAssertTrue(save("  Pronounce every word.\n", turn: 0))
        XCTAssertNil(card(0, 0)?.coachingRevisions)
        XCTAssertTrue(save("Connect good and morning.", turn: 0, focus: .linking))
        XCTAssertEqual(try revision().note, original)
        XCTAssertEqual(try revision().endedAt, clock)
        XCTAssertEqual(try revision().end, .edited)
        advance()
        practice(0, 0, .easy)
        practice(0, 0, .good)

        shadowing.attach(store())
        XCTAssertFalse(shadowing.storage.loadFailed)
        let result = try comparison()
        XCTAssertEqual(result.versions.map { $0.number }, [1, 2])
        XCTAssertEqual(result.versions.map { $0.score.description }, ["50% (1/2)", "100% (2/2)"])
        XCTAssertEqual(result.versions[1].changeFromPrevious, 50)
        XCTAssertEqual(result.versions[1].changeDescription, "+50 percentage points from previous version")
        XCTAssertEqual(result.highestSuccessIDs, Set([2]))
        XCTAssertFalse(result.versions[0].isCurrent)
        XCTAssertTrue(result.versions[1].isCurrent)
        XCTAssertEqual(result.withoutNote.attempts, 0)
        XCTAssertNil(card(1, 1)?.coachingRevisions)
    }

    func testRestoreStartsNewVersionAndKeepsReplacedNote() throws {
        createDeck()
        XCTAssertTrue(save("First cue.", turn: 0, focus: .rhythm))
        practice(0, 0, .good)
        XCTAssertTrue(save("Second cue.", turn: 0, focus: .stress))
        practice(0, 0, .again)
        let secondNote = try XCTUnwrap(card(0, 0)?.coachingNote)
        let progress = ShadowingProgress(try XCTUnwrap(card(0, 0)))

        XCTAssertTrue(restore(try revision()), shadowing.storage.errorText ?? "")
        let restored = try XCTUnwrap(card(0, 0)?.coachingNote)
        XCTAssertEqual(restored.text, "First cue.")
        XCTAssertEqual(restored.focus, .rhythm)
        XCTAssertEqual(restored.restoredFrom, 1)
        XCTAssertNotEqual(restored.revision, secondNote.revision)
        XCTAssertEqual(try revision(1).note, secondNote)
        XCTAssertEqual(try revision(1).end, .restored)
        XCTAssertEqual(ShadowingProgress(try XCTUnwrap(card(0, 0))), progress)

        var result = try comparison()
        XCTAssertEqual(result.versions.map { $0.number }, [1, 2, 3])
        XCTAssertEqual(result.versions[2].score.attempts, 0)

        XCTAssertTrue(shadowing.startCoachingImpactPractice(preferences: shadowing.coachingImpactPreferences))
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        result = try comparison()
        XCTAssertEqual(result.versions.map { $0.score.attempts }, [1, 1, 1])
        XCTAssertEqual(result.highestSuccessIDs, Set([1, 3]))
        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertEqual(try comparison().versions[2].score.attempts, 0)
        XCTAssertTrue(shadowing.endDailyReview())

        shadowing.attach(store())
        XCTAssertEqual(card(0, 0)?.coachingNote, restored)
        XCTAssertEqual(card(0, 0)?.coachingRevisions?.count, 2)
    }

    func testDeletedNotesRemainAvailableAndCanBeRestored() throws {
        createTwoDecks()
        XCTAssertTrue(save("Deleted cue.", turn: 0, focus: .intonation))
        practice(0, 0, .good)
        advance()
        XCTAssertTrue(removeNote())
        XCTAssertEqual(try revision().end, .deleted)
        XCTAssertEqual(try revision().endedAt, clock)
        advance()
        practice(0, 0, .hard)

        shadowing.attach(store())
        var report = try shadowing.learningReport().coachingImpact
        XCTAssertTrue(report.cards.isEmpty)
        XCTAssertEqual(report.deletedRevisionCards.map { $0.id }, [key(0, 0)])
        XCTAssertEqual(try comparison().versions.map { $0.score.description }, ["100% (1/1)"])
        XCTAssertEqual(try comparison().withoutNote.description, "0% (0/1)")

        var preferences = ShadowingCoachingImpactPreferences()
        preferences.focus = .stress
        XCTAssertTrue(report.visibleDeletedRevisionCards(preferences).isEmpty)
        preferences.focus = .intonation
        XCTAssertEqual(report.visibleDeletedRevisionCards(preferences).count, 1)

        XCTAssertTrue(restore(try revision()))
        report = try shadowing.learningReport().coachingImpact
        XCTAssertTrue(report.deletedRevisionCards.isEmpty)
        XCTAssertEqual(report.cards.count, 1)
        XCTAssertEqual(card(0, 0)?.coachingNote?.createdAt, clock)
        XCTAssertEqual(card(0, 0)?.coachingNote?.text, "Deleted cue.")
        XCTAssertEqual(try comparison().versions.count, 2)

        XCTAssertTrue(removeNote())
        XCTAssertTrue(save("New cue.", turn: 0))
        XCTAssertEqual(try comparison().versions.map { $0.note.text }, ["Deleted cue.", "Deleted cue.", "New cue."])
        XCTAssertNil(card(0, 0)?.coachingNote?.restoredFrom)
    }

    func testConflictsAndFailedWritesPreserveNotesAndHistory() throws {
        createDeck()
        XCTAssertTrue(save("First cue.", turn: 0))
        XCTAssertTrue(save("Second cue.", turn: 0))
        let firstRevision = try revision()
        let stale = try XCTUnwrap(card(0, 0)?.coachingNote)
        XCTAssertTrue(save("Third cue.", turn: 0))
        let target = key(0, 0)
        var before = shadowing.storage.saved

        XCTAssertFalse(shadowing.restoreCoachingRevision(firstRevision, for: target, expectedTurn: turns[0], expectedNote: stale))
        XCTAssertFalse(shadowing.restoreCoachingRevision(firstRevision, for: target, expectedTurn: turns[3], expectedNote: card(0, 0)?.coachingNote))
        XCTAssertFalse(save(" ", turn: 0))
        XCTAssertFalse(shadowing.clearCoachingRevisions(for: target, expected: [firstRevision], expectedNote: card(0, 0)?.coachingNote))
        XCTAssertEqual(shadowing.storage.saved, before)

        var changed = turns
        changed[0].text = "Good afternoon everyone."
        try saveMap(changed)
        XCTAssertFalse(restore(firstRevision))
        XCTAssertEqual(shadowing.storage.saved, before)
        try saveMap(turns)

        let savedData = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        XCTAssertFalse(save("Cannot save.", turn: 0))
        XCTAssertFalse(removeNote())
        XCTAssertFalse(restore(firstRevision))
        XCTAssertFalse(shadowing.clearCoachingRevisions(
            for: target,
            expected: card(0, 0)?.coachingRevisions ?? [],
            expectedNote: card(0, 0)?.coachingNote
        ))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertNotNil(shadowing.storage.errorText)

        try FileManager.default.removeItem(at: store().fileURL)
        try savedData.write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertEqual(shadowing.storage.saved, before)

        before = shadowing.storage.saved
        try Data("broken".utf8).write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertTrue(shadowing.storage.loadFailed)
        XCTAssertFalse(shadowing.restoreCoachingRevision(
            firstRevision,
            for: target,
            expectedTurn: turns[0],
            expectedNote: before.reviewCard(target)?.coachingNote
        ))
    }

    func testChangedTurnsResetProgressAndExcludedCards() throws {
        createTwoDecks()
        XCTAssertTrue(save("Morning cue.", turn: 0))
        practice(0, 0, .good)
        var changed = turns
        changed[0].text = "Good afternoon everyone."
        try saveMap(changed)
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.synchronizeDeck())
        practice(0, 0, .hard)
        XCTAssertTrue(save("Afternoon cue.", turn: 0))
        practice(0, 0, .good)

        var result = try comparison()
        XCTAssertTrue(result.versions[0].outdated)
        XCTAssertEqual(result.versions[0].score.description, "100% (1/1)")
        XCTAssertEqual(result.versions[0].ignoredAttempts, 1)
        XCTAssertEqual(result.versions[1].score.description, "100% (1/1)")
        XCTAssertNil(result.versions[1].changeFromPrevious)
        XCTAssertTrue(result.highestSuccessIDs.isEmpty)

        XCTAssertTrue(restore(try revision()))
        XCTAssertEqual(card(0, 0)?.coachingNote?.turn, changed[0])
        XCTAssertFalse(try comparison().versions[2].outdated)

        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.resetProgress())
        result = try comparison()
        XCTAssertEqual(result.versions.count, 3)
        XCTAssertTrue(result.versions.allSatisfy { $0.score.attempts == 0 })
        practice(0, 0, .easy)
        XCTAssertEqual(try comparison().versions[2].score.attempts, 1)

        XCTAssertTrue(removeNote())
        XCTAssertTrue(shadowing.setReviewDeck(shadowing.storage.saved.decks[0].id, included: false))
        XCTAssertTrue(try shadowing.learningReport().coachingImpact.deletedRevisionCards.isEmpty)
        XCTAssertTrue(shadowing.setReviewDeck(shadowing.storage.saved.decks[0].id, included: true))
        XCTAssertEqual(try shadowing.learningReport().coachingImpact.deletedRevisionCards.count, 1)
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.toggleSuspended(turns[0].id))
        XCTAssertTrue(try shadowing.learningReport().coachingImpact.deletedRevisionCards.isEmpty)
    }

    func testUndoPreservesLatestRevisionHistoryForRemovedAndReaddedCards() throws {
        createTwoDecks()
        XCTAssertTrue(save("Original cue.", turn: 0))
        XCTAssertTrue(save("Separate deck cue.", deck: 1, turn: 1))
        let target = key(0, 0)
        XCTAssertTrue(shadowing.selectDeck(target.deckID))
        XCTAssertTrue(shadowing.removeCard(target.cardID))
        XCTAssertTrue(shadowing.addNewCards(maximumDuration: 30))
        XCTAssertTrue(save("Replacement cue.", turn: 0))
        XCTAssertTrue(save("Edited replacement.", turn: 0))
        XCTAssertTrue(restore(try revision()))
        let latest = try XCTUnwrap(card(0, 0))

        XCTAssertTrue(shadowing.undo())
        XCTAssertNil(shadowing.storage.saved.reviewCard(target))
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.storage.saved.reviewCard(target)?.coachingNote, latest.coachingNote)
        XCTAssertEqual(shadowing.storage.saved.reviewCard(target)?.coachingRevisions, latest.coachingRevisions)
        XCTAssertEqual(card(1, 1)?.coachingNote?.text, "Separate deck cue.")
        XCTAssertNil(card(1, 1)?.coachingRevisions)
    }

    func testRetentionClearingLegacyDataAndInvalidHistory() throws {
        createDeck()
        let target = key(0, 0)
        XCTAssertTrue(save("Legacy cue.", turn: 0))
        XCTAssertTrue(shadowing.storage.change(nil, recordUndo: false) { state in
            _ = try state.changeReviewCard(target) { card in
                card.coachingNote?.identity = nil
                card.coachingNote?.revision = nil
            }
        })
        advance()
        practice(0, 0, .hard)
        XCTAssertTrue(shadowing.storage.change(nil, recordUndo: false) { state in
            for index in state.review.history.indices {
                state.review.history[index].coachingContext = nil
            }
        })
        advance()
        XCTAssertTrue(save("Current cue.", turn: 0))
        advance()
        practice(0, 0, .good)
        XCTAssertEqual(try comparison().versions.map { $0.score.description }, ["0% (0/1)", "100% (1/1)"])

        for index in 0..<52 {
            XCTAssertTrue(save("Cue \(index).", turn: 0))
        }
        let retained = try XCTUnwrap(card(0, 0)?.coachingRevisions)
        XCTAssertEqual(retained.count, ShadowingCard.maximumCoachingRevisions)
        XCTAssertEqual(retained.first?.number, 4)
        XCTAssertEqual(retained.last?.number, 53)
        XCTAssertEqual(try comparison().versions.last?.number, 54)

        var invalid = shadowing.storage.saved
        let index = try XCTUnwrap(invalid.decks[0].cards.firstIndex(where: { $0.id == target.cardID }))
        invalid.decks[0].cards[index].coachingRevisions?[0].note.text = ""
        XCTAssertThrowsError(try invalid.validate())
        invalid = shadowing.storage.saved
        invalid.decks[0].cards[index].coachingRevisions?[1].number = 1
        XCTAssertThrowsError(try invalid.validate())

        XCTAssertTrue(shadowing.selectDeck(target.deckID))
        XCTAssertTrue(shadowing.saveNote("General note", cardID: target.cardID))
        XCTAssertTrue(shadowing.clearCoachingRevisions(for: target, expected: retained, expectedNote: card(0, 0)?.coachingNote))
        XCTAssertNil(card(0, 0)?.coachingRevisions)
        XCTAssertEqual(card(0, 0)?.coachingNote?.text, "Cue 51.")
        XCTAssertTrue(shadowing.undo())
        XCTAssertNil(card(0, 0)?.coachingRevisions)
        XCTAssertFalse(shadowing.clearCoachingRevisions(for: target, expected: [], expectedNote: card(0, 0)?.coachingNote))

        shadowing.attach(store())
        XCTAssertFalse(shadowing.storage.loadFailed)
        XCTAssertEqual(try comparison().versions.map { $0.number }, [1])
    }

    func testMarkdownIncludesRevisionHistoryAndRemembersExportChoice() throws {
        createTwoDecks()
        XCTAssertTrue(save("Original cue.\nSecond line.", turn: 0))
        practice(0, 0, .good)
        XCTAssertTrue(save("Updated cue.", turn: 0, focus: .rhythm))
        practice(0, 0, .hard)
        XCTAssertTrue(save("Bob's deleted cue.", deck: 1, turn: 1, focus: .stress))
        XCTAssertTrue(removeNote(deck: 1, turn: 1))

        let output = directory.appendingPathComponent("revisions.md")
        let learning = directory.appendingPathComponent("learning.md")
        XCTAssertTrue(shadowing.exportCoachingImpact(to: output))
        var markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Coaching revision history:"))
        XCTAssertTrue(markdown.contains("Version 1 (Edited, Pronunciation"))
        XCTAssertTrue(markdown.contains("100% (1/1); highest success rate"))
        XCTAssertTrue(markdown.contains("      Second line."))
        XCTAssertTrue(markdown.contains("### Deleted coaching notes"))
        XCTAssertTrue(markdown.contains("Bob's deleted cue."))
        XCTAssertFalse(markdown.contains("Good morning everyone."))

        XCTAssertTrue(shadowing.exportLearningReport(to: learning))
        XCTAssertTrue(try String(contentsOf: learning, encoding: .utf8).contains("Bob's deleted cue."))

        setPreferences { $0.includeRevisions = false }
        shadowing.attach(store())
        XCTAssertFalse(shadowing.coachingImpactPreferences.showsRevisions)
        XCTAssertTrue(shadowing.exportCoachingImpact(to: output))
        markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertFalse(markdown.contains("Coaching revision history:"))
        XCTAssertFalse(markdown.contains("Bob's deleted cue."))
        XCTAssertTrue(markdown.contains("Updated cue."))

        XCTAssertTrue(removeNote())
        XCTAssertFalse(shadowing.exportCoachingImpact(to: output))
        setPreferences { $0.includeRevisions = nil }
        XCTAssertTrue(shadowing.exportCoachingImpact(to: output))
        XCTAssertTrue(try String(contentsOf: output, encoding: .utf8).contains("### Deleted coaching notes"))

        let target = key(0, 0)
        let report = try shadowing.learningReport().coachingImpact
        let deleted = try XCTUnwrap(report.deletedRevisionCards.first { $0.id == target })
        let view = NSHostingView(rootView: ShadowingCoachingRevisionsView(
            shadowing: shadowing,
            entry: deleted.entry,
            comparison: deleted.comparison
        ))
        view.frame = NSRect(x: 0, y: 0, width: 800, height: 500)
        view.layoutSubtreeIfNeeded()

        XCTAssertTrue(shadowing.clearCoachingRevisions(
            for: target,
            expected: card(0, 0)?.coachingRevisions ?? [],
            expectedNote: nil
        ))
        XCTAssertEqual(try shadowing.learningReport().coachingImpact.deletedRevisionCards.map { $0.id }, [key(1, 1)])
    }
}
