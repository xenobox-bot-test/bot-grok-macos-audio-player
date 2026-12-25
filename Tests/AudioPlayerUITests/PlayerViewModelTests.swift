import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class StubAudioEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var pan: Float = 0
    var missingURLs: Set<URL> = []

    func load(url: URL) throws {
        if missingURLs.contains(url) {
            isLoaded = false
            throw AudioEngineError.fileNotFound
        }
        isLoaded = true
        isPlaying = false
        duration = 300
        currentTime = 0
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var song: AudioTrack!
    private var episode: AudioTrack!
    private var news: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 300, kind: .music)
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/ep.m4a"), title: "Episode", artist: "Host", duration: 300, kind: .podcast)
        news = AudioTrack(url: URL(fileURLWithPath: "/lib/news.m4a"), title: "News", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [song, episode], currentTrackID: song.id),
            engine: engine
        )
        model = PlayerViewModel(
            library: [song, episode, news],
            controller: controller,
            chapters: [
                Chapter(trackID: song.id, title: "Intro", startTime: 0),
                Chapter(trackID: song.id, title: "Verse", startTime: 60),
                Chapter(trackID: song.id, title: "Outro", startTime: 200),
                Chapter(trackID: episode.id, title: "Episode Start", startTime: 0)
            ]
        )
    }

    func testSidebarSelectionChangesVisibleTracks() {
        XCTAssertEqual(model.visibleTracks.count, 3)
        model.select(section: .podcasts)
        XCTAssertEqual(model.selectedSection, .podcasts)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode", "News"])
        model.select(section: .queue)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song", "Episode"])
    }

    func testSearchFiltersVisibleTracks() {
        model.searchText = "host"
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode"])
        model.searchText = "zzz"
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testAddToLibraryIgnoresDuplicates() {
        model.addToLibrary(song)
        XCTAssertEqual(model.library.count, 3)
        model.addToLibrary(AudioTrack(url: URL(fileURLWithPath: "/lib/new.mp3")))
        XCTAssertEqual(model.library.count, 4)
    }

    func testEnqueueFromLibraryAddsToQueueOnce() {
        XCTAssertTrue(model.enqueueFromLibrary(trackID: news.id))
        XCTAssertFalse(model.enqueueFromLibrary(trackID: news.id))
        XCTAssertFalse(model.enqueueFromLibrary(trackID: UUID()))
        XCTAssertEqual(model.queue.map(\.title), ["Song", "Episode", "News"])
    }

    func testSelectingQueueTrackLoadsItPaused() {
        XCTAssertTrue(model.selectQueueTrack(id: episode.id))
        XCTAssertEqual(model.currentTrack, episode)
        XCTAssertEqual(model.state, .paused)
        XCTAssertFalse(model.selectQueueTrack(id: news.id))
    }

    func testPlayFromLibraryEnqueuesAndStartsPlayback() {
        XCTAssertTrue(model.playFromLibrary(trackID: news.id))
        XCTAssertEqual(model.currentTrack, news)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.queue.count, 3)
    }

    func testPlayFromLibraryWithMissingFileReportsFailure() {
        engine.missingURLs = [news.url]
        XCTAssertFalse(model.playFromLibrary(trackID: news.id))
        XCTAssertEqual(model.state, .failed(.fileNotFound))
        XCTAssertFalse(model.playFromLibrary(trackID: UUID()))
    }

    func testRemovingNonCurrentTrackKeepsPlayback() {
        model.togglePlayPause()
        XCTAssertTrue(model.removeFromQueue(trackID: episode.id))
        XCTAssertEqual(model.queue.map(\.title), ["Song"])
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.removeFromQueue(trackID: UUID()))
    }

    func testRemovingCurrentPlayingTrackContinuesWithNextTrack() {
        model.togglePlayPause()
        XCTAssertTrue(model.removeFromQueue(trackID: song.id))
        XCTAssertEqual(model.currentTrack, episode)
        XCTAssertTrue(model.isPlaying)
    }

    func testRemovingLastCurrentTrackResetsToIdle() {
        model.selectQueueTrack(id: episode.id)
        model.removeFromQueue(trackID: episode.id)
        model.removeFromQueue(trackID: song.id)
        XCTAssertTrue(model.queue.isEmpty)
        XCTAssertEqual(model.state, .idle)
        XCTAssertNil(model.currentTrack)
    }

    func testMoveInQueueReordersTracks() {
        XCTAssertTrue(model.moveInQueue(from: 0, to: 1))
        XCTAssertEqual(model.queue.map(\.title), ["Episode", "Song"])
        XCTAssertFalse(model.moveInQueue(from: 0, to: 5))
    }

    func testMoveFromOffsetsUsesSwiftUIDestinationSemantics() {
        model.enqueue(news)
        XCTAssertTrue(model.moveInQueue(fromOffsets: IndexSet(integer: 0), toOffset: 3))
        XCTAssertEqual(model.queue.map(\.title), ["Episode", "News", "Song"])
        XCTAssertTrue(model.moveInQueue(fromOffsets: IndexSet(integer: 2), toOffset: 0))
        XCTAssertEqual(model.queue.map(\.title), ["Song", "Episode", "News"])
        XCTAssertFalse(model.moveInQueue(fromOffsets: IndexSet([0, 1]), toOffset: 2))
    }

    func testPlaybackControlsAreDelegatedToController() {
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertEqual(model.currentTime, 90)
        XCTAssertTrue(model.skip(by: 15))
        XCTAssertEqual(model.currentTime, 105)
        model.setRate(1.5)
        XCTAssertEqual(model.rate.value, 1.5)
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertEqual(model.state, .paused)
        XCTAssertTrue(model.stop())
        XCTAssertEqual(model.state, .stopped)
        XCTAssertEqual(model.currentTime, 0)
    }

    func testSeekToProgressMapsFractionToDuration() {
        model.selectQueueTrack(id: song.id)
        XCTAssertTrue(model.seek(toProgress: 0.5))
        XCTAssertEqual(model.currentTime, 150)
        XCTAssertEqual(model.progress, 0.5, accuracy: 0.0001)
        model.seek(toProgress: 2)
        XCTAssertEqual(model.currentTime, 300)
        XCTAssertFalse(model.seek(toProgress: .nan))
    }

    func testProgressIsZeroBeforeLoading() {
        XCTAssertEqual(model.progress, 0)
        XCTAssertEqual(model.duration, 0)
    }

    func testNextAndPreviousMoveQueueSelection() {
        model.selectQueueTrack(id: song.id)
        XCTAssertEqual(model.next(), .moved(episode))
        XCTAssertEqual(model.previous(), .moved(song))
        XCTAssertEqual(model.previous(), .reachedBoundary)
    }

    func testActiveChapterFollowsCurrentTime() {
        model.selectQueueTrack(id: song.id)
        XCTAssertEqual(model.currentTrackChapters.map(\.title), ["Intro", "Verse", "Outro"])
        XCTAssertEqual(model.activeChapter?.title, "Intro")
        model.seek(to: 75)
        XCTAssertEqual(model.activeChapter?.title, "Verse")
        model.seek(to: 250)
        XCTAssertEqual(model.activeChapter?.title, "Outro")
    }

    func testJumpToChapterSeeksToItsStart() {
        model.selectQueueTrack(id: song.id)
        let outro = model.currentTrackChapters[2]
        XCTAssertTrue(model.jump(toChapter: outro))
        XCTAssertEqual(model.currentTime, 200)
        let foreign = model.chapters.first { $0.trackID == episode.id }!
        XCTAssertFalse(model.jump(toChapter: foreign))
    }

    func testJumpToNextAndPreviousChapter() {
        model.selectQueueTrack(id: song.id)
        XCTAssertTrue(model.jumpToNextChapter())
        XCTAssertEqual(model.currentTime, 60)
        model.seek(to: 90)
        XCTAssertTrue(model.jumpToPreviousChapter())
        XCTAssertEqual(model.currentTime, 60)
        XCTAssertTrue(model.jumpToPreviousChapter())
        XCTAssertEqual(model.currentTime, 0)
        model.seek(to: 250)
        XCTAssertFalse(model.jumpToNextChapter())
    }

    func testChapterNavigationWithoutLoadedTrackFails() {
        let empty = PlayerViewModel(controller: PlaybackController(engine: engine), chapters: model.chapters)
        XCTAssertFalse(empty.jumpToNextChapter())
        XCTAssertFalse(empty.jumpToPreviousChapter())
        XCTAssertNil(empty.activeChapter)
        XCTAssertTrue(empty.currentTrackChapters.isEmpty)
    }

    func testAddBookmarkAtCurrentTimeAndRejectDuplicate() {
        model.selectQueueTrack(id: song.id)
        model.seek(to: 42)
        let bookmark = model.addBookmarkAtCurrentTime()
        XCTAssertEqual(bookmark?.time, 42)
        XCTAssertEqual(bookmark?.title, "Bookmark 0:42")
        XCTAssertNil(model.addBookmarkAtCurrentTime())
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
    }

    func testAddBookmarkWithoutTrackReturnsNil() {
        let empty = PlayerViewModel(controller: PlaybackController(engine: engine))
        XCTAssertNil(empty.addBookmarkAtCurrentTime())
    }

    func testSelectedButUnloadedTrackCanReceiveBookmarkAtStart() {
        XCTAssertEqual(model.currentTrack, song)
        XCTAssertEqual(model.addBookmarkAtCurrentTime()?.time, 0)
    }

    func testJumpToBookmarkSeeksAndRemoveDeletes() {
        model.selectQueueTrack(id: song.id)
        model.seek(to: 42)
        let bookmark = model.addBookmarkAtCurrentTime(title: "Quote")!
        model.seek(to: 0)
        XCTAssertTrue(model.jump(toBookmark: bookmark))
        XCTAssertEqual(model.currentTime, 42)
        XCTAssertTrue(model.removeBookmark(id: bookmark.id))
        XCTAssertFalse(model.removeBookmark(id: bookmark.id))
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
    }

    func testJumpToBookmarkOfAnotherTrackIsRejected() {
        model.selectQueueTrack(id: episode.id)
        let foreign = Bookmark(trackID: song.id, time: 10)
        XCTAssertFalse(model.jump(toBookmark: foreign))
    }

    func testRevisionIncrementsOnChanges() {
        let before = model.revision
        model.togglePlayPause()
        model.select(section: .music)
        XCTAssertEqual(model.revision, before + 2)
    }

    func testTimeFormatting() {
        XCTAssertEqual(TimeFormatting.clock(0), "0:00")
        XCTAssertEqual(TimeFormatting.clock(65.9), "1:05")
        XCTAssertEqual(TimeFormatting.clock(3725), "1:02:05")
        XCTAssertEqual(TimeFormatting.clock(.nan), "0:00")
        XCTAssertEqual(TimeFormatting.rateLabel(PlaybackRate(1)), "1.0x")
        XCTAssertEqual(TimeFormatting.rateLabel(PlaybackRate(1.25)), "1.25x")
        XCTAssertEqual(TimeFormatting.rateLabel(PlaybackRate(5)), "2.0x")
    }
}
