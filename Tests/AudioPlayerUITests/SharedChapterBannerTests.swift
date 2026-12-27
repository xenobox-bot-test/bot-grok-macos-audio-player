import XCTest
import SwiftUI
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SharedChapterBannerTests: XCTestCase {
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

    private var alerts: PendingChapterAlertsModel {
        recipient.chapterPlaylists.pendingAlerts
    }



    private var previewEngine: StubAudioEngine!

    private var choices: SharedChapterBannerModel {
        alerts.quickChoices
    }

    private func prepare(all: Bool = false) throws -> (playlist: UUID, pending: UUID) {
        let playlistID = try savePartial()
        recipient.addToLibrary(sleep)
        if all { recipient.addToLibrary(forest) }
        alerts.refresh(player: recipient)
        previewEngine = StubAudioEngine()
        let engine = previewEngine!
        choices.makeEngine = { engine }
        choices.automaticMonitoring = false
        return (playlistID, try XCTUnwrap(recipient.chapterPlaylists.pendingChapterImports.first).id)
    }

    private func savedPlaylist(_ id: UUID) throws -> ChapterPlaylist {
        try XCTUnwrap(recipient.chapterPlaylists.saved.playlists.first { $0.id == id })
    }

    func testSelectedChaptersAreAddedAndOthersRemainPending() throws {
        let setup = try prepare(all: true)
        let rows = choices.rows(for: setup.pending)
        XCTAssertEqual(rows.map { $0.title }, ["Dreams", "Waking", "Trees"])
        XCTAssertTrue(rows.allSatisfy { $0.isReady })

        XCTAssertTrue(choices.setSelected(true, chapter: 2, in: setup.pending))
        XCTAssertTrue(choices.addSelected(from: setup.pending, displayed: choices.rows(for: setup.pending)))

        XCTAssertEqual(try savedPlaylist(setup.playlist).entries.map { $0.title }, ["Whales", "Waking"])
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 3])
        XCTAssertTrue(choices.state.group(setup.pending).selected.isEmpty)
        let disk = try XCTUnwrap(StudyFileStore<ChapterPlaylistState>(fileURL: storeURL).load())
        XCTAssertEqual(disk, recipient.chapterPlaylists.saved)
    }

    func testChoicesAndPreviewSettingsSurviveRestart() throws {
        let setup = try prepare()
        XCTAssertTrue(choices.setPreviewLength(.fifteenSeconds))
        XCTAssertTrue(choices.setAddToEnd(true))
        XCTAssertTrue(choices.setResumeMainPlayback(false))
        XCTAssertTrue(choices.startPreview(chapter: 0, in: setup.pending))
        choices.stopPreview()
        XCTAssertTrue(choices.setSelected(true, chapter: 0, in: setup.pending))
        XCTAssertTrue(choices.setHeld(true, chapters: [2], in: setup.pending))

        let restarted = makePlayer(tracks: [ocean, sleep], chapters: [])
        restarted.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: storeURL))
        restarted.chapterPlaylists.pendingAlerts.refresh(player: restarted)
        let restored = restarted.chapterPlaylists.pendingAlerts.quickChoices
        XCTAssertEqual(restored.state.previewLength, .fifteenSeconds)
        XCTAssertTrue(restored.state.addToEnd)
        XCTAssertFalse(restored.state.resumeMainPlayback)
        XCTAssertEqual(restored.state.group(setup.pending).selected, [0])
        XCTAssertEqual(restored.state.group(setup.pending).held, [2])
        XCTAssertEqual(restored.state.group(setup.pending).previewed, [0])
    }

    func testHoldingAndReleasingChaptersControlsSelection() throws {
        let setup = try prepare()
        XCTAssertTrue(choices.selectReady(in: setup.pending))
        XCTAssertEqual(choices.state.group(setup.pending).selected, [0, 2])

        XCTAssertTrue(choices.setHeld(true, chapters: [0], in: setup.pending))
        XCTAssertEqual(choices.state.group(setup.pending).selected, [2])
        XCTAssertFalse(choices.setSelected(true, chapter: 0, in: setup.pending))
        XCTAssertTrue(choices.selectReady(in: setup.pending))
        XCTAssertEqual(choices.state.group(setup.pending).selected, [2])
        XCTAssertEqual(choices.importsWithHeldChapters.map { $0.id }, [setup.pending])

        XCTAssertTrue(choices.setHeld(false, chapters: [0], in: setup.pending))
        XCTAssertEqual(choices.heldCount(for: setup.pending), 0)
        XCTAssertTrue(choices.setSelected(true, chapter: 0, in: setup.pending))
        XCTAssertFalse(choices.setSelected(true, chapter: 3, in: setup.pending))
        XCTAssertFalse(choices.setHeld(true, chapters: [99], in: setup.pending))
    }

    func testPreviewUsesSharedTimingAndStopsAtConfiguredLength() throws {
        let setup = try prepare()
        XCTAssertTrue(choices.setPreviewLength(.fifteenSeconds))
        XCTAssertTrue(choices.startPreview(chapter: 0, in: setup.pending))

        XCTAssertTrue(previewEngine.isPlaying)
        XCTAssertEqual(previewEngine.currentTime, 50)
        XCTAssertEqual(previewEngine.rate, 1.5)
        XCTAssertEqual(choices.preview?.end, 65)
        XCTAssertNil(recipient.currentTrack)

        XCTAssertFalse(choices.seekPreview(to: 49))
        XCTAssertTrue(choices.seekPreview(to: 55))
        choices.togglePreviewPause()
        XCTAssertFalse(previewEngine.isPlaying)
        XCTAssertEqual(choices.preview?.paused, true)
        choices.checkPreview()
        XCTAssertNotNil(choices.preview)

        choices.togglePreviewPause()
        XCTAssertTrue(previewEngine.isPlaying)
        previewEngine.currentTime = 65
        choices.checkPreview()
        XCTAssertNil(choices.preview)
        XCTAssertFalse(previewEngine.isPlaying)

        XCTAssertTrue(choices.selectReady(in: setup.pending, onlyPreviewed: true))
        XCTAssertEqual(choices.state.group(setup.pending).selected, [0])
    }

    func testPreviewPausesAndResumesMainListeningWithoutChangingPosition() throws {
        let setup = try prepare()
        XCTAssertTrue(recipient.playFromLibrary(trackID: ocean.id))
        XCTAssertTrue(recipient.seek(to: 70))

        XCTAssertTrue(choices.startPreview(chapter: 0, in: setup.pending))
        XCTAssertFalse(recipient.isPlaying)
        XCTAssertTrue(choices.startPreview(chapter: 2, in: setup.pending))
        XCTAssertEqual(choices.preview?.chapter, 2)
        choices.stopPreview()

        XCTAssertTrue(recipient.isPlaying)
        XCTAssertEqual(recipient.currentTrack?.id, ocean.id)
        XCTAssertEqual(recipient.currentTime, 70)

        XCTAssertTrue(choices.startPreview(chapter: 0, in: setup.pending))
        XCTAssertTrue(recipient.togglePlayPause())
        choices.checkPreview()
        XCTAssertNil(choices.preview)
        XCTAssertFalse(previewEngine.isPlaying)
        XCTAssertTrue(recipient.isPlaying)

        XCTAssertTrue(choices.setResumeMainPlayback(false))
        XCTAssertTrue(choices.startPreview(chapter: 0, in: setup.pending))
        choices.stopPreview()
        XCTAssertFalse(recipient.isPlaying)
    }

    func testPreviewReportsMissingAndShortAudio() throws {
        let setup = try prepare()
        previewEngine.missingURLs = [sleep.url]
        XCTAssertTrue(recipient.playFromLibrary(trackID: ocean.id))
        XCTAssertFalse(choices.startPreview(chapter: 0, in: setup.pending))
        XCTAssertNotNil(choices.errorText)
        XCTAssertNil(choices.preview)
        XCTAssertTrue(recipient.isPlaying)

        previewEngine.missingURLs = []
        let short = ShortSharedChapterEngine()
        choices.makeEngine = { short }
        XCTAssertFalse(choices.startPreview(chapter: 0, in: setup.pending))
        XCTAssertEqual(choices.errorText, "The audio file ends before this chapter starts")
        XCTAssertFalse(choices.startPreview(chapter: 3, in: setup.pending))

        choices.makeEngine = { [engine = previewEngine!] in engine }
        XCTAssertTrue(choices.startPreview(chapter: 0, in: setup.pending))
        XCTAssertTrue(recipient.removeFromLibrary(trackID: sleep.id))
        choices.checkPreview()
        XCTAssertNil(choices.preview)
        XCTAssertNotNil(choices.errorText)
    }

    func testAlternateDestinationCreatesPlaylistAndUndoRestoresImport() throws {
        let setup = try prepare()
        choices.setDestination(.newPlaylist("Evening"), for: setup.pending)
        XCTAssertTrue(choices.setSelected(true, chapter: 0, in: setup.pending))
        XCTAssertFalse(choices.addSelected(from: setup.pending))
        XCTAssertEqual(recipient.chapterPlaylists.saved.playlists.count, 1)

        choices.setDestination(.newPlaylist("Favorites"), for: setup.pending)
        XCTAssertTrue(choices.addSelected(from: setup.pending))
        let created = try XCTUnwrap(recipient.chapterPlaylists.saved.playlists.first { $0.name == "Favorites" })
        XCTAssertEqual(created.entries.map { $0.title }, ["Dreams"])
        XCTAssertEqual(created.entries.first?.playbackRate, 1.5)
        XCTAssertEqual(try savedPlaylist(setup.playlist).entries.map { $0.title }, ["Whales"])
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.playlistID, setup.playlist)

        XCTAssertTrue(choices.canUndo)
        XCTAssertTrue(choices.undo())
        XCTAssertFalse(recipient.chapterPlaylists.saved.playlists.contains { $0.name == "Favorites" })
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2, 3])
        XCTAssertEqual(choices.state.group(setup.pending).selected, [0])
    }

    func testSkippingLastChaptersAndUndoRestoresNotification() throws {
        let setup = try prepare()
        XCTAssertTrue(choices.startPreview(chapter: 0, in: setup.pending))
        XCTAssertTrue(choices.skip([0, 2, 3], from: setup.pending))
        XCTAssertNil(choices.preview)
        XCTAssertTrue(recipient.chapterPlaylists.pendingChapterImports.isEmpty)
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)
        XCTAssertEqual(try savedPlaylist(setup.playlist).entries.map { $0.title }, ["Whales"])

        XCTAssertTrue(choices.undo())
        XCTAssertEqual(alerts.visibleAlerts.map { $0.id }, [setup.pending])
        XCTAssertEqual(choices.state.group(setup.pending).previewed, [0])

        XCTAssertTrue(choices.skip([0], from: setup.pending))
        XCTAssertNotNil(recipient.chapterPlaylists.create(name: "Later Change"))
        XCTAssertFalse(choices.canUndo)
        XCTAssertFalse(choices.undo())
        XCTAssertTrue(recipient.chapterPlaylists.saved.playlists.contains { $0.name == "Later Change" })
    }

    func testStaleLibraryAndDeletedDestinationPreventAdding() throws {
        let setup = try prepare()
        XCTAssertFalse(choices.addSelected(from: setup.pending))
        XCTAssertTrue(choices.setSelected(true, chapter: 0, in: setup.pending))
        let displayed = choices.rows(for: setup.pending)

        let other = try XCTUnwrap(recipient.chapterPlaylists.create(name: "Other"))
        choices.setDestination(.existing(other), for: setup.pending)
        recipient.chapterPlaylists.select(other)
        recipient.chapterPlaylists.deleteSelected()
        XCTAssertFalse(choices.addSelected(from: setup.pending, displayed: displayed))
        XCTAssertEqual(choices.errorText, "The destination playlist was deleted. Choose another destination")

        choices.setDestination(.original, for: setup.pending)
        XCTAssertTrue(recipient.removeFromLibrary(trackID: sleep.id))
        XCTAssertFalse(choices.addSelected(from: setup.pending, displayed: displayed))
        XCTAssertEqual(try savedPlaylist(setup.playlist).entries.map { $0.title }, ["Whales"])
        XCTAssertEqual(recipient.chapterPlaylists.pendingChapterImports.first?.pendingChapters, [0, 2, 3])
    }

    func testFailedPlaylistSaveRollsBackChapterChoices() throws {
        let setup = try prepare()
        XCTAssertTrue(choices.setSelected(true, chapter: 0, in: setup.pending))
        try FileManager.default.removeItem(at: storeURL)
        try FileManager.default.createDirectory(at: storeURL, withIntermediateDirectories: false)

        XCTAssertFalse(choices.addSelected(from: setup.pending))
        XCTAssertNotNil(choices.errorText)
        XCTAssertEqual(choices.state.group(setup.pending).selected, [0])
        XCTAssertEqual(try savedPlaylist(setup.playlist).entries.map { $0.title }, ["Whales"])

        let choicesURL = directory.appendingPathComponent("playlists-banner-choices.json")
        let disk = try XCTUnwrap(StudyFileStore<SharedChapterBannerState>(fileURL: choicesURL).load())
        XCTAssertEqual(disk.group(setup.pending).selected, [0])
    }

    func testUnreadableChoicesCanBeBackedUpAndReset() throws {
        let setup = try prepare()
        let url = directory.appendingPathComponent("playlists-banner-choices.json")
        try Data("broken".utf8).write(to: url)
        let store = StudyFileStore<SharedChapterBannerState>(fileURL: url)
        choices.attach(store)

        XCTAssertTrue(choices.loadFailed)
        XCTAssertFalse(choices.setSelected(true, chapter: 0, in: setup.pending))
        XCTAssertFalse(choices.skip([0], from: setup.pending))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "broken")

        XCTAssertTrue(choices.recoverUnreadableChoices())
        XCTAssertFalse(choices.loadFailed)
        XCTAssertEqual(try String(contentsOf: store.backupURL, encoding: .utf8), "broken")
        XCTAssertTrue(choices.setSelected(true, chapter: 0, in: setup.pending))
    }

    func testHiddenNotificationsCanBeRestoredFromMainScreen() throws {
        let setup = try prepare()
        XCTAssertTrue(alerts.snooze(setup.pending, for: .oneHour))
        XCTAssertTrue(alerts.visibleAlerts.isEmpty)
        XCTAssertEqual(alerts.hiddenAlerts.map { $0.id }, [setup.pending])

        XCTAssertTrue(alerts.setOnlyCompletePlaylists(true))
        XCTAssertTrue(alerts.restoreHiddenNotifications())
        XCTAssertEqual(alerts.visibleAlerts.map { $0.id }, [setup.pending])
        XCTAssertFalse(alerts.preferences.onlyCompletePlaylists)
    }
}

@MainActor
private final class ShortSharedChapterEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 20
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }
    func stop() { isPlaying = false }
}
