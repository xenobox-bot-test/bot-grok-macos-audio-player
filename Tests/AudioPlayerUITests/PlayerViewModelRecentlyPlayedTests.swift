import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class HistoryStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var failingURLs: Set<URL> = []

    func load(url: URL) throws {
        if failingURLs.contains(url) {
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
final class PlayerViewModelRecentlyPlayedTests: XCTestCase {
    private var engine: HistoryStubEngine!
    private var store: InMemoryLibraryStore!
    private var song: AudioTrack!
    private var episode: AudioTrack!
    private var news: AudioTrack!
    private var model: PlayerViewModel!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        engine = HistoryStubEngine()
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 300, kind: .music)
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/ep.m4a"), title: "Episode", artist: "Host", duration: 300, kind: .podcast)
        news = AudioTrack(url: URL(fileURLWithPath: "/lib/news.m4a"), title: "News", duration: 300, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [song, episode, news])
        model = makeModel()
    }

    private func makeModel(store: InMemoryLibraryStore? = nil) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [song, episode, news], currentTrackID: song.id),
            engine: engine
        )
        let model = PlayerViewModel(library: [song, episode, news], controller: controller, libraryStore: store ?? self.store)
        model.currentDate = { [unowned self] in self.clock }
        return model
    }

    private func advance(_ seconds: TimeInterval) {
        clock = clock.addingTimeInterval(seconds)
    }

    func testPlayingFromLibraryAddsTrackToRecentlyPlayed() {
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        model.select(section: .recentlyPlayed)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode"])
        XCTAssertEqual(model.playCount(for: episode.id), 1)
        XCTAssertEqual(model.recentlyPlayedSectionTitle, "Recently Played (1)")
    }

    func testRecentlyPlayedListsMostRecentTrackFirst() {
        model.playFromLibrary(trackID: song.id)
        advance(60)
        model.playFromLibrary(trackID: news.id)
        advance(60)
        model.playFromLibrary(trackID: episode.id)
        model.select(section: .recentlyPlayed)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode", "News", "Song"])
    }

    func testReplayingTrackMovesItToFrontAndIncrementsPlayCount() {
        model.playFromLibrary(trackID: song.id)
        advance(30)
        model.playFromLibrary(trackID: episode.id)
        advance(30)
        model.playFromLibrary(trackID: song.id)
        XCTAssertEqual(model.recentlyPlayedTracks.map(\.title), ["Song", "Episode"])
        XCTAssertEqual(model.playCount(for: song.id), 2)
    }

    func testPlayButtonRecordsLoadedTrackOnce() {
        model.selectQueueTrack(id: news.id)
        XCTAssertTrue(model.recentlyPlayedTracks.isEmpty)
        model.togglePlayPause()
        XCTAssertEqual(model.recentlyPlayedTracks.map(\.title), ["News"])
        model.togglePlayPause()
        model.togglePlayPause()
        XCTAssertEqual(model.playCount(for: news.id), 1)
    }

    func testNextAndPreviousRecordTracksOnlyWhilePlaying() {
        model.playFromLibrary(trackID: song.id)
        advance(10)
        model.next()
        XCTAssertEqual(model.recentlyPlayedTracks.map(\.title), ["Episode", "Song"])
        model.togglePlayPause()
        advance(10)
        model.next()
        XCTAssertEqual(model.recentlyPlayedTracks.map(\.title), ["Episode", "Song"])
        model.togglePlayPause()
        XCTAssertEqual(model.recentlyPlayedTracks.map(\.title), ["News", "Episode", "Song"])
        advance(10)
        model.previous()
        XCTAssertEqual(model.recentlyPlayedTracks.map(\.title), ["Episode", "News", "Song"])
    }

    func testStopThenPlayAgainCountsAsNewPlay() {
        model.playFromLibrary(trackID: song.id)
        model.stop()
        advance(5)
        model.togglePlayPause()
        XCTAssertEqual(model.playCount(for: song.id), 2)
    }

    func testFailedPlayIsNotRecorded() {
        engine.failingURLs = [news.url]
        XCTAssertFalse(model.playFromLibrary(trackID: news.id))
        XCTAssertFalse(model.isInListeningHistory(news.id))
    }

    func testListeningDetailShowsPlayCountAndRelativeTimeOnlyInRecentlyPlayed() {
        model.playFromLibrary(trackID: song.id)
        advance(120)
        XCTAssertNil(model.listeningDetailText(for: song.id))
        model.select(section: .recentlyPlayed)
        XCTAssertEqual(model.listeningDetailText(for: song.id), "1 play, 2 min ago")
        XCTAssertNil(model.listeningDetailText(for: episode.id))
    }

    func testSearchFiltersRecentlyPlayedAndKeepsOrder() {
        model.playFromLibrary(trackID: song.id)
        advance(10)
        model.playFromLibrary(trackID: episode.id)
        advance(10)
        model.playFromLibrary(trackID: news.id)
        model.select(section: .recentlyPlayed)
        model.searchText = "e"
        XCTAssertEqual(model.visibleTracks.map(\.title), ["News", "Episode"])
        model.searchText = "zzz"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "No matches")
    }

    func testEmptyRecentlyPlayedSectionShowsNothingPlayedYet() {
        model.select(section: .recentlyPlayed)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "Nothing played yet")
        XCTAssertEqual(model.recentlyPlayedSectionTitle, "Recently Played")
        XCTAssertFalse(model.canClearListeningHistory)
        XCTAssertNil(model.mostRecentlyPlayedTrack)
    }

    func testRemoveFromListeningHistoryRemovesOnlyThatTrack() {
        model.playFromLibrary(trackID: song.id)
        advance(10)
        model.playFromLibrary(trackID: episode.id)
        XCTAssertTrue(model.removeFromListeningHistory(trackID: song.id))
        XCTAssertFalse(model.removeFromListeningHistory(trackID: song.id))
        XCTAssertEqual(model.recentlyPlayedTracks.map(\.title), ["Episode"])
        XCTAssertEqual(store.loadListeningHistory().map(\.trackID), [episode.id])
        XCTAssertTrue(model.library.contains(song))
    }

    func testClearListeningHistoryRemovesEveryEntryAndPersists() {
        model.playFromLibrary(trackID: song.id)
        model.playFromLibrary(trackID: episode.id)
        XCTAssertTrue(model.canClearListeningHistory)
        XCTAssertEqual(model.clearListeningHistory(), 2)
        XCTAssertEqual(model.clearListeningHistory(), 0)
        XCTAssertTrue(model.listeningHistory.isEmpty)
        XCTAssertEqual(store.loadListeningHistory(), [])
    }

    func testPlayLatestStartsMostRecentlyPlayedTrack() {
        XCTAssertFalse(model.playMostRecentlyPlayedTrack())
        model.playFromLibrary(trackID: news.id)
        advance(10)
        model.playFromLibrary(trackID: episode.id)
        model.stop()
        XCTAssertTrue(model.playMostRecentlyPlayedTrack())
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertEqual(model.playCount(for: episode.id), 2)
    }

    func testHistoryPersistsAcrossModelInstances() {
        model.playFromLibrary(trackID: episode.id)
        advance(10)
        model.playFromLibrary(trackID: song.id)
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.recentlyPlayedTracks.map(\.title), ["Song", "Episode"])
        XCTAssertEqual(reloaded.playCount(for: episode.id), 1)
    }

    func testRemovingTrackFromLibraryAndQueueDropsItFromHistory() {
        model.playFromLibrary(trackID: news.id)
        advance(10)
        model.playFromLibrary(trackID: song.id)
        XCTAssertTrue(model.removeFromLibrary(trackID: news.id))
        model.removeFromQueue(trackID: news.id)
        XCTAssertFalse(model.isInListeningHistory(news.id))
        XCTAssertEqual(store.loadListeningHistory().map(\.trackID), [song.id])
    }

    func testReloadLibraryFromStoreReloadsListeningHistory() {
        model.playFromLibrary(trackID: song.id)
        store.saveListeningHistory(ListeningHistory.recordingPlay(of: news.id, at: clock.addingTimeInterval(50), in: store.loadListeningHistory()))
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertEqual(model.recentlyPlayedTracks.map(\.title), ["News", "Song"])
    }
}

