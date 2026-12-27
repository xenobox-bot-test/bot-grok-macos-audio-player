import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ShadowingDailyReviewModelTests: XCTestCase {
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

    func testDailyPlanCombinesDecksAndPrioritizesOverdueReviews() throws {
        createTwoDecks()
        XCTAssertTrue(shadowing.createDeck(name: "Alice Duplicate", speaker: "Alice", maximumDuration: 30, limit: 1))
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[0].id))
        XCTAssertTrue(shadowing.start(cardID: turns[4].id))
        XCTAssertTrue(shadowing.rate(.good))
        XCTAssertTrue(shadowing.selectDeck(shadowing.storage.saved.decks[1].id))
        XCTAssertTrue(shadowing.start(cardID: turns[1].id))
        XCTAssertTrue(shadowing.rate(.again))

        clock = clock.addingTimeInterval(2 * 86_400)
        let plan = shadowing.reviewPlan
        XCTAssertEqual(plan.dueCount, 2)
        XCTAssertEqual(plan.newCount, 2)
        XCTAssertEqual(plan.items.map { $0.key.cardID }, [turns[1].id, turns[4].id, turns[0].id, turns[3].id])
        XCTAssertEqual(Set(plan.items.map { $0.turn.id }).count, plan.items.count)

        XCTAssertTrue(shadowing.setReviewDeck(shadowing.storage.saved.decks[1].id, included: false))
        XCTAssertFalse(shadowing.reviewPlan.items.contains { $0.key.cardID == turns[1].id })
        XCTAssertTrue(shadowing.setReviewDeck(shadowing.storage.saved.decks[1].id, included: true))
        XCTAssertEqual(shadowing.reviewPlan.items.count, 4)
    }

    func testDailyLimitsTimeBudgetAndNextDayReset() throws {
        createTwoDecks()
        var settings = ShadowingReviewSettings()
        settings.dailyNewCards = 1
        settings.dailyReviews = 1
        XCTAssertTrue(shadowing.updateReviewSettings(settings))
        XCTAssertEqual(shadowing.reviewPlan.items.map { $0.key.cardID }, [turns[0].id])
        XCTAssertTrue(shadowing.startDailyReview())
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        XCTAssertTrue(shadowing.dailyReview.session?.isFinished == true)
        XCTAssertTrue(shadowing.reviewPlan.items.isEmpty)
        XCTAssertFalse(shadowing.startDailyReview())

        settings.dailyNewCards = 2
        XCTAssertTrue(shadowing.updateReviewSettings(settings))
        XCTAssertEqual(shadowing.reviewPlan.items.map { $0.key.cardID }, [turns[3].id])

        clock = clock.addingTimeInterval(86_400)
        settings.dailyNewCards = 0
        XCTAssertTrue(shadowing.updateReviewSettings(settings))
        XCTAssertEqual(shadowing.reviewPlan.items.map { $0.key.cardID }, [turns[0].id])

        settings.dailyNewCards = 10
        settings.sessionMinutes = 1
        settings.repetitions = 5
        XCTAssertTrue(shadowing.updateReviewSettings(settings))
        XCTAssertEqual(shadowing.reviewPlan.items.count, 1)

        var invalid = settings
        invalid.dailyReviews = 0
        XCTAssertFalse(shadowing.updateReviewSettings(invalid))
        invalid = settings
        invalid.sessionMinutes = 0
        XCTAssertFalse(shadowing.updateReviewSettings(invalid))
        XCTAssertEqual(try store().load()?.review.settings, settings)
    }

    func testForgottenCardsRetryAndSessionResumesAfterReopening() throws {
        createDeck(limit: 2)
        XCTAssertTrue(shadowing.startDailyReview())
        XCTAssertEqual(shadowing.activeReviewItem?.turn.id, turns[0].id)
        XCTAssertFalse(shadowing.showsTranscript)
        engine.currentTime = 15
        shadowing.playback.check()
        XCTAssertTrue(shadowing.speaking)
        shadowing.finishSpeaking()
        XCTAssertTrue(shadowing.awaitingRating)
        XCTAssertTrue(shadowing.showsTranscript)

        XCTAssertTrue(shadowing.rateDailyReview(.again))
        XCTAssertEqual(shadowing.activeReviewItem?.turn.id, turns[3].id)
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(shadowing.dailyReview.session?.items.count, 3)
        shadowing.stop()
        XCTAssertNil(shadowing.activeReviewItem)

        let reopened = SpeakerShadowingModel()
        reopened.playback.automaticMonitoring = false
        reopened.now = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        reopened.reviewCalendar = shadowing.reviewCalendar
        reopened.attach(store())
        reopened.open(player: player)
        XCTAssertEqual(reopened.dailyReview, shadowing.dailyReview)
        XCTAssertTrue(reopened.resumeDailyReview())
        XCTAssertEqual(reopened.activeReviewItem?.turn.id, turns[3].id)
        XCTAssertTrue(reopened.skipDailyReview())
        XCTAssertEqual(reopened.activeReviewItem?.turn.id, turns[0].id)
        XCTAssertEqual(reopened.activeReviewItem?.retry, true)
        XCTAssertTrue(reopened.rateDailyReview(.again))
        XCTAssertNil(reopened.playback.active)
        XCTAssertEqual(reopened.dailyReview.session?.isFinished, true)
        XCTAssertEqual(reopened.dailyReview.session?.reviewed, 2)
        XCTAssertEqual(reopened.dailyReview.session?.skipped, 1)
        XCTAssertEqual(reopened.dailyReview.history.count, 2)
        XCTAssertTrue(reopened.reviewPlan.items.contains { $0.turn.id == turns[3].id })
        reopened.close()
    }

    func testForecastReschedulingAndUndoAcrossDaylightSaving() throws {
        createDeck()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        shadowing.reviewCalendar = calendar
        clock = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 13, hour: 12)))

        let firstKey = key(0, 0)
        XCTAssertTrue(shadowing.rescheduleReview(firstKey, inDays: 1))
        let tomorrow = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 3, day: 14)))
        XCTAssertEqual(card(0, 0)?.dueAt, tomorrow)
        XCTAssertNil(card(0, 0)?.lastRating)
        XCTAssertTrue(shadowing.rescheduleReview(key(0, 3), inDays: 3))
        XCTAssertEqual(shadowing.reviewForecast.count, 7)
        XCTAssertEqual(shadowing.reviewForecast[1].entries.map { $0.key }, [firstKey])
        XCTAssertEqual(shadowing.reviewForecast[3].entries.map { $0.key }, [key(0, 3)])
        XCTAssertEqual(shadowing.reviewNewCards.map { $0.key }, [key(0, 4)])

        XCTAssertTrue(shadowing.rescheduleReview(firstKey, inDays: 0))
        XCTAssertTrue(shadowing.reviewPlan.items.contains { $0.key == firstKey && !$0.isNew })
        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertEqual(card(0, 0)?.dueAt, tomorrow)
        XCTAssertFalse(shadowing.rescheduleReview(firstKey, inDays: -1))
        XCTAssertFalse(shadowing.rescheduleReview(firstKey, inDays: 31))

        XCTAssertTrue(shadowing.startDailyReview())
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(0, 4))
        XCTAssertTrue(shadowing.rescheduleReview(key(0, 4), inDays: 7))
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, true)
        XCTAssertEqual(shadowing.dailyReview.session?.postponed, 1)
        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertNil(card(0, 4)?.dueAt)
        XCTAssertEqual(shadowing.dailyReview.session?.current?.key, key(0, 4))
    }

    func testSpreadingOverdueReviewsAndUndoingRating() throws {
        createDeck()
        XCTAssertTrue(shadowing.start())
        XCTAssertTrue(shadowing.rate(.hard))
        XCTAssertTrue(shadowing.rate(.hard))
        XCTAssertTrue(shadowing.rate(.hard))
        clock = clock.addingTimeInterval(4 * 86_400)

        XCTAssertTrue(shadowing.balanceOverdueReviews(over: 3))
        XCTAssertEqual(shadowing.reviewForecast.prefix(3).map { $0.entries.count }, [1, 1, 1])
        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertEqual(shadowing.reviewPlan.dueCount, 3)
        XCTAssertFalse(shadowing.balanceOverdueReviews(over: 1))

        XCTAssertTrue(shadowing.startDailyReview())
        let current = try XCTUnwrap(shadowing.activeReviewItem)
        let before = try XCTUnwrap(shadowing.storage.saved.reviewCard(current.key))
        XCTAssertTrue(shadowing.rateDailyReview(.easy))
        XCTAssertTrue(shadowing.saveNote("Keep this note", cardID: current.key.cardID))
        XCTAssertTrue(shadowing.undoDailyReview())
        XCTAssertEqual(shadowing.storage.saved.reviewCard(current.key).map { ShadowingProgress($0) }, ShadowingProgress(before))
        XCTAssertEqual(shadowing.storage.saved.reviewCard(current.key)?.note, "Keep this note")
        XCTAssertEqual(shadowing.dailyReview.session?.current?.id, current.id)
        XCTAssertEqual(shadowing.dailyReview.history.count, 3)
        XCTAssertNil(shadowing.playback.active)

        XCTAssertTrue(shadowing.resumeDailyReview())
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        shadowing.stop()
        XCTAssertTrue(shadowing.resetProgress())
        XCTAssertFalse(shadowing.undoDailyReview())
        XCTAssertEqual(shadowing.storage.saved.reviewCard(current.key)?.attempts, 0)
    }

    func testChangedAndMissingAudioCardsAreSkippedOnResume() throws {
        createTwoDecks()
        XCTAssertTrue(shadowing.startDailyReview())
        XCTAssertEqual(shadowing.activeReviewItem?.turn.id, turns[0].id)
        shadowing.stop()

        var changed = turns
        changed[0].text = "Changed greeting."
        try saveMap(changed)
        engine.missingURLs = [second.url]
        XCTAssertTrue(shadowing.resumeDailyReview())
        XCTAssertEqual(shadowing.activeReviewItem?.turn.id, turns[1].id)
        XCTAssertEqual(shadowing.dailyReview.session?.skipped, 3)

        try saveMap(changed.filter { $0.id != turns[1].id })
        XCTAssertFalse(shadowing.rateDailyReview(.good))
        XCTAssertEqual(shadowing.dailyReview.history.count, 0)
        XCTAssertTrue(shadowing.skipDailyReview())
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, true)
        XCTAssertNil(shadowing.playback.active)

        XCTAssertTrue(shadowing.endDailyReview())
        try saveMap(turns)
        engine.missingURLs = [first.url, second.url]
        XCTAssertFalse(shadowing.startDailyReview())
        XCTAssertNil(shadowing.activeReviewItem)
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, true)
        XCTAssertTrue(shadowing.dailyReview.history.isEmpty)
    }

    func testExcludingActiveDeckContinuesWithIncludedDeck() throws {
        createTwoDecks()
        XCTAssertTrue(shadowing.startDailyReview())
        XCTAssertEqual(shadowing.activeReviewItem?.turn.id, turns[0].id)
        let alice = shadowing.storage.saved.decks[0]
        let bob = shadowing.storage.saved.decks[1]

        XCTAssertTrue(shadowing.setReviewDeck(bob.id, included: false))
        XCTAssertEqual(shadowing.activeReviewItem?.turn.id, turns[0].id)
        XCTAssertEqual(shadowing.dailyReview.session?.skipped, 0)
        XCTAssertTrue(shadowing.setReviewDeck(bob.id, included: true))

        let before = shadowing.storage.saved
        let savedData = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)
        XCTAssertFalse(shadowing.setReviewDeck(alice.id, included: false))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertEqual(shadowing.activeReviewItem?.turn.id, turns[0].id)
        try FileManager.default.removeItem(at: store().fileURL)
        try savedData.write(to: store().fileURL)

        XCTAssertTrue(shadowing.setReviewDeck(alice.id, included: false))
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(1, 1))
        XCTAssertEqual(shadowing.dailyReview.session?.skipped, 3)
        XCTAssertEqual(shadowing.storage.saved.decks[0], alice)
        XCTAssertTrue(shadowing.dailyReview.history.isEmpty)

        XCTAssertTrue(shadowing.setReviewDeck(bob.id, included: false))
        XCTAssertNil(shadowing.activeReviewItem)
        XCTAssertNil(shadowing.playback.active)
        XCTAssertEqual(shadowing.dailyReview.session?.isFinished, true)
        XCTAssertEqual(shadowing.dailyReview.session?.skipped, 4)
        XCTAssertEqual(try store().load(), shadowing.storage.saved)

        XCTAssertTrue(shadowing.setReviewDeck(alice.id, included: true))
        XCTAssertEqual(shadowing.reviewPlan.items.map { $0.key.cardID }, [turns[0].id, turns[3].id, turns[4].id])
    }

    func testExcludedDeckCannotBeRatedAndPausedReviewStaysPaused() throws {
        createTwoDecks()
        XCTAssertTrue(shadowing.startDailyReview())
        let aliceID = shadowing.storage.saved.decks[0].id
        XCTAssertTrue(shadowing.storage.change(nil, recordUndo: false) { state in
            state.review.settings.excludedDeckIDs = [aliceID]
        })
        let before = shadowing.storage.saved
        XCTAssertFalse(shadowing.rateDailyReview(.good))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertEqual(try store().load(), before)

        shadowing.stop()
        XCTAssertTrue(shadowing.setReviewDeck(aliceID, included: true))
        XCTAssertTrue(shadowing.setReviewDeck(aliceID, included: false))
        XCTAssertNil(shadowing.activeReviewItem)
        XCTAssertNil(shadowing.playback.active)
        XCTAssertEqual(shadowing.dailyReview.session?.position, 0)

        XCTAssertTrue(shadowing.resumeDailyReview())
        XCTAssertEqual(shadowing.activeReviewItem?.key, key(1, 1))
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        XCTAssertEqual(shadowing.dailyReview.history.map { $0.key }, [key(1, 1)])
    }

    func testFailedReviewSavePreservesCardAndSession() throws {
        createDeck()
        XCTAssertTrue(shadowing.startDailyReview())
        let before = shadowing.storage.saved
        let savedData = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)

        XCTAssertFalse(shadowing.rateDailyReview(.good))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertEqual(shadowing.activeReviewItem?.turn.id, turns[0].id)
        XCTAssertFalse(shadowing.skipDailyReview())
        XCTAssertFalse(shadowing.rescheduleReview(key(0, 0), inDays: 1))
        XCTAssertEqual(shadowing.storage.saved, before)
        XCTAssertNotNil(shadowing.storage.errorText)

        try FileManager.default.removeItem(at: store().fileURL)
        try savedData.write(to: store().fileURL)
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        XCTAssertEqual(shadowing.activeReviewItem?.turn.id, turns[3].id)
        XCTAssertEqual(try store().load(), shadowing.storage.saved)
    }

    func testLegacyDataDeckUndoExportAndCorruptRecovery() throws {
        createDeck()
        let legacy = try JSONEncoder().encode(shadowing.storage.saved)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        object.removeValue(forKey: "dailyReview")
        try JSONSerialization.data(withJSONObject: object).write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertFalse(shadowing.storage.loadFailed)
        XCTAssertEqual(shadowing.dailyReview, ShadowingDailyReviewState())

        XCTAssertTrue(shadowing.startDailyReview())
        XCTAssertTrue(shadowing.rateDailyReview(.good))
        shadowing.stop()
        XCTAssertTrue(shadowing.renameDeck("Renamed Practice"))
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.deck?.name, "Daily Practice")
        XCTAssertEqual(shadowing.dailyReview.history.count, 1)

        let output = directory.appendingPathComponent("schedule.md")
        XCTAssertTrue(shadowing.exportReviewSchedule(to: output))
        let content = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(content.contains("# Speaker Shadowing Review Schedule"))
        XCTAssertTrue(content.contains("## 2027-01-16"))
        XCTAssertTrue(content.contains("Good morning everyone."))
        XCTAssertFalse(shadowing.exportReviewSchedule(to: store().fileURL))
        XCTAssertFalse(shadowing.exportReviewSchedule(to: directory.appendingPathComponent("missing/schedule.md")))

        shadowing.openDailyReview(player: player)
        let host = NSHostingView(rootView: SpeakerShadowingView(model: player, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 1000, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1000)

        let corrupt = Data("not json".utf8)
        try corrupt.write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertTrue(shadowing.storage.loadFailed)
        XCTAssertFalse(shadowing.startDailyReview())
        XCTAssertFalse(shadowing.resumeDailyReview())
        XCTAssertFalse(shadowing.updateReviewSettings(ShadowingReviewSettings()))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(shadowing.recover())
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
    }
}
