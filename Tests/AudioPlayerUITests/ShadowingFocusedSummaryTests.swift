import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ShadowingFocusedSummaryTests: XCTestCase {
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
        return try completeMixedSessionWithoutPreparing()
    }

    func testSummaryGroupsRetriesAndStartsSelectedFollowUp() throws {
        prepareCards()
        XCTAssertTrue(shadowing.startFocusedPractice())
        let activeID = try summaryID()
        XCTAssertThrowsError(try shadowing.focusedSummary(activeID))
        XCTAssertFalse(shadowing.startFocusedFollowUp(activeID))
        XCTAssertTrue(shadowing.endDailyReview())

        let id = try completeMixedSessionWithoutPreparing()
        let summary = try shadowing.focusedSummary(id)
        XCTAssertEqual(summary.cards.count, 4)
        XCTAssertEqual(summary.cards(.improved).map { $0.key }, [key(0, 0)])
        XCTAssertEqual(Set(summary.cards(.difficult).map { $0.key }), Set([key(0, 3), key(1, 1)]))
        XCTAssertEqual(summary.cards(.unpracticed).map { $0.key }, [key(0, 4)])
        XCTAssertEqual(summary.cards(.improved).first?.ratings, [.again, .good])
        XCTAssertEqual(summary.cards(.improved).first?.before, .again)
        XCTAssertEqual(summary.attempts, 5)

        XCTAssertTrue(shadowing.setFocusedFollowUpCard(key(1, 1), included: false, summary: id))
        XCTAssertTrue(shadowing.setFocusedFollowUpRepetitions(2, summary: id))
        XCTAssertFalse(shadowing.setFocusedFollowUpRepetitions(6, summary: id))

        let improved = try XCTUnwrap(card(0, 0))
        let remaining = shadowing.dailyReview.remainingReviews(at: clock, calendar: shadowing.reviewCalendar)
        XCTAssertTrue(shadowing.startFocusedFollowUp(id), shadowing.storage.errorText ?? "")
        let next = try XCTUnwrap(shadowing.dailyReview.session)
        XCTAssertEqual(next.items.map { $0.key }, [key(0, 3), key(0, 4)])
        XCTAssertEqual(next.settings.repetitions, 2)
        XCTAssertEqual(shadowing.dailyReview.settings.repetitions, 1)
        XCTAssertEqual(next.focusedRound, 2)
        XCTAssertEqual(shadowing.dailyReview.focusedArchive?.map { $0.focusedIdentifier }, [id])

        try finish([turns[3].id: .easy, turns[4].id: .good])
        let final = try shadowing.focusedSummary(try summaryID())
        XCTAssertEqual(final.cards(.improved).count, 2)
        XCTAssertTrue(try final.followUpPlan(settings: shadowing.dailyReview.settings).items.isEmpty)
        XCTAssertFalse(shadowing.startFocusedFollowUp(final.identifier))
        XCTAssertEqual(card(0, 0), improved)
        XCTAssertEqual(shadowing.dailyReview.remainingReviews(at: clock, calendar: shadowing.reviewCalendar), remaining)
        XCTAssertEqual(shadowing.dailyReview.focusedArchive?.count, 1)
        XCTAssertTrue(shadowing.endDailyReview())
        XCTAssertEqual(shadowing.dailyReview.focusedArchive?.map { $0.focusedIdentifier }, [final.identifier, id])
    }

    private func completeMixedSessionWithoutPreparing() throws -> String {
        XCTAssertTrue(shadowing.startFocusedPractice())
        var steps = 0
        while let item = shadowing.activeReviewItem {
            steps += 1
            if steps > 20 {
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

    func testEarlyFinishUndoAndSavedSelectionSurviveReopening() throws {
        prepareCards()
        XCTAssertTrue(shadowing.startFocusedPractice())
        let id = try summaryID()
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 0))
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        XCTAssertTrue(shadowing.finishFocusedPracticeEarly())
        XCTAssertNil(shadowing.activeReviewItem)

        var summary = try shadowing.focusedSummary(id)
        XCTAssertTrue(summary.endedEarly)
        XCTAssertEqual(summary.cards(.improved).map { $0.key }, [key(0, 0)])
        XCTAssertEqual(summary.cards(.unpracticed).count, 3)

        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, false)
        XCTAssertThrowsError(try shadowing.focusedSummary(id))
        XCTAssertTrue(shadowing.resumeDailyReview())
        XCTAssertTrue(shadowing.finishFocusedPracticeEarly())
        XCTAssertTrue(shadowing.setFocusedFollowUpCard(key(0, 3), included: false, summary: id))

        shadowing.attach(store())
        summary = try shadowing.focusedSummary(id)
        XCTAssertTrue(summary.excluded.contains(key(0, 3)))
        XCTAssertEqual(summary.cards(.improved).count, 1)

        XCTAssertTrue(shadowing.endDailyReview())
        XCTAssertNil(shadowing.dailyReview.session)
        shadowing.attach(store())
        XCTAssertEqual(shadowing.dailyReview.focusedArchive?.count, 1)
        XCTAssertEqual(try shadowing.focusedSummary(id), summary)

        let output = directory.appendingPathComponent("summary.md")
        XCTAssertTrue(shadowing.exportFocusedSummary(id, to: output))
        let markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("## Improved (1)"))
        XCTAssertTrue(markdown.contains("Finished early"))
        XCTAssertTrue(markdown.contains("Good morning everyone."))
        XCTAssertFalse(shadowing.exportFocusedSummary(id, to: store().fileURL))

        let progress = shadowing.storage.saved.decks
        XCTAssertTrue(shadowing.deleteFocusedSummary(id))
        XCTAssertEqual(shadowing.storage.saved.decks, progress)
        XCTAssertThrowsError(try shadowing.focusedSummary(id))
    }

    func testFollowUpRespectsLaterPracticePostponementAndUnavailableCards() throws {
        prepareCards()
        XCTAssertTrue(shadowing.startFocusedPractice())
        let id = try summaryID()
        var settings = shadowing.dailyReview.settings
        settings.retryForgottenCards = false
        XCTAssertTrue(shadowing.updateReviewSettings(settings))

        var steps = 0
        while let item = shadowing.activeReviewItem {
            steps += 1
            if steps > 10 {
                XCTFail("Focused practice did not finish")
                break
            }
            if item.key == key(0, 4) {
                XCTAssertTrue(shadowing.rescheduleReview(item.key, inDays: 3))
            } else {
                XCTAssertTrue(shadowing.rateDailyReview(.hard))
            }
        }
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, true)

        practice(0, 0, .easy)
        XCTAssertTrue(shadowing.setReviewDeck(shadowing.storage.saved.decks[1].id, included: false))

        var summary = try shadowing.focusedSummary(id)
        var plan = try summary.followUpPlan(settings: shadowing.dailyReview.settings)
        XCTAssertEqual(plan.items.map { $0.key }, [key(0, 3)])
        XCTAssertEqual(summary.cards.first(where: { $0.key == key(0, 0) })?.followUpBlocked, "Remembered in later practice")
        XCTAssertEqual(summary.cards.first(where: { $0.key == key(1, 1) })?.problem, "Practice deck is excluded from daily reviews")

        clock = clock.addingTimeInterval(4 * 86_400)
        summary = try shadowing.focusedSummary(id)
        plan = try summary.followUpPlan(settings: shadowing.dailyReview.settings)
        XCTAssertEqual(Set(plan.items.map { $0.key }), Set([key(0, 3), key(0, 4)]))

        var changed = turns
        changed[3].text = "A changed sentence."
        try saveMap(changed)
        summary = try shadowing.focusedSummary(id)
        XCTAssertNotNil(summary.cards.first(where: { $0.key == key(0, 3) })?.problem)

        XCTAssertTrue(shadowing.startFocusedFollowUp(id))
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 4))
        XCTAssertEqual(card(0, 0)?.lastRating, .easy)
    }

    func testFollowUpSaveFailureKeepsSummaryAndSkipsMissingAudio() throws {
        let id = try completeMixedSession()
        let before = shadowing.storage.saved
        let data = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)

        XCTAssertFalse(shadowing.startFocusedFollowUp(id))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertNil(shadowing.activeReviewItem)
        XCTAssertNotNil(shadowing.storage.errorText)
        XCTAssertFalse(shadowing.setFocusedFollowUpCard(key(0, 3), included: false, summary: id))
        XCTAssertEqual(shadowing.storage.saved, before)

        try FileManager.default.removeItem(at: store().fileURL)
        try data.write(to: store().fileURL)

        engine.missingURLs = [second.url]
        XCTAssertTrue(shadowing.startFocusedFollowUp(id))
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(1, 1))
        XCTAssertEqual(shadowing.dailyReview.session?.skipped, 1)
        try finish([turns[1].id: .good])
        let summary = try shadowing.focusedSummary(try summaryID())
        XCTAssertEqual(summary.cards(.unpracticed).map { $0.key }, [key(0, 3), key(0, 4)])
        XCTAssertEqual(summary.cards(.improved).map { $0.key }, [key(1, 1)])
        XCTAssertEqual(shadowing.dailyReview.session?.skipped, 2)
    }

    func testLegacySessionAndSummaryHistoryLimitAndTimeBudget() throws {
        createDeck()
        practice(0, 0, .again)
        practice(0, 3, .hard)
        practice(0, 4, .hard)
        XCTAssertTrue(shadowing.startFocusedPractice())
        try finish([turns[0].id: .hard, turns[3].id: .hard, turns[4].id: .good])

        let data = try Data(contentsOf: store().fileURL)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var review = try XCTUnwrap(object["dailyReview"] as? [String: Any])
        var session = try XCTUnwrap(review["session"] as? [String: Any])
        for field in ["focusedID", "focusedBaseTitle", "focusedRound", "focusedResults"] {
            session.removeValue(forKey: field)
        }
        review["session"] = session
        object["dailyReview"] = review
        try JSONSerialization.data(withJSONObject: object).write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertFalse(shadowing.storage.loadFailed)

        let legacyID = try summaryID()
        let legacy = try shadowing.focusedSummary(legacyID)
        XCTAssertTrue(legacy.reconstructed)
        XCTAssertEqual(legacy.cards(.difficult).count, 2)
        XCTAssertEqual(legacy.cards(.improved).map { $0.key }, [key(0, 4)])

        var settings = shadowing.dailyReview.settings
        settings.sessionMinutes = 1
        XCTAssertTrue(shadowing.setFocusedFollowUpRepetitions(5, summary: legacyID))
        let limited = try shadowing.focusedSummary(legacyID).followUpPlan(settings: settings)
        XCTAssertEqual(limited.items.count, 1)
        XCTAssertEqual(limited.deferred.count, 1)

        XCTAssertTrue(shadowing.endDailyReview())
        XCTAssertTrue(try shadowing.focusedSummary(legacyID).reconstructed)

        for _ in 0..<11 {
            XCTAssertTrue(shadowing.startFocusedPractice())
            XCTAssertTrue(shadowing.rateDailyReview(.hard))
            XCTAssertTrue(shadowing.finishFocusedPracticeEarly())
            XCTAssertTrue(shadowing.endDailyReview())
        }
        let archive = try XCTUnwrap(shadowing.dailyReview.focusedArchive)
        XCTAssertEqual(archive.count, 10)
        XCTAssertFalse(archive.contains { $0.focusedIdentifier == legacyID })
        XCTAssertEqual(Set(archive.map { $0.focusedIdentifier }).count, 10)
        XCTAssertNoThrow(try shadowing.storage.saved.validate())
    }

    func testUndoingFinalRatingRemovesItFromRecordedSummary() throws {
        createDeck()
        practice(0, 0, .again)
        XCTAssertTrue(shadowing.startFocusedPractice())
        let id = try summaryID()
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        XCTAssertEqual(try shadowing.focusedSummary(id).cards(.improved).count, 1)

        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertEqual(shadowing.dailyReview.session?.focusedResults, [])
        XCTAssertTrue(shadowing.resumeDailyReview())
        XCTAssertTrue(shadowing.rateDailyReview(.hard))
        let summary = try shadowing.focusedSummary(id)
        XCTAssertEqual(summary.cards(.difficult).first?.ratings, [.hard])
        XCTAssertTrue(summary.cards(.improved).isEmpty)
    }
}
