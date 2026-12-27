import Foundation
import XCTest
@testable import AudioPlayerCore

final class DictationReviewTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let trackID = UUID()

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func attempt(
        _ text: String = "Today we talk about sleep",
        answer: String = "Today we talk sleep",
        number: Int = 1,
        revealed: Bool = false,
        track: UUID? = nil
    ) -> DictationReviewAttempt {
        DictationReviewAttempt(
            trackID: track ?? trackID,
            episodeTitle: "Episode",
            lineID: text,
            startTime: 10,
            endTime: 14,
            text: text,
            answer: answer,
            revealed: revealed,
            attemptNumber: number,
            date: start
        )
    }

    func testCollectsPhrasesAndIgnoresCorrectAndRepeatedSources() throws {
        var state = DictationReviewState()
        XCTAssertEqual(try state.collect(attempt(answer: "Today we talk about sleep")), 0)
        XCTAssertTrue(state.cards.isEmpty)

        let missed = attempt(answer: "Today we discuss", number: 2)
        XCTAssertEqual(try state.collect(missed), 1)
        XCTAssertEqual(state.cards[0].target, "talk about sleep")
        XCTAssertEqual(state.cards[0].previousAnswer, "discuss")
        XCTAssertEqual(state.cards[0].maskedContext, "Today we _____ _____ _____")
        XCTAssertEqual(try state.collect(missed), 0)
        XCTAssertEqual(state.cards[0].occurrences, 1)

        XCTAssertEqual(try state.collect(attempt(answer: "Today we talk about", number: 3)), 1)
        XCTAssertEqual(state.cards.count, 2)
        XCTAssertEqual(try state.collect(attempt(answer: "Today we talk about", number: 4)), 0)
        XCTAssertEqual(state.cards[1].occurrences, 2)
    }

    func testExtraWordsAndRevealedLinesCreateReviewCards() throws {
        var state = DictationReviewState()
        try state.collect(attempt("Sleep helps memory", answer: "Sleep really helps memory"))
        XCTAssertEqual(state.cards.map(\.target), ["Sleep helps"])
        XCTAssertEqual(state.cards[0].previousAnswer, "really")

        let long = (1...14).map { "word\($0)" }.joined(separator: " ")
        try state.collect(attempt(long, answer: "", number: 2, revealed: true))
        XCTAssertEqual(state.cards.count, 3)
        XCTAssertEqual(DictationPractice.words(state.cards[1].target).count, 12)
        XCTAssertEqual(state.cards[2].target, "word13 word14")
    }

    func testSuccessfulReviewsExpandIntervalsAndLapseReturnsQuickly() throws {
        var state = DictationReviewState()
        try state.collect(attempt())
        var date = start
        let expectedDays: [Double] = [1, 3, 7.5, 18.75, 46.875]
        for days in expectedDays {
            try state.startSession(now: date, calendar: calendar)
            try state.checkAnswer("ABOUT!")
            XCTAssertEqual(state.allowedGrades, [.hard, .good, .easy])
            try state.grade(.good, now: date, calendar: calendar)
            XCTAssertEqual(state.cards[0].intervalDays, days, accuracy: 0.001)
            XCTAssertTrue(state.dueCards(at: date).isEmpty)
            date = state.cards[0].dueAt
        }
        XCTAssertTrue(state.cards[0].isMastered)

        try state.startSession(now: date, calendar: calendar)
        try state.checkAnswer("around")
        XCTAssertEqual(state.allowedGrades, [.again])
        XCTAssertThrowsError(try state.grade(.good, now: date, calendar: calendar))
        try state.grade(.again, now: date, calendar: calendar)
        XCTAssertEqual(state.cards[0].lapses, 1)
        XCTAssertEqual(state.cards[0].repetitions, 0)
        XCTAssertEqual(state.cards[0].dueAt, date.addingTimeInterval(600))
    }

    func testHintsRevealsAndUndo() throws {
        var state = DictationReviewState()
        try state.collect(attempt())
        try state.collect(attempt("Sleep helps memory", answer: "Sleep memory"))
        try state.startSession(now: start, calendar: calendar)
        let first = try XCTUnwrap(state.currentCard)
        XCTAssertThrowsError(try state.checkAnswer("  "))
        XCTAssertThrowsError(try state.grade(.good, now: start, calendar: calendar))

        state.session?.usedHint = true
        try state.checkAnswer(first.target)
        XCTAssertEqual(state.allowedGrades, [.hard])
        try state.grade(.hard, now: start, calendar: calendar)
        XCTAssertEqual(state.session?.index, 1)

        try state.undoLastReview()
        XCTAssertEqual(state.currentCard, first)
        XCTAssertTrue(state.records.isEmpty)
        XCTAssertEqual(state.session?.feedback?.correct, true)
        XCTAssertThrowsError(try state.undoLastReview())

        try state.grade(.hard, now: start, calendar: calendar)
        try state.checkAnswer("", reveal: true)
        XCTAssertEqual(state.allowedGrades, [.again])
        try state.grade(.again, now: start, calendar: calendar)
        XCTAssertEqual(state.session?.isFinished, true)
        XCTAssertEqual(state.session?.completed, 2)
        XCTAssertEqual(state.session?.correct, 1)
    }

    func testDailyLimitsEpisodeFilterAndCardManagement() throws {
        var state = DictationReviewState()
        let other = UUID()
        try state.collect(attempt())
        try state.collect(attempt("Sleep helps memory", answer: "Sleep memory", track: other))
        state.settings = DictationReviewSettings(sessionSize: 10, dailyLimit: 1)
        try state.startSession(now: start, trackID: other, calendar: calendar)
        XCTAssertEqual(state.session?.cardIDs.count, 1)
        XCTAssertEqual(state.currentCard?.trackID, other)
        try state.checkAnswer("helps")
        try state.grade(.easy, now: start, calendar: calendar)
        XCTAssertThrowsError(try state.startSession(now: start, calendar: calendar))

        let tomorrow = start.addingTimeInterval(86_400)
        try state.startSession(now: tomorrow, calendar: calendar)
        let current = try XCTUnwrap(state.currentCard)
        try state.setSuspended(current.id, suspended: true)
        XCTAssertFalse(state.dueCards(at: tomorrow).contains { $0.id == current.id })
        XCTAssertFalse(state.session?.cardIDs.contains(current.id) ?? true)
        try state.setSuspended(current.id, suspended: false)
        try state.postpone(current.id, days: 2, now: tomorrow)
        XCTAssertEqual(state.card(current.id)?.dueAt, tomorrow.addingTimeInterval(2 * 86_400))
        try state.updateNote(current.id, note: "Listen for the ending")
        XCTAssertTrue(state.markdown().contains("Listen for the ending"))
        try state.removeCard(current.id)
        XCTAssertNil(state.card(current.id))
        XCTAssertNoThrow(try state.validate())
    }

    func testManualCardsAndInvalidDataLeaveStateUnchanged() throws {
        var state = DictationReviewState()
        let id = try state.addManual(target: "memory", context: "Sleep helps memory", trackID: nil, episodeTitle: "Manual Cards", now: start)
        let before = state
        XCTAssertThrowsError(try state.addManual(target: "MEMORY", context: "", trackID: nil, episodeTitle: "", now: start))
        XCTAssertThrowsError(try state.addManual(target: "...", context: "", trackID: nil, episodeTitle: "", now: start))
        XCTAssertThrowsError(try state.postpone(id, days: 0, now: start))
        XCTAssertEqual(state, before)

        var invalid = state
        invalid.cards.append(state.cards[0])
        XCTAssertThrowsError(try invalid.validate())
    }

    func testStorePreservesSemanticallyInvalidDataDuringRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StudyFileStore<DictationReviewState>(fileURL: directory.appendingPathComponent("review.json"))
        XCTAssertNil(try store.load())
        var state = DictationReviewState()
        try state.collect(attempt())
        try store.save(state)
        XCTAssertEqual(try store.load(), state)

        var invalid = state
        invalid.settings.sessionSize = 0
        let data = try JSONEncoder().encode(invalid)
        try data.write(to: store.fileURL)
        XCTAssertThrowsError(try store.load())
        try store.save(DictationReviewState())
        XCTAssertEqual(try Data(contentsOf: store.backupURL), data)
        XCTAssertEqual(try store.load(), DictationReviewState())
    }
}
