import XCTest
import SwiftUI
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ChapterPlaylistTests: XCTestCase {
    private var directory: URL!
    private var engine: StubAudioEngine!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var third: AudioTrack!
    private var firstIntro: Chapter!
    private var firstMiddle: Chapter!
    private var firstEnd: Chapter!
    private var secondMain: Chapter!
    private var thirdMain: Chapter!
    private var player: PlayerViewModel!
    private var playlists: ChapterPlaylistModel!
    private var fileURL: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("chapter-playlists-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Ocean Stories", artist: "Mina", duration: 300, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Sleep Science", artist: "Jon", duration: 300, kind: .podcast)
        third = AudioTrack(url: directory.appendingPathComponent("third.mp3"), title: "City History", duration: 300, kind: .podcast)
        firstIntro = Chapter(trackID: first.id, title: "Intro", startTime: 0)
        firstMiddle = Chapter(trackID: first.id, title: "Whales", startTime: 40)
        firstEnd = Chapter(trackID: first.id, title: "Closing", startTime: 200)
        secondMain = Chapter(trackID: second.id, title: "Dreams", startTime: 30)
        thirdMain = Chapter(trackID: third.id, title: "Railways", startTime: 60)
        engine = StubAudioEngine()
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: engine
        )
        player = PlayerViewModel(
            library: [first, second, third],
            controller: controller,
            chapters: [
                firstEnd, firstIntro, firstMiddle, secondMain,
                Chapter(trackID: second.id, title: "Morning", startTime: 120),
                thirdMain
            ]
        )
        player.selectQueueTrack(id: first.id)
        fileURL = directory.appendingPathComponent("chapter-playlists.json")
        playlists = player.chapterPlaylists
        playlists.automaticMonitoring = false
        playlists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: fileURL))
    }

    override func tearDown() async throws {
        playlists.stop()
        playlists = nil
        player = nil
        engine = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func candidate(_ chapter: Chapter) throws -> ChapterPlaylistCandidate {
        try XCTUnwrap(playlists.candidates(for: chapter.trackID, player: player).first {
            $0.chapter.id == chapter.id
        })
    }

    @discardableResult
    private func makePlaylist(_ chapters: [Chapter], name: String = "Commute") throws -> UUID {
        let chosen = try chapters.map { try candidate($0) }
        return try XCTUnwrap(playlists.create(name: name, candidates: chosen))
    }

    private var entries: [ChapterPlaylistEntry] {
        playlists.saved.selected?.entries ?? []
    }

    func testCatalogUsesFollowingChapterAndEpisodeEnd() throws {
        let catalog = playlists.candidates(for: first.id, player: player)
        XCTAssertEqual(catalog.map { $0.chapter.title }, ["Intro", "Whales", "Closing"])
        XCTAssertEqual(catalog.map { $0.endTime }, [40, 200, 300])
        XCTAssertTrue(try candidate(firstMiddle).matches("mina whales"))
        XCTAssertFalse(try candidate(firstMiddle).matches("dreams"))

        let unknown = AudioTrack(url: directory.appendingPathComponent("unknown.mp3"), title: "Unknown")
        let chapter = Chapter(trackID: unknown.id, title: "Only", startTime: 10)
        let unknownCatalog = ChapterPlaylistState.candidates(track: unknown, episodeTitle: unknown.title, chapters: [chapter])
        XCTAssertEqual(unknownCatalog.count, 1)
        XCTAssertFalse(unknownCatalog[0].isPlayable)
    }

    func testCreateAddAndRejectDuplicateChaptersAndNames() throws {
        try makePlaylist([firstMiddle])
        XCTAssertEqual(playlists.add(try [candidate(firstMiddle), candidate(secondMain), candidate(thirdMain)]), 2)
        XCTAssertEqual(entries.map { $0.title }, ["Whales", "Dreams", "Railways"])
        XCTAssertEqual(playlists.saved.selected?.episodeCount, 3)
        XCTAssertNil(playlists.create(name: "  commute "))
        XCTAssertNil(playlists.create(name: "   "))
        XCTAssertEqual(playlists.saved.playlists.count, 1)
        XCTAssertTrue(playlists.rename("Evening"))
        XCTAssertEqual(playlists.saved.selected?.name, "Evening")
    }

    func testReorderDuplicateRemoveAndUndoPersist() throws {
        try makePlaylist([firstMiddle, secondMain, thirdMain])
        playlists.move(entries[2].id, to: 0)
        XCTAssertEqual(entries.map { $0.title }, ["Railways", "Whales", "Dreams"])
        playlists.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(entries.map { $0.title }, ["Whales", "Dreams", "Railways"])

        playlists.duplicateEntry(entries[0].id)
        XCTAssertEqual(entries.map { $0.title }, ["Whales", "Whales", "Dreams", "Railways"])
        XCTAssertNotEqual(entries[0].id, entries[1].id)
        playlists.remove(entries[1].id)
        playlists.undo()
        XCTAssertEqual(entries.count, 4)

        let restored = ChapterPlaylistModel()
        restored.attach(StudyFileStore<ChapterPlaylistState>(fileURL: fileURL))
        XCTAssertEqual(restored.saved, playlists.saved)
    }

    func testContinuousPlaybackAcrossEpisodesStopsAtLastSelectedChapter() throws {
        try makePlaylist([secondMain, firstMiddle, thirdMain])
        XCTAssertTrue(playlists.start(player: player))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 30)
        XCTAssertTrue(player.isPlaying)

        engine.currentTime = 119
        playlists.check()
        XCTAssertEqual(playlists.activeEntry?.title, "Dreams")

        engine.currentTime = 120
        _ = player.refreshPlaybackProgress(elapsed: 0)
        XCTAssertEqual(player.currentTrack?.id, first.id)
        XCTAssertEqual(player.currentTime, 40)

        engine.currentTime = 200
        playlists.check()
        XCTAssertEqual(player.currentTrack?.id, third.id)
        XCTAssertEqual(player.currentTime, 60)

        engine.currentTime = 300
        player.controller.trackDidFinish()
        XCTAssertFalse(playlists.isActive)
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(playlists.saved.selected?.checkpoint)
        XCTAssertNil(player.controller.chapterPlaylistFinishHandler)
    }

    func testEpisodeEndImmediatelyContinuesPlaylistDespiteGlobalRepeat() throws {
        player.setRepeatMode(.one)
        try makePlaylist([firstEnd, secondMain])
        XCTAssertTrue(playlists.start(player: player))
        engine.currentTime = 300
        player.controller.trackDidFinish()
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 30)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.controller.repeatMode, .one)
    }

    func testPauseBetweenChaptersAndRepeatPlaylist() throws {
        try makePlaylist([firstMiddle, secondMain])
        playlists.setPausesBetweenChapters(true)
        playlists.setRepeats(true)
        XCTAssertTrue(playlists.start(player: player))

        engine.currentTime = 200
        playlists.check()
        XCTAssertEqual(playlists.activeEntry?.title, "Dreams")
        XCTAssertTrue(playlists.isWaiting)
        XCTAssertFalse(player.isPlaying)
        playlists.check()
        XCTAssertFalse(player.isPlaying)

        playlists.togglePause()
        XCTAssertTrue(player.isPlaying)
        XCTAssertFalse(playlists.isWaiting)
        engine.currentTime = 120
        playlists.check()
        XCTAssertEqual(playlists.activeEntry?.title, "Whales")
        XCTAssertTrue(playlists.isWaiting)
    }

    func testStopSavesPositionAndRestoredPlaylistResumes() throws {
        try makePlaylist([firstMiddle, secondMain])
        XCTAssertTrue(player.seek(to: 15))
        XCTAssertTrue(playlists.start(player: player))
        engine.currentTime = 85
        playlists.togglePause()
        XCTAssertFalse(player.isPlaying)
        playlists.togglePause()
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.currentTime, 85)
        playlists.stopAndReturn()
        XCTAssertEqual(player.currentTrack?.id, first.id)
        XCTAssertEqual(player.currentTime, 15)
        XCTAssertFalse(player.isPlaying)

        let restored = ChapterPlaylistModel()
        restored.automaticMonitoring = false
        restored.attach(StudyFileStore<ChapterPlaylistState>(fileURL: fileURL))
        XCTAssertEqual(restored.saved.selected?.checkpoint?.position, 85)
        XCTAssertTrue(restored.start(player: player, resume: true))
        XCTAssertEqual(player.currentTime, 85)
        XCTAssertEqual(restored.activeEntry?.title, "Whales")
        restored.stop()
    }

    func testTrimmingAndCustomSpeedApplyDuringPlayback() throws {
        try makePlaylist([firstMiddle, secondMain])
        let id = entries[0].id
        XCTAssertTrue(playlists.start(player: player))
        XCTAssertTrue(playlists.updateEntry(id, title: "Whale Calls", start: 60, end: 90, rate: 1.5))
        XCTAssertEqual(player.currentTime, 60)
        XCTAssertEqual(player.controller.rate.value, 1.5)
        XCTAssertEqual(playlists.activeEntry?.title, "Whale Calls")

        XCTAssertFalse(playlists.updateEntry(id, title: "Invalid", start: 10, end: 90, rate: nil))
        XCTAssertEqual(playlists.activeEntry?.title, "Whale Calls")

        engine.currentTime = 90
        playlists.check()
        XCTAssertEqual(playlists.activeEntry?.title, "Dreams")
        XCTAssertEqual(player.controller.rate.value, 1)
        XCTAssertEqual(player.batchTranscriptChapters(for: first.id).map { $0.title }, ["Intro", "Whales", "Closing"])
    }

    func testLiveReorderingAndRemovingCurrentChapterChangesNextPlayback() throws {
        try makePlaylist([firstIntro, firstMiddle, secondMain, thirdMain])
        XCTAssertTrue(playlists.start(player: player))
        playlists.move(entries[3].id, to: 1)
        playlists.next()
        XCTAssertEqual(playlists.activeEntry?.title, "Railways")

        playlists.remove(try XCTUnwrap(playlists.activeEntryID))
        XCTAssertEqual(playlists.activeEntry?.title, "Whales")
        XCTAssertTrue(player.isPlaying)

        playlists.deleteSelected()
        XCTAssertFalse(playlists.isActive)
        XCTAssertFalse(player.isPlaying)
        playlists.undo()
        XCTAssertEqual(playlists.saved.playlists.count, 1)

        let last = try XCTUnwrap(entries.last)
        XCTAssertTrue(playlists.start(player: player, entryID: last.id))
        playlists.remove(last.id)
        XCTAssertFalse(playlists.isActive)
        XCTAssertFalse(player.isPlaying)
    }

    func testUnavailableAndUnreadableEpisodesAreSkipped() throws {
        try makePlaylist([firstMiddle, secondMain, thirdMain, firstEnd])
        XCTAssertTrue(player.removeFromLibrary(trackID: third.id))
        engine.missingURLs.insert(second.url)
        XCTAssertTrue(playlists.start(player: player))

        engine.currentTime = 200
        playlists.check()
        XCTAssertEqual(playlists.activeEntry?.title, "Closing")
        XCTAssertEqual(player.currentTrack?.id, first.id)
        XCTAssertEqual(playlists.warnings.count, 2)
    }

    func testManualSeekWithinChapterContinuesAndOutsideSeekEndsSession() throws {
        try makePlaylist([firstMiddle, secondMain])
        XCTAssertTrue(playlists.start(player: player))
        XCTAssertTrue(player.seek(to: 100))
        playlists.check()
        XCTAssertTrue(playlists.isActive)

        XCTAssertTrue(player.seek(to: 250))
        playlists.check()
        XCTAssertFalse(playlists.isActive)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.currentTime, 250)
        XCTAssertEqual(playlists.saved.selected?.checkpoint?.position, 100)
    }

    func testSleepTimerStopsPlaylistAndKeepsNextChapterForResume() throws {
        try makePlaylist([firstEnd, secondMain])
        XCTAssertTrue(playlists.start(player: player))
        player.controller.startSleepTimerAtEndOfTrack()
        engine.currentTime = 300
        player.controller.trackDidFinish()
        playlists.check()
        XCTAssertFalse(playlists.isActive)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(playlists.saved.selected?.checkpoint?.entryID, entries[1].id)

        XCTAssertTrue(playlists.start(player: player, resume: true))
        XCTAssertEqual(playlists.activeEntry?.title, "Dreams")
    }

    func testChangedSourceChapterCanBeUpdatedAndEmbeddedChaptersAreIncluded() throws {
        let embedded = Chapter(trackID: first.id, title: "Embedded", startTime: 5)
        let other = AudioTrack(url: directory.appendingPathComponent("embedded.mp3"), title: "Embedded Episode", duration: 300, kind: .podcast)
        player.appendTracksToLibrary([other])
        player.embeddedChaptersByTrackID[other.id] = [
            Chapter(id: embedded.id, trackID: other.id, title: embedded.title, startTime: embedded.startTime)
        ]
        XCTAssertEqual(playlists.candidates(for: other.id, player: player).map { $0.chapter.title }, ["Embedded"])

        try makePlaylist([firstMiddle])
        let original = entries[0]
        var changed = original
        changed.chapterEnd = 180
        changed.endTime = 180
        let source = try candidate(firstMiddle)
        XCTAssertTrue(changed.differs(from: source))
        let updated = try XCTUnwrap(changed.updated(from: source))
        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.endTime, 200)
    }

    func testUnreadableSavedFileIsNotOverwrittenUntilRecovery() throws {
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: fileURL)
        let restored = ChapterPlaylistModel()
        let store = StudyFileStore<ChapterPlaylistState>(fileURL: fileURL)
        restored.attach(store)
        XCTAssertTrue(restored.loadFailed)
        XCTAssertNil(restored.create(name: "New"))
        XCTAssertEqual(try Data(contentsOf: fileURL), corrupt)
        restored.recoverUnreadablePlaylists()
        XCTAssertFalse(restored.loadFailed)
        XCTAssertEqual(try Data(contentsOf: store.backupURL), corrupt)
        XCTAssertNotNil(restored.create(name: "New"))
    }

    func testTimeParsingAndRemainingListeningDuration() throws {
        XCTAssertEqual(ChapterPlaylistState.parseTime("1:02:03"), 3723)
        XCTAssertEqual(ChapterPlaylistState.parseTime("2:30.5"), 150.5)
        XCTAssertNil(ChapterPlaylistState.parseTime("2:75"))
        XCTAssertNil(ChapterPlaylistState.parseTime("-1"))
        XCTAssertNil(ChapterPlaylistState.parseTime(""))
        XCTAssertNil(ChapterPlaylistState.parseTime("1::2"))

        try makePlaylist([firstMiddle, secondMain])
        var playlist = try XCTUnwrap(playlists.saved.selected)
        playlist.entries[1].playbackRate = 2
        playlist.checkpoint = ChapterPlaylistCheckpoint(entryID: playlist.entries[0].id, position: 100)
        XCTAssertEqual(playlist.remainingListeningDuration(defaultRate: 1), 145, accuracy: 0.001)
    }

    func testViewsBuildForEmptyAndPopulatedPlaylists() throws {
        _ = ChapterPlaylistView(player: player, playlists: playlists).body
        try makePlaylist([firstMiddle, secondMain])
        _ = ChapterPlaylistView(player: player, playlists: playlists).body
        _ = ChapterPlaylistBanner(player: player, playlists: playlists).body
        XCTAssertTrue(playlists.start(player: player))
        _ = ChapterPlaylistBanner(player: player, playlists: playlists).body
    }
}
