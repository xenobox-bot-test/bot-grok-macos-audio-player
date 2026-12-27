import XCTest
import SwiftUI
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PendingChapterAlertsTests: XCTestCase {
    private var directory: URL!
    private var sender: PlayerViewModel!
    private var recipient: PlayerViewModel!
    private var ocean: AudioTrack!
    private var sleep: AudioTrack!
    private var forest: AudioTrack!
    private var shared: SharedChapterPlaylist!

    private var storeURL: URL {
        directory.appendingPathComponent("playlists.json")
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pending-chapter-imports-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sourceOcean = AudioTrack(url: directory.appendingPathComponent("sender/ocean.mp3"), title: "Ocean Stories", artist: "Mina", duration: 300, kind: .podcast)
        let sourceSleep = AudioTrack(url: directory.appendingPathComponent("sender/sleep.mp3"), title: "Sleep Science", artist: "Jon", duration: 300, kind: .podcast)
        let sourceForest = AudioTrack(url: directory.appendingPathComponent("sender/forest.mp3"), title: "Forest Walks", artist: "Ana", duration: 300, kind: .podcast)
        ocean = AudioTrack(url: directory.appendingPathComponent("recipient/ocean.mp3"), title: "Ocean Stories", artist: "Mina", duration: 300, kind: .podcast)
        sleep = AudioTrack(url: directory.appendingPathComponent("recipient/sleep.mp3"), title: "Sleep Science", artist: "Jon", duration: 300, kind: .podcast)
        forest = AudioTrack(url: directory.appendingPathComponent("recipient/forest.mp3"), title: "Forest Walks", artist: "Ana", duration: 300, kind: .podcast)

        sender = makePlayer(
            tracks: [sourceOcean, sourceSleep, sourceForest],
            chapters: [
                Chapter(trackID: sourceOcean.id, title: "Whales", startTime: 40),
                Chapter(trackID: sourceSleep.id, title: "Dreams", startTime: 30),
                Chapter(trackID: sourceSleep.id, title: "Waking", startTime: 150),
                Chapter(trackID: sourceForest.id, title: "Trees", startTime: 20)
            ]
        )
        recipient = makePlayer(
            tracks: [ocean],
            chapters: [Chapter(trackID: ocean.id, title: "Whales", startTime: 40)]
        )
        recipient.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: storeURL))

        let candidates = sender.chapterPlaylists.candidates(player: sender)
        let ordered = try ["Dreams", "Whales", "Waking", "Trees"].map { title in
            try XCTUnwrap(candidates.first { $0.chapter.title == title })
        }
        let id = try XCTUnwrap(sender.chapterPlaylists.create(name: "Evening", candidates: ordered))
        shared = try sender.chapterPlaylists.makeSharedPlaylist(
            playlistID: id, options: ChapterPlaylistShareOptions(), player: sender
        )
        shared.chapters[0].playbackRate = 1.5
        shared.chapters[0].startTime = 50
        shared.chapters[0].endTime = 100
        shared.chapters[2].endTime = 280
    }

    override func tearDown() async throws {
        sender.chapterPlaylists.stop()
        recipient.chapterPlaylists.stop()
        sender = nil
        recipient = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func makePlayer(tracks: [AudioTrack], chapters: [Chapter]) -> PlayerViewModel {
        let player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: StubAudioEngine()),
            chapters: chapters
        )
        player.chapterPlaylists.automaticMonitoring = false
        return player
    }

    private func importer() throws -> ChapterPlaylistImportModel {
        let model = ChapterPlaylistImportModel(player: recipient, playlists: recipient.chapterPlaylists)
        model.inputText = try shared.encodedText()
        XCTAssertTrue(model.preview(), model.errorText ?? "")
        return model
    }

    @discardableResult
    private func savePartial() throws -> UUID {
        let model = try importer()
        model.deferUnresolved()
        return try XCTUnwrap(model.save(), model.errorText ?? "")
    }

    private func review() throws -> PendingChapterPlaylistImportModel {
        let pending = try XCTUnwrap(recipient.chapterPlaylists.pendingChapterImports.first)
        return PendingChapterPlaylistImportModel(
            pendingID: pending.id, player: recipient, playlists: recipient.chapterPlaylists
        )
    }

    private func playlist(_ id: UUID) throws -> ChapterPlaylist {
        try XCTUnwrap(recipient.chapterPlaylists.saved.playlists.first { $0.id == id })
    }

    private var alerts: PendingChapterAlertsModel {
        recipient.chapterPlaylists.pendingAlerts
    }

    private func pendingID() throws -> UUID {
        try XCTUnwrap(recipient.chapterPlaylists.pendingChapterImports.first).id
    }

    func testMainBannerAppearsOnlyWhenMatchingEpisodeArrives() throws {
        try savePartial()
        alerts.refresh(player: recipient)
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)

        recipient.addToLibrary(AudioTrack(
            url: directory.appendingPathComponent("recipient/unrelated.mp3"),
            title: "Cooking Dinner", artist: "Chef", duration: 300, kind: .podcast
        ))
        alerts.refresh(player: recipient)
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)

        recipient.addToLibrary(sleep)
        alerts.refresh(player: recipient)
        let alert = try XCTUnwrap(alerts.visibleAlerts.first)
        XCTAssertEqual(alerts.visibleAlerts.count, 1)
        XCTAssertEqual(alert.id, try pendingID())
        XCTAssertEqual(alert.readyChapters, [0, 2])
        XCTAssertEqual(alert.pendingCount, 3)
        XCTAssertEqual(alert.episodeTitles, ["Sleep Science"])
        XCTAssertEqual(alert.headline, "2 shared chapters are ready for Evening")
        XCTAssertFalse(alert.isComplete)
        XCTAssertEqual(recipient.chapterPlaylists.saved.playlists.first?.entries.map { $0.title }, ["Whales"])

        XCTAssertTrue(recipient.removeFromLibrary(trackID: sleep.id))
        alerts.refresh(player: recipient)
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)
    }

    func testReviewOpensSelectedPlaylistAndImportClearsNotification() throws {
        try savePartial()
        shared.name = "Morning"
        try savePartial()
        let pending = recipient.chapterPlaylists.pendingChapterImports
        XCTAssertEqual(pending.count, 2)

        recipient.addToLibrary(sleep)
        recipient.addToLibrary(forest)
        alerts.refresh(player: recipient)
        XCTAssertEqual(alerts.visibleAlerts.map { $0.id }, pending.map { $0.id })

        let second = pending[1]
        XCTAssertTrue(alerts.openReview(second.id))
        XCTAssertEqual(alerts.reviewRequest?.id, second.id)

        let review = PendingChapterPlaylistImportModel(
            pendingID: second.id, player: recipient, playlists: recipient.chapterPlaylists
        )
        XCTAssertNotNil(review.save(), review.errorText ?? "")
        alerts.closeReview()
        XCTAssertNil(alerts.reviewRequest)
        XCTAssertEqual(alerts.visibleAlerts.map { $0.id }, [pending[0].id])
        XCTAssertFalse(alerts.openReview(second.id))
        XCTAssertNil(alerts.reviewRequest)
    }

    func testDismissalKeepsPendingChaptersAndNewEpisodeNotifiesAgain() throws {
        try savePartial()
        let id = try pendingID()
        recipient.addToLibrary(sleep)
        alerts.refresh(player: recipient)

        XCTAssertTrue(alerts.dismiss(id))
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)
        XCTAssertEqual(alerts.hiddenAlerts.map { $0.id }, [id])
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2, 3])

        alerts.refresh(player: recipient, force: true)
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)

        recipient.addToLibrary(forest)
        alerts.refresh(player: recipient)
        XCTAssertEqual(alerts.visibleAlerts.first?.readyChapters, [0, 2, 3])
        XCTAssertEqual(alerts.visibleAlerts.first?.isComplete, true)

        XCTAssertTrue(alerts.dismiss(id))
        XCTAssertTrue(alerts.restore(id))
        XCTAssertEqual(alerts.visibleAlerts.map { $0.id }, [id])
    }

    func testSnoozeExpiresAndNewChaptersInterruptSnooze() throws {
        try savePartial()
        let id = try pendingID()
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let model = PendingChapterAlertsModel(now: { clock })
        model.connect(playlists: recipient.chapterPlaylists)
        recipient.addToLibrary(sleep)
        model.refresh(player: recipient)

        XCTAssertTrue(model.snooze(id, for: .fifteenMinutes))
        XCTAssertTrue(model.visibleAlerts.isEmpty)
        XCTAssertEqual(model.nextSnoozeExpiry, clock.addingTimeInterval(900))

        clock = clock.addingTimeInterval(899)
        model.updateVisibility()
        XCTAssertTrue(model.visibleAlerts.isEmpty)

        clock = clock.addingTimeInterval(1)
        model.updateVisibility()
        XCTAssertEqual(model.visibleAlerts.map { $0.id }, [id])

        XCTAssertTrue(model.snooze(id, for: .oneHour))
        recipient.addToLibrary(forest)
        model.refresh(player: recipient)
        XCTAssertEqual(model.visibleAlerts.first?.readyChapters, [0, 2, 3])
    }

    func testTomorrowReminderUsesNextMorningAcrossDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 22)))
        let reminder = PendingChapterSnooze.tomorrowMorning.date(after: now, calendar: calendar)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 3)
        XCTAssertEqual(components.day, 8)
        XCTAssertEqual(components.hour, 9)
        XCTAssertEqual(components.minute, 0)
    }

    func testNotificationChoicesSurviveRestartAndPlaylistUndo() throws {
        try savePartial()
        let id = try pendingID()
        recipient.addToLibrary(sleep)
        alerts.refresh(player: recipient)
        XCTAssertTrue(alerts.snooze(id, for: .tomorrowMorning))

        recipient.chapterPlaylists.discardPendingChapters([3], from: id)
        recipient.chapterPlaylists.undo()
        alerts.refresh(player: recipient)
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)
        XCTAssertNotNil(alerts.suppression(for: id))

        let restarted = makePlayer(tracks: [ocean, sleep], chapters: [])
        restarted.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: storeURL))
        let restored = restarted.chapterPlaylists.pendingAlerts
        restored.refresh(player: restarted)
        XCTAssertEqual(restored.alerts.map { $0.id }, [id])
        XCTAssertTrue(restored.visibleAlerts.isEmpty)
        XCTAssertEqual(restored.suppression(for: id), alerts.suppression(for: id))

        XCTAssertTrue(restored.setEnabled(false))
        let again = makePlayer(tracks: [ocean, sleep], chapters: [])
        again.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: storeURL))
        again.chapterPlaylists.pendingAlerts.refresh(player: again)
        XCTAssertFalse(again.chapterPlaylists.pendingAlerts.preferences.enabled)
        XCTAssertTrue(again.chapterPlaylists.pendingAlerts.visibleAlerts.isEmpty)

        XCTAssertTrue(again.chapterPlaylists.pendingAlerts.restore())
        XCTAssertTrue(again.chapterPlaylists.pendingAlerts.preferences.enabled)
        XCTAssertEqual(again.chapterPlaylists.pendingAlerts.visibleAlerts.map { $0.id }, [id])
    }

    func testWaitForCompletePlaylistAndBulkActions() throws {
        try savePartial()
        shared.name = "Morning"
        try savePartial()
        recipient.addToLibrary(sleep)
        alerts.refresh(player: recipient)
        XCTAssertEqual(alerts.visibleAlerts.count, 2)

        XCTAssertTrue(alerts.setOnlyCompletePlaylists(true))
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)
        XCTAssertEqual(alerts.hiddenAlerts.count, 2)

        recipient.addToLibrary(forest)
        alerts.refresh(player: recipient)
        XCTAssertEqual(alerts.visibleAlerts.count, 2)
        XCTAssertTrue(alerts.visibleAlerts.allSatisfy { $0.isComplete })

        XCTAssertTrue(alerts.snoozeAll(for: .oneHour))
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)
        XCTAssertTrue(alerts.restore())
        XCTAssertEqual(alerts.visibleAlerts.count, 2)

        XCTAssertTrue(alerts.dismissAll())
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.count, 2)

        XCTAssertTrue(alerts.setEnabled(false))
        XCTAssertTrue(alerts.restore())
        XCTAssertEqual(alerts.visibleAlerts.count, 2)
    }

    func testDuplicateEpisodesAskListenerToChoose() throws {
        try savePartial()
        recipient.addToLibrary(sleep)
        recipient.addToLibrary(AudioTrack(
            url: directory.appendingPathComponent("other/sleep.mp3"),
            title: "Sleep Science", artist: "Jon", duration: 300, kind: .podcast
        ))
        alerts.refresh(player: recipient)
        let alert = try XCTUnwrap(alerts.visibleAlerts.first)
        XCTAssertTrue(alert.readyChapters.isEmpty)
        XCTAssertEqual(alert.reviewEpisodes, ["Sleep Science"])
        XCTAssertEqual(alert.headline, "Shared chapters for Evening need your review")
    }

    func testDeletedDestinationAndDiscardUndoUpdateNotifications() throws {
        let playlistID = try savePartial()
        let id = try pendingID()
        recipient.addToLibrary(sleep)
        alerts.refresh(player: recipient)

        recipient.chapterPlaylists.select(playlistID)
        recipient.chapterPlaylists.deleteSelected()
        alerts.refresh(player: recipient)
        let alert = try XCTUnwrap(alerts.visibleAlerts.first)
        XCTAssertNil(alert.destinationName)
        XCTAssertTrue(alert.detail.contains("destination playlist was deleted"))

        recipient.chapterPlaylists.undo()
        alerts.refresh(player: recipient)
        XCTAssertEqual(alerts.visibleAlerts.first?.destinationName, "Evening")

        XCTAssertTrue(alerts.dismiss(id))
        XCTAssertTrue(recipient.chapterPlaylists.discardPendingChapters(from: id))
        alerts.refresh(player: recipient)
        XCTAssertTrue(alerts.alerts.isEmpty)
        XCTAssertTrue(alerts.preferences.suppressions.isEmpty)

        recipient.chapterPlaylists.undo()
        alerts.refresh(player: recipient)
        XCTAssertEqual(alerts.visibleAlerts.map { $0.id }, [id])
    }

    func testFailedNotificationSaveKeepsBannerVisible() throws {
        try savePartial()
        let id = try pendingID()
        recipient.addToLibrary(sleep)
        alerts.refresh(player: recipient)

        let blocked = directory.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blocked)
        alerts.attach(StudyFileStore<PendingChapterAlertPreferences>(
            fileURL: blocked.appendingPathComponent("alerts.json")
        ))
        alerts.refresh(player: recipient)

        XCTAssertFalse(alerts.dismiss(id))
        XCTAssertNotNil(alerts.errorText)
        XCTAssertEqual(alerts.visibleAlerts.map { $0.id }, [id])
    }

    func testMonitoringAutomaticallyDetectsLibraryChanges() async throws {
        try savePartial()
        alerts.startMonitoring(player: recipient)
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)

        recipient.addToLibrary(sleep)
        for _ in 0..<100 {
            if !alerts.visibleAlerts.isEmpty { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(alerts.visibleAlerts.first?.readyChapters, [0, 2])

        let id = try pendingID()
        XCTAssertTrue(recipient.chapterPlaylists.discardPendingChapters(from: id))
        for _ in 0..<100 {
            if alerts.visibleAlerts.isEmpty { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)
    }
}
