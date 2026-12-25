import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class SavedQueueStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var pan: Float = 0

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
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
final class PlayerViewModelSavedQueuePlaylistTests: XCTestCase {
    private var engine: SavedQueueStubEngine!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var songThree: AudioTrack!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = SavedQueueStubEngine()
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode One", duration: 600, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode Two", duration: 300, kind: .podcast)
        songThree = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Song Three", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: [episodeOne, episodeTwo, songThree])
        model = makeModel(queue: [songThree, episodeOne, episodeTwo])
    }

    private func makeModel(queue: [AudioTrack], current: AudioTrack? = nil) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: queue, currentTrackID: current?.id), engine: engine)
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [episodeOne, episodeTwo, songThree], controller: controller, libraryStore: store)
    }

    func testSavingTheQueueCreatesAPlaylistWithTheQueueOrderAndStoresIt() throws {
        XCTAssertTrue(model.canSaveQueueAsPlaylist)
        XCTAssertEqual(model.suggestedQueuePlaylistName, "Queue")
        let id = try XCTUnwrap(model.saveQueueAsPlaylist(named: "  Queue  "))
        XCTAssertEqual(model.userPlaylist(id: id)?.trackIDs, [songThree.id, episodeOne.id, episodeTwo.id])
        XCTAssertEqual(store.loadUserPlaylists().map(\.name), ["Queue"])
        XCTAssertEqual(model.queuePlaylistStatusText, "Saved the queue as Queue with 3 tracks")
        XCTAssertEqual(model.suggestedQueuePlaylistName, "Queue 2")
    }

    func testSavingTheQueueRejectsEmptyDuplicateAndBlankNames() {
        model.saveQueueAsPlaylist(named: "Queue")
        XCTAssertNil(model.saveQueueAsPlaylist(named: "queue"))
        XCTAssertEqual(model.queuePlaylistStatusText, "A playlist named queue already exists")
        XCTAssertNil(model.saveQueueAsPlaylist(named: "   "))
        XCTAssertEqual(model.queuePlaylistStatusText, "Enter a playlist name")
        let empty = makeModel(queue: [])
        XCTAssertFalse(empty.canSaveQueueAsPlaylist)
        XCTAssertNil(empty.saveQueueAsPlaylist(named: "Queue"))
        XCTAssertEqual(empty.queuePlaylistStatusText, "The queue is empty, so there is nothing to save")
        XCTAssertEqual(model.userPlaylists.count, 1)
    }

    func testLoadingAPlaylistReplacesTheQueueAndKeepsThePlayingTrack() throws {
        let playlist = try XCTUnwrap(model.createUserPlaylist(named: "Evening"))
        model.addTrack(episodeTwo.id, toUserPlaylist: playlist)
        model.addTrack(songThree.id, toUserPlaylist: playlist)
        model = makeModel(queue: [episodeOne, songThree], current: episodeOne)
        let restoredID = try XCTUnwrap(model.userPlaylists.first?.id)
        XCTAssertTrue(model.loadUserPlaylistIntoQueue(restoredID))
        XCTAssertEqual(model.queue.map(\.id), [episodeOne.id, episodeTwo.id, songThree.id])
        XCTAssertEqual(model.currentTrack?.id, episodeOne.id)
        XCTAssertEqual(model.queuePlaylistStatusText, "Loaded Evening into the queue with 2 tracks, keeping the playing track first")
    }

    func testLoadingAPlaylistThatContainsThePlayingTrackKeepsItPlaying() throws {
        let playlist = try XCTUnwrap(model.createUserPlaylist(named: "Evening"))
        model.addTrack(episodeTwo.id, toUserPlaylist: playlist)
        model.addTrack(episodeOne.id, toUserPlaylist: playlist)
        model = makeModel(queue: [episodeOne, songThree], current: episodeOne)
        XCTAssertTrue(model.loadUserPlaylistIntoQueue(playlist))
        XCTAssertEqual(model.queue.map(\.id), [episodeTwo.id, episodeOne.id])
        XCTAssertEqual(model.currentTrack?.id, episodeOne.id)
        XCTAssertEqual(model.queuePlaylistStatusText, "Loaded Evening into the queue with 2 tracks")
    }

    func testUndoLoadRestoresTheQueueFromBeforeLoading() throws {
        let playlist = try XCTUnwrap(model.createUserPlaylist(named: "Evening"))
        model.addTrack(episodeTwo.id, toUserPlaylist: playlist)
        XCTAssertFalse(model.canUndoLoadPlaylistIntoQueue)
        XCTAssertTrue(model.loadUserPlaylistIntoQueue(playlist))
        XCTAssertEqual(model.queue.map(\.id), [episodeTwo.id])
        XCTAssertTrue(model.canUndoLoadPlaylistIntoQueue)
        XCTAssertTrue(model.undoLoadPlaylistIntoQueue())
        XCTAssertEqual(model.queue.map(\.id), [songThree.id, episodeOne.id, episodeTwo.id])
        XCTAssertFalse(model.canUndoLoadPlaylistIntoQueue)
        XCTAssertEqual(model.queuePlaylistStatusText, "Restored the queue from before loading the playlist")
    }

    func testLoadingTheSamePlaylistAgainReportsThatTheQueueAlreadyMatches() throws {
        let playlist = try XCTUnwrap(model.createUserPlaylist(named: "Evening"))
        model.addTrack(episodeTwo.id, toUserPlaylist: playlist)
        XCTAssertTrue(model.loadUserPlaylistIntoQueue(playlist))
        XCTAssertFalse(model.loadUserPlaylistIntoQueue(playlist))
        XCTAssertEqual(model.queuePlaylistStatusText, "The queue already matches Evening")
    }

    func testLoadingAnEmptyOrMissingPlaylistReportsAnError() throws {
        let empty = try XCTUnwrap(model.createUserPlaylist(named: "Empty"))
        XCTAssertFalse(model.canLoadUserPlaylistIntoQueue(empty))
        XCTAssertFalse(model.loadUserPlaylistIntoQueue(empty))
        XCTAssertEqual(model.queuePlaylistStatusText, "Empty is empty, so there is nothing to load")
        XCTAssertFalse(model.loadUserPlaylistIntoQueue(UUID()))
        XCTAssertEqual(model.queuePlaylistStatusText, "That playlist no longer exists")
        XCTAssertEqual(model.queue.count, 3)
    }

    func testAppendingAPlaylistAddsOnlyTracksThatAreNotQueued() throws {
        let playlist = try XCTUnwrap(model.createUserPlaylist(named: "Evening"))
        model.addTrack(episodeOne.id, toUserPlaylist: playlist)
        model = makeModel(queue: [episodeOne])
        let id = try XCTUnwrap(model.userPlaylists.first?.id)
        XCTAssertEqual(model.appendUserPlaylistToQueue(id), 0)
        XCTAssertEqual(model.queuePlaylistStatusText, "Every track in Evening is already in the queue")
        model.addTrack(songThree.id, toUserPlaylist: id)
        XCTAssertEqual(model.appendUserPlaylistToQueue(id), 1)
        XCTAssertEqual(model.queue.map(\.id), [episodeOne.id, songThree.id])
        XCTAssertEqual(model.queuePlaylistStatusText, "Added 1 track from Evening to the end of the queue, 1 already queued")
    }

    func testSavedQueuePlaylistIsStillThereAfterTheModelIsCreatedAgain() throws {
        model.saveQueueAsPlaylist(named: "Queue")
        let restored = makeModel(queue: [])
        let saved = try XCTUnwrap(restored.userPlaylists.first)
        XCTAssertEqual(saved.name, "Queue")
        XCTAssertTrue(restored.loadUserPlaylistIntoQueue(saved.id))
        XCTAssertEqual(restored.queue.map(\.id), [songThree.id, episodeOne.id, episodeTwo.id])
    }

    func testClearingTheQueuePlaylistStatusHidesIt() {
        model.saveQueueAsPlaylist(named: "Queue")
        XCTAssertNotNil(model.queuePlaylistStatusText)
        model.clearQueuePlaylistStatus()
        XCTAssertNil(model.queuePlaylistStatusText)
    }
}
