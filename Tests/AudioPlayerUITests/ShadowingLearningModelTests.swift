import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ShadowingLearningModelTests: XCTestCase {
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

    func testWeeklyReportComparesPeriodsAndGroupsAliasedSpeakers() throws {
        createTwoDecks()
        clock = clock.addingTimeInterval(-7 * 86_400)
        practice(0, 0, .again)
        clock = clock.addingTimeInterval(86_400)
        let calendar = shadowing.reviewCalendar
        clock = calendar.startOfDay(for: clock)
        practice(0, 0, .hard)
        clock = clock.addingTimeInterval(6 * 86_400 + 3600)
        practice(0, 3, .again)
        practice(1, 1, .good)
        practice(0, 4, .easy)

        let report = try shadowing.learningReport()
        XCTAssertEqual(report.days.count, 7)
        XCTAssertEqual(report.previous.attempts, 1)
        XCTAssertEqual(report.totals.attempts, 4)
        XCTAssertEqual(report.totals.forgotten, 1)
        XCTAssertEqual(report.totals.difficult, 1)
        XCTAssertEqual(report.totals.remembered, 2)
        XCTAssertEqual(report.uniqueCards, 4)
        XCTAssertEqual(report.activeDays, 2)
        XCTAssertEqual(report.days.first?.totals.attempts, 1)
        XCTAssertEqual(report.days.last?.totals.attempts, 3)
        XCTAssertEqual(report.recallChange, 75)

        let alice = try XCTUnwrap(report.speakers.first)
        XCTAssertEqual(alice.title, "Alice")
        XCTAssertEqual(alice.totals.attempts, 3)
        XCTAssertEqual(alice.weakCards, 2)
        XCTAssertEqual(report.episodes.count, 2)
        XCTAssertEqual(report.weakCards.map { $0.entry.card.id }, [turns[3].id, turns[0].id])

        let longer = try shadowing.learningReport(days: 14)
        XCTAssertEqual(longer.totals.attempts, 5)
        XCTAssertEqual(longer.previous.attempts, 0)
        XCTAssertNil(longer.recallChange)
        XCTAssertThrowsError(try shadowing.learningReport(days: 8))

        clock = clock.addingTimeInterval(-3600)
        XCTAssertEqual(try shadowing.learningReport().totals.attempts, 1)
    }

    func testFocusedPracticeFiltersCardsAndPreservesDailyAllowance() throws {
        createTwoDecks()
        practice(0, 0, .hard)
        practice(0, 3, .again)
        practice(1, 1, .again)
        practice(0, 4, .good)
        XCTAssertTrue(shadowing.createDeck(name: "Alice Duplicate", speaker: "Alice", maximumDuration: 30, limit: 1))

        let before = shadowing.dailyReview
        let remaining = before.remainingReviews(at: clock, calendar: shadowing.reviewCalendar)
        let report = try shadowing.learningReport()
        let episode = ShadowingPracticeScope.episode(first.id.uuidString)
        XCTAssertEqual(report.weakCards.filter { $0.matches(episode) }.count, 2)

        XCTAssertTrue(shadowing.startFocusedPractice(scope: episode, omitted: [key(1, 1)]))
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 0))
        XCTAssertEqual(shadowing.dailyReview.session?.items.count, 1)
        XCTAssertEqual(shadowing.dailyReview.session?.focusedTitle, "Interview")
        XCTAssertFalse(shadowing.startFocusedPractice())
        XCTAssertTrue(shadowing.rateDailyReview(.easy))
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, true)
        XCTAssertEqual(shadowing.dailyReview.history.last?.focused, true)
        XCTAssertEqual(shadowing.dailyReview.remainingReviews(at: clock, calendar: shadowing.reviewCalendar), remaining)
        XCTAssertFalse(try shadowing.learningReport().weakCards.contains { $0.entry.card.id == turns[0].id })

        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertEqual(shadowing.dailyReview.session?.current?.key, key(0, 0))
        XCTAssertEqual(shadowing.dailyReview.session?.focusedTitle, "Interview")
        XCTAssertTrue(try shadowing.learningReport().weakCards.contains { $0.entry.card.id == turns[0].id })
        XCTAssertTrue(shadowing.resumeDailyReview())
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 0))
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        XCTAssertTrue(shadowing.endDailyReview())

        XCTAssertTrue(shadowing.setReviewDeck(shadowing.storage.saved.decks[1].id, included: false))
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.toggleSuspended(turns[3].id))
        XCTAssertTrue(try shadowing.learningReport().weakCards.isEmpty)
        XCTAssertFalse(shadowing.startFocusedPractice())
        XCTAssertFalse(shadowing.startFocusedPractice(limit: 0))
    }

    func testFocusedPracticeResumesAndPreservesProgressFromOtherPractice() throws {
        createTwoDecks()
        practice(0, 0, .again)
        practice(0, 3, .hard)
        practice(1, 1, .hard)

        XCTAssertTrue(shadowing.startFocusedPractice(scope: .speaker(SpeakerToolText.key("Alice"))))
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 0))
        XCTAssertTrue(shadowing.rateDailyReview(.again))
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 3))
        shadowing.stop()

        let reopened = SpeakerShadowingModel()
        reopened.playback.automaticMonitoring = false
        reopened.now = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        reopened.reviewCalendar = shadowing.reviewCalendar
        reopened.attach(store())
        reopened.open(player: player)
        XCTAssertEqual(reopened.dailyReview, shadowing.dailyReview)
        XCTAssertTrue(reopened.resumeDailyReview())
        XCTAssertEqual(reopened.activeReviewItem?.key, key(0, 3))
        reopened.stop()
        reopened.close()

        XCTAssertTrue(shadowing.resumeDailyReview())
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 3))
        shadowing.stop()
        XCTAssertTrue(shadowing.rescheduleReview(key(0, 3), inDays: 0))
        XCTAssertTrue(shadowing.resumeDailyReview())
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 3))
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 0))
        XCTAssertEqual(shadowing.activeReviewItem?.retry, true)

        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.start(cardID: turns[0].id))
        XCTAssertTrue(shadowing.rate(.easy))
        shadowing.stop()
        let newer = try XCTUnwrap(card(0, 0))

        XCTAssertFalse(shadowing.resumeDailyReview())
        XCTAssertEqual(card(0, 0), newer)
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, true)
        XCTAssertEqual(shadowing.dailyReview.session?.skipped, 1)
    }

    func testFocusedPracticeSaveFailureAndUnavailableAudio() throws {
        createTwoDecks()
        practice(0, 0, .again)
        practice(0, 3, .hard)
        let before = shadowing.storage.saved
        let savedData = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        XCTAssertFalse(shadowing.startFocusedPractice())
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertNil(shadowing.activeReviewItem)
        XCTAssertNotNil(shadowing.storage.errorText)
        try FileManager.default.removeItem(at: store().fileURL)
        try savedData.write(to: store().fileURL)

        engine.missingURLs = [first.url]
        XCTAssertTrue(shadowing.startFocusedPractice())
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 3))
        XCTAssertEqual(shadowing.dailyReview.session?.skipped, 1)

        let active = shadowing.storage.saved
        let activeData = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        XCTAssertFalse(shadowing.rateDailyReview(.good))
        XCTAssertEqual(shadowing.storage.saved, active)
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 3))
        try FileManager.default.removeItem(at: store().fileURL)
        try activeData.write(to: store().fileURL)

        XCTAssertTrue(shadowing.storage.change(nil, recordUndo: false) { state in
            _ = try state.changeReviewCard(self.key(0, 3)) { card in
                card.rate(.easy, at: self.clock)
            }
        })
        XCTAssertFalse(shadowing.rateDailyReview(.again))
        XCTAssertEqual(card(0, 3)?.lastRating, .easy)
        XCTAssertTrue(shadowing.skipDailyReview())
    }

    func testLearningReportKeepsDeletedHistoryAndReadsLegacyRecords() throws {
        createTwoDecks()
        practice(0, 0, .again)
        practice(1, 1, .hard)
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.deleteDeck())

        var report = try shadowing.learningReport()
        XCTAssertEqual(report.speakers.first(where: { $0.title == "Alice" })?.totals.attempts, 1)
        XCTAssertEqual(report.weakCards.map { $0.entry.card.id }, [turns[1].id])

        let data = try Data(contentsOf: store().fileURL)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var review = try XCTUnwrap(object["dailyReview"] as? [String: Any])
        var history = try XCTUnwrap(review["history"] as? [[String: Any]])
        for index in history.indices {
            history[index].removeValue(forKey: "turn")
            history[index].removeValue(forKey: "focused")
        }
        review["history"] = history
        object["dailyReview"] = review
        try JSONSerialization.data(withJSONObject: object).write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertFalse(shadowing.storage.loadFailed)
        report = try shadowing.learningReport()
        XCTAssertEqual(report.totals.attempts, 2)
        XCTAssertEqual(report.speakers.first(where: { $0.title == "Alice" })?.totals.attempts, 1)

        let output = directory.appendingPathComponent("learning.md")
        XCTAssertTrue(shadowing.exportLearningReport(to: output))
        let markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Practice attempts: 2"))
        XCTAssertTrue(markdown.contains("Alice"))
        XCTAssertTrue(markdown.contains("Hello."))
        XCTAssertFalse(shadowing.exportLearningReport(to: store().fileURL))

        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.resetProgress())
        XCTAssertTrue(try shadowing.learningReport().weakCards.isEmpty)
    }

    func testLearningReportAcrossDaylightSavingAndSessionLimits() throws {
        createDeck()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        shadowing.reviewCalendar = calendar
        clock = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 12)))
        practice(0, 0, .again)
        clock = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 12)))
        practice(0, 3, .again)
        practice(0, 4, .hard)
        clock = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 19, hour: 12)))

        let report = try shadowing.learningReport()
        XCTAssertEqual(report.days.count, 7)
        XCTAssertEqual(report.days.first?.date, calendar.startOfDay(for: try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2027, month: 3, day: 13))
        )))
        XCTAssertEqual(report.totals.attempts, 3)
        XCTAssertEqual(report.activeDays, 2)

        var settings = shadowing.dailyReview.settings
        let limited = try report.plan(scope: .all, limit: 2, settings: settings)
        XCTAssertEqual(limited.items.count, 2)
        settings.sessionMinutes = 1
        settings.repetitions = 5
        let timed = try report.plan(scope: .all, limit: 10, settings: settings)
        XCTAssertEqual(timed.items.count, 1)

        var changed = turns
        changed[0].text = "Updated greeting."
        try saveMap(changed)
        let updated = try shadowing.learningReport()
        let plan = try updated.plan(scope: .all, limit: 10, settings: shadowing.dailyReview.settings)
        XCTAssertEqual(plan.unavailable.map { $0.entry.card.id }, [turns[0].id])
        XCTAssertFalse(plan.items.contains { $0.key.cardID == turns[0].id })
    }
}
