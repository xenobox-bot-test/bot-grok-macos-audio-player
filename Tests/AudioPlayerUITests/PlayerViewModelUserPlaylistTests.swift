import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class UserPlaylistStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = 600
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
final class PlayerViewModelUserPlaylistTests: XCTestCase {
    private var engine: UserPlaylistStubEngine!
    private var store: InMemoryLibraryStore!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var songThree: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = UserPlaylistStubEngine()
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode One", album: "Daily Show", duration: 600, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode Two", album: "Daily Show", duration: 300, kind: .podcast)
        songThree = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Song Three", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: allTracks)
        model = makeModel(queue: [])
    }

    private var allTracks: [AudioTrack] {
        [episodeOne, episodeTwo, songThree]
    }

    private func makeModel(queue: [AudioTrack]) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: queue), engine: engine)
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store)
    }

    func testCreatingPlaylistNormalizesNameAndPersistsIt() throws {
        let id = try XCTUnwrap(model.createUserPlaylist(named: "  Morning   Commute "))
        XCTAssertEqual(model.userPlaylists.map(\.name), ["Morning Commute"])
        XCTAssertEqual(store.loadUserPlaylists().map(\.id), [id])
    }

    func testCreatingPlaylistRejectsBlankAndDuplicateNamesIgnoringCase() {
        XCTAssertNotNil(model.createUserPlaylist(named: "Commute"))
        XCTAssertNil(model.createUserPlaylist(named: "   "))
        XCTAssertNil(model.createUserPlaylist(named: "COMMUTE"))
        XCTAssertEqual(model.userPlaylists.count, 1)
        XCTAssertFalse(model.canUseUserPlaylistName("commute"))
        XCTAssertTrue(model.canUseUserPlaylistName("Weekend"))
    }

    func testCreatingPlaylistWithTrackAddsThatTrack() throws {
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Focus", adding: episodeTwo.id))
        XCTAssertEqual(model.userPlaylist(id: id)?.trackIDs, [episodeTwo.id])
        XCTAssertNil(model.createUserPlaylist(named: "Ghost", adding: UUID()))
        XCTAssertEqual(model.userPlaylists.count, 1)
    }

    func testRenamingPlaylistRejectsAnotherPlaylistsNameButAllowsOwnCaseChange() throws {
        let commute = try XCTUnwrap(model.createUserPlaylist(named: "Commute"))
        _ = model.createUserPlaylist(named: "Weekend")
        XCTAssertFalse(model.renameUserPlaylist(id: commute, to: "weekend"))
        XCTAssertTrue(model.renameUserPlaylist(id: commute, to: "COMMUTE"))
        XCTAssertEqual(model.userPlaylist(id: commute)?.name, "COMMUTE")
        XCTAssertEqual(store.loadUserPlaylists().episodeOne?.name, "COMMUTE")
    }

    func testAddingTracksKeepsInsertionOrderAndIgnoresDuplicatesAndUnknownTracks() throws {
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Mix"))
        XCTAssertTrue(model.addTrack(songThree.id, toUserPlaylist: id))
        XCTAssertTrue(model.addTrack(episodeOne.id, toUserPlaylist: id))
        XCTAssertFalse(model.addTrack(songThree.id, toUserPlaylist: id))
        XCTAssertFalse(model.addTrack(UUID(), toUserPlaylist: id))
        XCTAssertEqual(model.userPlaylist(id: id)?.trackIDs, [songThree.id, episodeOne.id])
        XCTAssertTrue(model.userPlaylistContains(trackID: songThree.id, playlistID: id))
        XCTAssertEqual(store.loadUserPlaylists().episodeOne?.trackIDs, [songThree.id, episodeOne.id])
    }

    func testMovingTracksChangesPlaylistOrderAndStopsAtEdges() throws {
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Mix"))
        for track in allTracks {
            model.addTrack(track.id, toUserPlaylist: id)
        }
        XCTAssertFalse(model.canMoveTrack(episodeOne.id, inUserPlaylist: id, direction: .up))
        XCTAssertTrue(model.moveTrack(songThree.id, inUserPlaylist: id, direction: .up))
        XCTAssertEqual(model.userPlaylist(id: id)?.trackIDs, [episodeOne.id, songThree.id, episodeTwo.id])
        XCTAssertTrue(model.moveTrack(episodeOne.id, inUserPlaylist: id, direction: .down))
        XCTAssertEqual(model.userPlaylist(id: id)?.trackIDs, [songThree.id, episodeOne.id, episodeTwo.id])
        XCTAssertFalse(model.moveTrack(episodeTwo.id, inUserPlaylist: id, direction: .down))
        XCTAssertEqual(store.loadUserPlaylists().episodeOne?.trackIDs, [songThree.id, episodeOne.id, episodeTwo.id])
    }

    func testRemovingTrackFromPlaylistKeepsItInLibrary() throws {
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Mix", adding: episodeOne.id))
        XCTAssertTrue(model.removeTrack(episodeOne.id, fromUserPlaylist: id))
        XCTAssertFalse(model.removeTrack(episodeOne.id, fromUserPlaylist: id))
        XCTAssertEqual(model.userPlaylist(id: id)?.trackIDs, [])
        XCTAssertTrue(model.library.contains { $0.id == episodeOne.id })
    }

    func testSelectingPlaylistShowsItsTracksInPlaylistOrderAndAppliesSearch() throws {
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Mix"))
        model.addTrack(songThree.id, toUserPlaylist: id)
        model.addTrack(episodeOne.id, toUserPlaylist: id)
        XCTAssertTrue(model.selectUserPlaylist(id: id))
        XCTAssertEqual(model.visibleTracks.map(\.id), [songThree.id, episodeOne.id])
        XCTAssertEqual(model.trackListNavigationTitle, "Mix")
        XCTAssertEqual(model.userPlaylistSidebarTitle(try XCTUnwrap(model.userPlaylist(id: id))), "Mix (2)")
        model.searchText = "episode"
        XCTAssertEqual(model.visibleTracks.map(\.id), [episodeOne.id])
        model.searchText = ""
        model.select(section: .allTracks)
        XCTAssertNil(model.selectedPlaylistID)
        XCTAssertEqual(model.visibleTracks.map(\.id), allTracks.map(\.id))
        XCTAssertEqual(model.trackListNavigationTitle, "All Tracks")
    }

    func testEmptySelectedPlaylistShowsEmptyPlaylistMessage() throws {
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Empty"))
        model.selectUserPlaylist(id: id)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "This playlist is empty")
        XCTAssertFalse(model.selectUserPlaylist(id: UUID()))
    }

    func testPlayingPlaylistStartsFirstTrackAndQueuesTheRestInOrder() throws {
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Mix"))
        model.addTrack(episodeTwo.id, toUserPlaylist: id)
        model.addTrack(songThree.id, toUserPlaylist: id)
        XCTAssertTrue(model.playUserPlaylist(id))
        XCTAssertEqual(model.currentTrack?.id, episodeTwo.id)
        XCTAssertTrue(model.controller.isPlaying)
        XCTAssertEqual(model.queue.map(\.id), [episodeTwo.id, songThree.id])
    }

    func testAddingPlaylistToQueueSkipsTracksAlreadyQueued() throws {
        model = makeModel(queue: [songThree])
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Mix"))
        for track in [episodeOne, songThree, episodeTwo] {
            model.addTrack(track.id, toUserPlaylist: id)
        }
        XCTAssertEqual(model.addUserPlaylistToQueue(id), 2)
        XCTAssertEqual(model.queue.map(\.id), [songThree.id, episodeOne.id, episodeTwo.id])
        XCTAssertFalse(model.controller.isPlaying)
    }

    func testRemovingTrackFromLibraryAndQueueDropsItFromPlaylists() throws {
        model = makeModel(queue: [episodeOne, episodeTwo])
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Mix"))
        model.addTrack(episodeOne.id, toUserPlaylist: id)
        model.addTrack(episodeTwo.id, toUserPlaylist: id)
        XCTAssertTrue(model.removeFromLibrary(trackID: episodeOne.id))
        XCTAssertEqual(model.userPlaylist(id: id)?.trackIDs, [episodeOne.id, episodeTwo.id])
        XCTAssertTrue(model.removeFromQueue(trackID: episodeOne.id))
        XCTAssertEqual(model.userPlaylist(id: id)?.trackIDs, [episodeTwo.id])
        XCTAssertEqual(store.loadUserPlaylists().episodeOne?.trackIDs, [episodeTwo.id])
    }

    func testDeletingSelectedPlaylistReturnsToLibrarySectionAndPersists() throws {
        let id = try XCTUnwrap(model.createUserPlaylist(named: "Mix", adding: episodeOne.id))
        model.selectUserPlaylist(id: id)
        XCTAssertTrue(model.deleteUserPlaylist(id: id))
        XCTAssertNil(model.selectedPlaylistID)
        XCTAssertTrue(model.userPlaylists.isEmpty)
        XCTAssertEqual(store.loadUserPlaylists(), [])
        XCTAssertFalse(model.deleteUserPlaylist(id: id))
    }

    func testPlaylistsReloadFromStoreWhenLibraryIsReloaded() throws {
        let playlist = UserPlaylist(name: "Saved", trackIDs: [episodeTwo.id])
        store.saveUserPlaylists([playlist])
        XCTAssertTrue(model.userPlaylists.isEmpty)
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertEqual(model.userPlaylists, [playlist])
        model.selectUserPlaylist(id: playlist.id)
        XCTAssertEqual(model.visibleTracks.map(\.id), [episodeTwo.id])
    }
}
