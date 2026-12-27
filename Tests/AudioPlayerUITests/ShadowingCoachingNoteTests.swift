import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ShadowingCoachingNoteTests: XCTestCase {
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

    private func summaryID() throws -> String {
        try XCTUnwrap(shadowing.dailyReview.session).focusedIdentifier
    }

    private func finish(_ ratings: [UUID: ShadowingRating]) throws {
        var steps = 0
        while let item = shadowing.activeReviewItem {
            steps += 1
            guard steps <= 20 else {
                XCTFail("Focused practice did not finish")
                return
            }
            if let rating = ratings[item.key.cardID] {
                XCTAssertTrue(shadowing.rateDailyReview(rating), shadowing.storage.errorText ?? "")
            } else {
                XCTAssertTrue(shadowing.skipDailyReview(), shadowing.storage.errorText ?? "")
            }
        }
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, true)
    }

    private func completeMixedSession() throws -> String {
        prepareCards()
        XCTAssertTrue(shadowing.startFocusedPractice())
        var steps = 0
        while let item = shadowing.activeReviewItem {
            steps += 1
            guard steps <= 20 else {
                XCTFail("Focused practice did not finish")
                break
            }
            if item.key.cardID == turns[0].id {
                XCTAssertTrue(shadowing.rateDailyReview(item.retry ? .good : .again))
            } else if item.key.cardID == turns[3].id {
                XCTAssertTrue(shadowing.rateDailyReview(.again))
            } else if item.key.cardID == turns[1].id {
                XCTAssertTrue(shadowing.rateDailyReview(.hard))
            } else {
                XCTAssertTrue(shadowing.skipDailyReview())
            }
        }
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, true)
        return try summaryID()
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

    func testCreateEditDeleteAndPersistWithoutChangingProgress() throws {
        let id = try completeMixedSession()
        let target = key(0, 3)
        XCTAssertTrue(shadowing.selectDeck(target.deckID))
        XCTAssertTrue(shadowing.saveNote("General card note", cardID: target.cardID))
        let before = try XCTUnwrap(card(0, 3))
        let undo = shadowing.dailyReview.lastUndo
        let created = clock

        XCTAssertTrue(save("  Stress the word continue.\r\nPause before it.  \n", turn: 3, focus: .stress))
        let firstNote = try XCTUnwrap(card(0, 3)?.coachingNote)
        XCTAssertEqual(firstNote.text, "Stress the word continue.\nPause before it.")
        XCTAssertEqual(firstNote.focus, .stress)
        XCTAssertEqual(firstNote.createdAt, created)
        XCTAssertEqual(firstNote.updatedAt, created)
        var unchanged = try XCTUnwrap(card(0, 3))
        unchanged.coachingNote = nil
        XCTAssertEqual(unchanged, before)
        XCTAssertEqual(shadowing.dailyReview.lastUndo, undo)
        XCTAssertNil(card(1, 1)?.coachingNote)

        clock = clock.addingTimeInterval(60)
        XCTAssertTrue(save(firstNote.text, turn: 3, focus: .stress))
        XCTAssertEqual(card(0, 3)?.coachingNote, firstNote)

        XCTAssertTrue(save("Connect let and us.", turn: 3, focus: .linking))
        shadowing.attach(store())
        let edited = try XCTUnwrap(card(0, 3)?.coachingNote)
        XCTAssertEqual(edited.text, "Connect let and us.")
        XCTAssertEqual(edited.focus, .linking)
        XCTAssertEqual(edited.createdAt, created)
        XCTAssertEqual(edited.updatedAt, clock)
        XCTAssertEqual(try shadowing.focusedSummary(id).cards.first(where: { $0.key == target })?.coachingNote, edited)

        XCTAssertTrue(shadowing.deleteCoachingNote(for: target, expectedNote: edited))
        shadowing.attach(store())
        var deleted = try XCTUnwrap(card(0, 3))
        XCTAssertEqual(deleted.coachingRevisions?.map { $0.note }, [firstNote, edited])
        XCTAssertEqual(deleted.coachingRevisions?.map { $0.end }, [.edited, .deleted])
        deleted.coachingRevisions = nil
        XCTAssertEqual(deleted, before)
        XCTAssertFalse(shadowing.deleteCoachingNote(for: target, expectedNote: nil))
    }

    func testNotesCarryIntoFollowUpAndSurviveRemovedSummary() throws {
        prepareCards()
        XCTAssertTrue(shadowing.startFocusedPractice())
        let active = try XCTUnwrap(shadowing.activeReviewItem)
        XCTAssertEqual(active.key, key(0, 0))
        let sessionBefore = shadowing.dailyReview.session
        XCTAssertTrue(save("Lower your voice at the end.", turn: 0, focus: .intonation))
        XCTAssertEqual(shadowing.dailyReview.session, sessionBefore)
        XCTAssertEqual(shadowing.activeReviewCard?.coachingNote?.text, "Lower your voice at the end.")

        try finish([turns[0].id: .hard, turns[3].id: .hard, turns[1].id: .good, turns[4].id: .hard])
        let id = try summaryID()
        XCTAssertTrue(save("Make the final sound clear.", deck: 1, turn: 1))
        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertEqual(card(0, 0)?.coachingNote?.focus, .intonation)
        XCTAssertEqual(card(1, 1)?.coachingNote?.text, "Make the final sound clear.")
        XCTAssertTrue(shadowing.resumeDailyReview())
        XCTAssertTrue(shadowing.finishFocusedPracticeEarly())

        XCTAssertTrue(shadowing.startFocusedFollowUp(id), shadowing.storage.errorText ?? "")
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 0))
        XCTAssertEqual(shadowing.activeReviewCard?.coachingNote?.text, "Lower your voice at the end.")
        XCTAssertTrue(shadowing.finishFocusedPracticeEarly())
        XCTAssertTrue(shadowing.deleteFocusedSummary(id))

        shadowing.attach(store())
        XCTAssertEqual(card(0, 0)?.coachingNote?.text, "Lower your voice at the end.")
        XCTAssertTrue(shadowing.selectDeck(key(0, 0).deckID))
        XCTAssertTrue(shadowing.start(cardID: turns[0].id))
        XCTAssertEqual(shadowing.activeCard?.coachingNote?.focus, .intonation)
    }

    func testFilteringSearchingAndMarkdownExport() throws {
        let id = try completeMixedSession()
        XCTAssertTrue(save("Say café slowly.\n\nKeep the ending short.", turn: 3, focus: .rhythm))
        XCTAssertTrue(save("Emphasize Hello.", deck: 1, turn: 1, focus: .stress))
        XCTAssertTrue(save("Remembered after retry.", turn: 0, focus: .stress))
        let summary = try shadowing.focusedSummary(id)
        let library = shadowing.tracks

        func keys(_ query: ShadowingCoachingQuery, transcripts: Bool = false) -> Set<ShadowingReviewKey> {
            Set(summary.filteredCards(query, tracks: library, includeTranscript: transcripts).map { $0.key })
        }

        XCTAssertEqual(keys(ShadowingCoachingQuery()), Set(summary.cards.map { $0.key }))
        XCTAssertEqual(
            keys(ShadowingCoachingQuery(filter: .withNotes)),
            Set([key(0, 0), key(0, 3), key(1, 1)])
        )
        XCTAssertEqual(keys(ShadowingCoachingQuery(filter: .withoutNotes)), Set([key(0, 4)]))
        XCTAssertTrue(keys(ShadowingCoachingQuery(filter: .difficultWithoutNotes)).isEmpty)
        XCTAssertEqual(
            keys(ShadowingCoachingQuery(focus: .stress)),
            Set([key(0, 0), key(1, 1)])
        )
        XCTAssertEqual(keys(ShadowingCoachingQuery(text: "  CAFE   panel ")), Set([key(0, 3)]))
        XCTAssertTrue(keys(ShadowingCoachingQuery(text: "next time")).isEmpty)
        XCTAssertEqual(keys(ShadowingCoachingQuery(text: "next time"), transcripts: true), Set([key(0, 4)]))

        let output = directory.appendingPathComponent("summary.md")
        XCTAssertTrue(shadowing.exportFocusedSummary(id, to: output))
        let full = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(full.contains("  - Coaching note (Rhythm and pauses): Say café slowly.\n    Keep the ending short.\n"))
        XCTAssertTrue(full.contains("Coaching note (Word stress): Emphasize Hello."))
        XCTAssertFalse(full.contains("Filtered cards:"))

        let query = ShadowingCoachingQuery(filter: .withNotes, focus: .rhythm)
        let filteredOutput = directory.appendingPathComponent("filtered.md")
        XCTAssertTrue(shadowing.exportFilteredFocusedSummary(id, query: query, to: filteredOutput))
        let filtered = try String(contentsOf: filteredOutput, encoding: .utf8)
        XCTAssertTrue(filtered.contains("Filtered cards: 1 of 4"))
        XCTAssertTrue(filtered.contains("Coaching focus: Rhythm and pauses"))
        XCTAssertTrue(filtered.contains("Say café slowly."))
        XCTAssertFalse(filtered.contains("Emphasize Hello."))

        let empty = directory.appendingPathComponent("empty.md")
        XCTAssertFalse(shadowing.exportFilteredFocusedSummary(
            id,
            query: ShadowingCoachingQuery(text: "no matching content"),
            to: empty
        ))
        XCTAssertFalse(FileManager.default.fileExists(atPath: empty.path))
        XCTAssertFalse(shadowing.exportFilteredFocusedSummary(id, query: query, to: store().fileURL))

        XCTAssertTrue(shadowing.deleteCoachingNote(for: key(1, 1), expectedNote: card(1, 1)?.coachingNote))
        let after = try shadowing.focusedSummary(id)
        XCTAssertEqual(
            after.filteredCards(
                ShadowingCoachingQuery(filter: .difficultWithoutNotes),
                tracks: library,
                includeTranscript: false
            ).map { $0.key },
            [key(1, 1)]
        )
        XCTAssertTrue(shadowing.exportFocusedSummary(id, to: output))
        XCTAssertFalse(try String(contentsOf: output, encoding: .utf8).contains("Emphasize Hello."))
    }

    func testFilteredFollowUpAndDeckSearch() throws {
        let id = try completeMixedSession()
        XCTAssertTrue(save("Join the two words.", turn: 3, focus: .linking))
        XCTAssertTrue(save("Speak softly.", turn: 4, focus: .pronunciation))

        let before = shadowing.storage.saved
        XCTAssertFalse(shadowing.selectFilteredFollowUpCards(
            id,
            query: ShadowingCoachingQuery(text: "nothing matches this")
        ))
        XCTAssertEqual(shadowing.storage.saved, before)

        XCTAssertTrue(shadowing.selectFilteredFollowUpCards(
            id,
            query: ShadowingCoachingQuery(focus: .linking)
        ))
        let plan = try shadowing.focusedSummary(id).followUpPlan(settings: shadowing.dailyReview.settings)
        XCTAssertEqual(plan.items.map { $0.key }, [key(0, 3)])

        XCTAssertTrue(shadowing.selectDeck(key(0, 0).deckID))
        shadowing.filter = .coaching
        XCTAssertEqual(Set(shadowing.visibleCards.map { $0.id }), Set([turns[3].id, turns[4].id]))
        shadowing.filter = .all
        shadowing.coachingSearch = "SOFTLY"
        XCTAssertEqual(shadowing.visibleCards.map { $0.id }, [turns[4].id])
        shadowing.filter = .suspended
        XCTAssertTrue(shadowing.visibleCards.isEmpty)
        shadowing.filter = .all
        shadowing.coachingSearch = ""
        XCTAssertEqual(shadowing.visibleCards.count, shadowing.deck?.cards.count)

        let deckOutput = directory.appendingPathComponent("deck.md")
        XCTAssertTrue(shadowing.export(to: deckOutput))
        let deckMarkdown = try String(contentsOf: deckOutput, encoding: .utf8)
        XCTAssertTrue(deckMarkdown.contains("Coaching note (Linking sounds): Join the two words."))

        XCTAssertTrue(shadowing.startFocusedFollowUp(id))
        XCTAssertEqual(shadowing.dailyReview.session?.items.map { $0.key }, [key(0, 3)])
        XCTAssertEqual(shadowing.activeReviewCard?.coachingNote?.text, "Join the two words.")
    }

    func testInvalidConflictingAndFailedWritesKeepSavedNote() throws {
        let id = try completeMixedSession()
        let target = key(0, 3)
        XCTAssertTrue(save(String(repeating: "a", count: 1000), turn: 3))
        let saved = try XCTUnwrap(card(0, 3)?.coachingNote)
        let before = shadowing.storage.saved

        for invalid in ["", " \n\t ", String(repeating: "a", count: 1001), "Bad\u{0000}note"] {
            XCTAssertFalse(save(invalid, turn: 3))
            XCTAssertNotNil(shadowing.storage.errorText)
            XCTAssertEqual(shadowing.storage.saved, before)
        }

        XCTAssertFalse(shadowing.saveCoachingNote(
            "Overwrite",
            focus: .stress,
            for: target,
            expectedTurn: turns[3],
            expectedNote: nil
        ))
        XCTAssertFalse(shadowing.deleteCoachingNote(for: target, expectedNote: nil))
        XCTAssertEqual(shadowing.storage.saved, before)

        let data = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        XCTAssertFalse(save("Cannot save this", turn: 3))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertNotNil(shadowing.storage.errorText)
        XCTAssertFalse(shadowing.deleteCoachingNote(for: target, expectedNote: saved))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertEqual(try shadowing.focusedSummary(id).cards.first(where: { $0.key == target })?.coachingNote, saved)

        try FileManager.default.removeItem(at: store().fileURL)
        try data.write(to: store().fileURL)
        XCTAssertTrue(save("Saved after retry", turn: 3))
        XCTAssertNil(shadowing.storage.errorText)

        try Data("not json".utf8).write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertTrue(shadowing.storage.loadFailed)
        XCTAssertFalse(shadowing.saveCoachingNote(
            "Blocked",
            focus: .stress,
            for: target,
            expectedTurn: turns[3],
            expectedNote: nil
        ))
        XCTAssertEqual(try String(contentsOf: store().fileURL, encoding: .utf8), "not json")
    }

    func testChangedAndRemovedCardsAndUndoPreserveNotes() throws {
        let id = try completeMixedSession()
        let target = key(0, 3)
        XCTAssertTrue(shadowing.selectDeck(target.deckID))
        XCTAssertTrue(shadowing.renameDeck("Renamed Practice"))
        XCTAssertTrue(save("Original pronunciation cue.", turn: 3))
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.deck?.name, "Daily Practice")
        XCTAssertEqual(card(0, 3)?.coachingNote?.text, "Original pronunciation cue.")

        XCTAssertTrue(shadowing.deleteDeck())
        XCTAssertNil(shadowing.storage.saved.reviewCard(target))
        XCTAssertFalse(shadowing.saveCoachingNote(
            "Missing card",
            focus: .pronunciation,
            for: target,
            expectedTurn: turns[3],
            expectedNote: nil
        ))
        XCTAssertNil(try shadowing.focusedSummary(id).cards.first(where: { $0.key == target })?.coachingNote)
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.storage.saved.reviewCard(target)?.coachingNote?.text, "Original pronunciation cue.")

        XCTAssertTrue(shadowing.selectDeck(target.deckID))
        var changed = turns
        changed[3].text = "A changed sentence."
        try saveMap(changed)
        XCTAssertTrue(shadowing.synchronizeDeck())
        let note = try XCTUnwrap(shadowing.storage.saved.reviewCard(target)?.coachingNote)
        XCTAssertEqual(note.turn, turns[3])
        XCTAssertTrue(try shadowing.focusedSummary(id).markdown(tracks: shadowing.tracks)
            .contains("Coaching note was written before this speaker turn changed"))

        XCTAssertFalse(shadowing.saveCoachingNote(
            "Stale edit",
            focus: .pronunciation,
            for: target,
            expectedTurn: turns[3],
            expectedNote: note
        ))
        XCTAssertTrue(save("Updated pronunciation cue.", turn: 3))
        XCTAssertEqual(shadowing.storage.saved.reviewCard(target)?.coachingNote?.turn, changed[3])
    }

    func testLegacyCardsAndInvalidStoredNotes() throws {
        createDeck()
        practice(0, 0, .hard)
        let data = try Data(contentsOf: store().fileURL)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("coachingNote"))
        shadowing.attach(store())
        XCTAssertFalse(shadowing.storage.loadFailed)
        XCTAssertNil(card(0, 0)?.coachingNote)

        XCTAssertTrue(save("Valid note", turn: 0))
        var state = shadowing.storage.saved
        let index = try XCTUnwrap(state.decks[0].cards.firstIndex(where: { $0.id == turns[0].id }))
        state.decks[0].cards[index].coachingNote?.text = " "
        XCTAssertThrowsError(try state.validate())

        state = shadowing.storage.saved
        state.decks[0].cards[index].coachingNote?.text = ""
        let invalid = try JSONEncoder().encode(state)
        try invalid.write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertTrue(shadowing.storage.loadFailed)
    }

    func testCoachingViewsRenderDuringPracticeAndInSummary() throws {
        prepareCards()
        XCTAssertTrue(shadowing.startFocusedPractice())
        XCTAssertTrue(save("Practice this sound.", turn: 0))
        let active = NSHostingView(rootView: ShadowingDailyReviewView(shadowing: shadowing))
        active.frame = NSRect(x: 0, y: 0, width: 1000, height: 740)
        active.layoutSubtreeIfNeeded()

        XCTAssertTrue(shadowing.finishFocusedPracticeEarly())
        let id = try summaryID()
        let summary = NSHostingView(rootView: ShadowingFocusedSummaryView(shadowing: shadowing, identifier: id))
        summary.frame = NSRect(x: 0, y: 0, width: 1000, height: 740)
        summary.layoutSubtreeIfNeeded()

        let deck = NSHostingView(rootView: SpeakerShadowingView(model: player, onClose: {}))
        deck.frame = NSRect(x: 0, y: 0, width: 1000, height: 740)
        deck.layoutSubtreeIfNeeded()
        XCTAssertEqual(card(0, 0)?.coachingNote?.text, "Practice this sound.")
    }

    func testUndoKeepsLatestCoachingNoteAfterRemovingAndReaddingCard() throws {
        createTwoDecks()
        XCTAssertTrue(shadowing.createDeck(name: "Another Alice Practice", speaker: "Alice", maximumDuration: 30, limit: 20))
        XCTAssertTrue(save("Original cue.", deck: 0, turn: 0))
        XCTAssertTrue(save("Separate deck cue.", deck: 2, turn: 0))
        let target = key(0, 0)
        let other = key(2, 0)
        let otherNote = shadowing.storage.saved.reviewCard(other)?.coachingNote

        XCTAssertTrue(shadowing.selectDeck(target.deckID))
        XCTAssertTrue(shadowing.removeCard(target.cardID))
        XCTAssertTrue(shadowing.addNewCards(maximumDuration: 30))
        XCTAssertNotNil(shadowing.storage.saved.reviewCard(target))
        XCTAssertNil(shadowing.storage.saved.reviewCard(target)?.coachingNote)
        XCTAssertTrue(save("Latest cue.", deck: 0, turn: 0, focus: .intonation))
        let latest = try XCTUnwrap(shadowing.storage.saved.reviewCard(target)?.coachingNote)

        XCTAssertTrue(shadowing.undo())
        XCTAssertNil(shadowing.storage.saved.reviewCard(target))
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.storage.saved.reviewCard(target)?.coachingNote, latest)
        XCTAssertEqual(shadowing.storage.saved.reviewCard(other)?.coachingNote, otherNote)

        shadowing.attach(store())
        XCTAssertEqual(shadowing.storage.saved.reviewCard(target)?.coachingNote, latest)
        XCTAssertEqual(shadowing.storage.saved.reviewCard(other)?.coachingNote, otherNote)
    }

    func testUndoDoesNotRestoreDeletedCoachingNoteAfterSynchronizingCard() throws {
        createDeck()
        let target = key(0, 0)
        XCTAssertTrue(save("Original cue.", turn: 0))
        try saveMap(turns.enumerated().filter { $0.offset != 0 }.map { $0.element })
        XCTAssertTrue(shadowing.synchronizeDeck())
        XCTAssertNil(shadowing.storage.saved.reviewCard(target))
        try saveMap(turns)
        XCTAssertTrue(shadowing.addNewCards(maximumDuration: 30))
        XCTAssertTrue(save("Replacement cue.", turn: 0))
        let replacement = try XCTUnwrap(shadowing.storage.saved.reviewCard(target)?.coachingNote)
        XCTAssertTrue(shadowing.deleteCoachingNote(for: target, expectedNote: replacement))

        XCTAssertTrue(shadowing.undo())
        XCTAssertNil(shadowing.storage.saved.reviewCard(target))
        XCTAssertTrue(shadowing.undo())
        let restored = try XCTUnwrap(shadowing.storage.saved.reviewCard(target))
        XCTAssertNil(restored.coachingNote)
        shadowing.attach(store())
        XCTAssertNotNil(shadowing.storage.saved.reviewCard(target))
        XCTAssertNil(shadowing.storage.saved.reviewCard(target)?.coachingNote)
    }

    func testFailedCoachingChangesLeaveUndoHistoryUnchanged() throws {
        createDeck()
        let target = key(0, 0)
        XCTAssertTrue(save("Original cue.", turn: 0))
        XCTAssertTrue(shadowing.removeCard(target.cardID))
        XCTAssertTrue(shadowing.addNewCards(maximumDuration: 30))
        let history = shadowing.storage.undoStack
        let before = shadowing.storage.saved

        XCTAssertFalse(save(" ", turn: 0))
        XCTAssertFalse(shadowing.saveCoachingNote(
            "Conflicting cue.",
            focus: .stress,
            for: target,
            expectedTurn: turns[0],
            expectedNote: history[1].reviewCard(target)?.coachingNote
        ))
        XCTAssertFalse(shadowing.deleteCoachingNote(for: target, expectedNote: nil))

        let data = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        XCTAssertFalse(save("Cannot save this.", turn: 0))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertEqual(shadowing.storage.undoStack, history)

        try FileManager.default.removeItem(at: store().fileURL)
        try data.write(to: store().fileURL)
        XCTAssertTrue(shadowing.undo())
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.storage.saved.reviewCard(target)?.coachingNote?.text, "Original cue.")
    }
}
