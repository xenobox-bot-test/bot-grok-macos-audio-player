import XCTest
@testable import AudioPlayerCore

final class MiniPlayerFlashcardsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let trackID = UUID()

    private func draft(_ question: String = "What helps memory?", answer: String = "Sleep", track: UUID? = nil) -> MiniPlayerFlashcardDraft {
        MiniPlayerFlashcardDraft(trackID: track ?? trackID, episodeTitle: "Episode", position: 65, question: question, answer: answer)
    }

    func testTranscriptDraftHidesAMeaningfulWordAndKeepsPunctuation() throws {
        let cue = TranscriptCue(id: 0, startTime: 12, endTime: 15, text: "Sleep improves memory.")
        let result = try MiniPlayerFlashcards.draft(from: cue, trackID: trackID, episodeTitle: "Episode")
        XCTAssertEqual(result.question, "Fill in the blank: Sleep _____ memory.")
        XCTAssertEqual(result.answer, "Sleep improves memory.")
        XCTAssertEqual(result.trackID, trackID)
        XCTAssertEqual(result.position, 12)
    }

    func testShortTranscriptLineCreatesARecallQuestion() throws {
        let cue = TranscriptCue(id: 0, startTime: 5, endTime: 6, text: "Yes, I do.")
        let result = try MiniPlayerFlashcards.draft(from: cue, trackID: trackID, episodeTitle: "Episode")
        XCTAssertEqual(result.question, "What was said at 0:05 in Episode?")
        let blank = TranscriptCue(id: 1, startTime: 6, endTime: 7, text: " \n ")
        XCTAssertThrowsError(try MiniPlayerFlashcards.draft(from: blank, trackID: trackID, episodeTitle: "Episode")) {
            XCTAssertEqual($0 as? MiniPlayerFlashcardError, .emptyAnswer)
        }
    }

    func testSavingValidatesAndRejectsDuplicates() throws {
        let deck = try MiniPlayerFlashcards.saving(draft("  What helps memory?\n", answer: " Sleep "), in: MiniPlayerFlashcardDeck(), now: now)
        XCTAssertEqual(deck.cards.count, 1)
        XCTAssertEqual(deck.cards[0].question, "What helps memory?")
        XCTAssertEqual(deck.cards[0].answer, "Sleep")
        XCTAssertEqual(deck.cards[0].dueAt, now)
        XCTAssertThrowsError(try MiniPlayerFlashcards.saving(draft("WHAT HELPS MEMORY?", answer: "sleep"), in: deck, now: now)) {
            XCTAssertEqual($0 as? MiniPlayerFlashcardError, .duplicate)
        }
        XCTAssertThrowsError(try MiniPlayerFlashcards.saving(draft(" "), in: deck, now: now)) {
            XCTAssertEqual($0 as? MiniPlayerFlashcardError, .emptyQuestion)
        }
        XCTAssertThrowsError(try MiniPlayerFlashcards.saving(draft("Other", answer: ""), in: deck, now: now)) {
            XCTAssertEqual($0 as? MiniPlayerFlashcardError, .emptyAnswer)
        }
        XCTAssertThrowsError(try MiniPlayerFlashcards.saving(draft(String(repeating: "a", count: 501)), in: deck, now: now)) {
            XCTAssertEqual($0 as? MiniPlayerFlashcardError, .tooLong)
        }
        let other = try MiniPlayerFlashcards.saving(draft(track: UUID()), in: deck, now: now)
        XCTAssertEqual(other.cards.count, 2)
    }

    func testRatingsScheduleIncreasingIntervalsAndAgainResets() throws {
        let original = try MiniPlayerFlashcards.saving(draft(), in: MiniPlayerFlashcardDeck(), now: now).cards[0]
        XCTAssertEqual(original.ratingTitle(.good, now: now), "Good (1 day)")
        let good = original.rated(.good, now: now)
        XCTAssertEqual(good.dueAt, now.addingTimeInterval(86_400))
        XCTAssertEqual(good.level, 1)
        let easy = good.rated(.easy, now: now)
        XCTAssertEqual(easy.level, 3)
        XCTAssertEqual(easy.dueAt, now.addingTimeInterval(7 * 86_400))
        let again = easy.rated(.again, now: now)
        XCTAssertEqual(again.level, 0)
        XCTAssertEqual(again.dueAt, now.addingTimeInterval(600))
        XCTAssertEqual(again.reviewCount, 3)
        var maximum = original
        for _ in 0..<10 {
            maximum = maximum.rated(.easy, now: now)
        }
        XCTAssertEqual(maximum.level, MiniPlayerFlashcards.intervalDays.count)
        XCTAssertEqual(maximum.ratingTitle(.easy, now: now), "Easy (60 days)")
    }

    func testEditingContentResetsScheduleAndMissingCardFails() throws {
        var deck = try MiniPlayerFlashcards.saving(draft(), in: MiniPlayerFlashcardDeck(), now: now)
        deck.cards[0] = deck.cards[0].rated(.easy, now: now)
        let unchanged = try MiniPlayerFlashcards.saving(deck.cards[0].draft, in: deck, now: now)
        XCTAssertEqual(unchanged, deck)
        var edit = deck.cards[0].draft
        edit.answer = "A full night of sleep"
        let edited = try MiniPlayerFlashcards.saving(edit, in: deck, now: now)
        XCTAssertEqual(edited.cards[0].id, deck.cards[0].id)
        XCTAssertEqual(edited.cards[0].level, 0)
        XCTAssertEqual(edited.cards[0].dueAt, now)
        XCTAssertThrowsError(try MiniPlayerFlashcards.saving(edit, in: MiniPlayerFlashcardDeck(), now: now)) {
            XCTAssertEqual($0 as? MiniPlayerFlashcardError, .missingCard)
        }
    }

    func testScopeDueOrderAndSearch() throws {
        let otherID = UUID()
        var deck = try MiniPlayerFlashcards.saving(draft("First?", answer: "Alpha"), in: MiniPlayerFlashcardDeck(), now: now)
        deck = try MiniPlayerFlashcards.saving(draft("Second?", answer: "Café"), in: deck, now: now.addingTimeInterval(-60))
        deck = try MiniPlayerFlashcards.saving(draft("Third?", answer: "Gamma", track: otherID), in: deck, now: now.addingTimeInterval(60))
        XCTAssertEqual(MiniPlayerFlashcards.due(deck.cards, now: now).map(\.question), ["Second?", "First?"])
        XCTAssertEqual(MiniPlayerFlashcards.matching(deck.cards, search: "cafe").map(\.question), ["Second?"])
        deck.scope = .currentEpisode
        XCTAssertEqual(MiniPlayerFlashcards.scoped(deck, currentTrackID: otherID).map(\.question), ["Third?"])
        XCTAssertTrue(MiniPlayerFlashcards.scoped(deck, currentTrackID: nil).isEmpty)
        deck.scope = .allEpisodes
        XCTAssertEqual(MiniPlayerFlashcards.scoped(deck, currentTrackID: nil).count, 3)
        let data = try JSONEncoder().encode(deck)
        XCTAssertEqual(try JSONDecoder().decode(MiniPlayerFlashcardDeck.self, from: data), deck)
    }
}