@MainActor
final class PlayerViewModelRecentlyPlayedFinishTests: XCTestCase {
    private var engine: HistoryStubEngine!
    private var song: AudioTrack!
    private var episode: AudioTrack!
    private var model: PlayerViewModel!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        engine = HistoryStubEngine()
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 300, kind: .music)
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/ep.m4a"), title: "Episode", duration: 300, kind: .podcast)
        let store = InMemoryLibraryStore(tracks: [song, episode])
        let controller = PlaybackController(
            playlist: Playlist(tracks: [song, episode], currentTrackID: song.id),
            engine: engine
        )
        model = PlayerViewModel(library: [song, episode], controller: controller, libraryStore: store)
        model.currentDate = { [unowned self] in self.clock }
    }

    func testPlayingAgainAfterTrackFinishesCountsAsNewPlay() {
        XCTAssertTrue(model.playFromLibrary(trackID: song.id))
        XCTAssertEqual(model.playCount(for: song.id), 1)
        model.controller.trackDidFinish()
        XCTAssertFalse(model.isPlaying)
        clock = clock.addingTimeInterval(30)
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.playCount(for: song.id), 2)
        XCTAssertEqual(model.listeningHistoryEntry(for: song.id)?.lastPlayedAt, clock)
    }

    func testFinishedTrackMovesBehindTrackPlayedAfterwardsWhenReplayed() {
        model.playFromLibrary(trackID: song.id)
        model.controller.trackDidFinish()
        clock = clock.addingTimeInterval(10)
        model.playFromLibrary(trackID: episode.id)
        model.controller.trackDidFinish()
        clock = clock.addingTimeInterval(10)
        model.playFromLibrary(trackID: song.id)
        model.controller.trackDidFinish()
        clock = clock.addingTimeInterval(10)
        model.togglePlayPause()
        XCTAssertEqual(model.recentlyPlayedTracks.map(\.title), ["Song", "Episode"])
        XCTAssertEqual(model.playCount(for: song.id), 3)
    }

    func testPlayingFromLibraryAfterFinishCountsOnlyOnce() {
        model.playFromLibrary(trackID: song.id)
        model.controller.trackDidFinish()
        clock = clock.addingTimeInterval(20)
        XCTAssertTrue(model.playFromLibrary(trackID: song.id))
        XCTAssertEqual(model.playCount(for: song.id), 2)
    }

    func testPauseAndResumeAfterFinishReplayStillDoesNotDoubleCount() {
        model.playFromLibrary(trackID: song.id)
        model.controller.trackDidFinish()
        model.togglePlayPause()
        model.togglePlayPause()
        model.togglePlayPause()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.playCount(for: song.id), 2)
    }

    func testStopAfterFinishThenPlayCountsOneAdditionalPlay() {
        model.playFromLibrary(trackID: song.id)
        model.controller.trackDidFinish()
        model.stop()
        model.togglePlayPause()
        XCTAssertEqual(model.playCount(for: song.id), 2)
    }

    func testNextTrackStartedAfterFinishIsRecordedOnce() {
        model.playFromLibrary(trackID: song.id)
        model.controller.trackDidFinish()
        model.next()
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertFalse(model.isInListeningHistory(episode.id))
        model.togglePlayPause()
        XCTAssertEqual(model.playCount(for: episode.id), 1)
        XCTAssertEqual(model.playCount(for: song.id), 1)
    }
}
