import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class PlaylistOrganizerStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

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
final class PlayerViewModelPlaylistOrganizerTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var songThree: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode One", album: "Daily Show", duration: 600, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode Two", album: "Daily Show", duration: 300, kind: .podcast)
        songThree = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Song Three", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: [episodeOne, episodeTwo, songThree])
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: PlaylistOrganizerStubEngine())
        controller.analyzesSilenceOnLoad = false
        model = PlayerViewModel(library: [episodeOne, episodeTwo, songThree], controller: controller, libraryStore: store)
    }

    private func makePlaylist(named name: String, tracks: [AudioTrack]) -> UUID {
        let id = model.createUserPlaylist(named: name)!
        for track in tracks {
            model.addTrack(track.id, toUserPlaylist: id)
        }
        return id
    }

    func testDuplicatingAPlaylistCopiesItsTracksInOrderNextToTheOriginal() throws {
        let morning = makePlaylist(named: "Morning", tracks: [songThree, episodeOne])
        makePlaylist(named: "Evening", tracks: [episodeTwo])
        let copyID = try XCTUnwrap(model.duplicateUserPlaylist(morning))
        XCTAssertEqual(model.userPlaylists.map(\.name), ["Morning", "Morning Copy", "Evening"])
        XCTAssertEqual(model.userPlaylist(id: copyID)?.trackIDs, [songThree.id, episodeOne.id])
        XCTAssertNotEqual(copyID, morning)
        XCTAssertEqual(model.selectedPlaylistID, copyID)
        XCTAssertEqual(model.playlistTransferStatusText, "Duplicated Morning as Morning Copy with 2 tracks")
        XCTAssertEqual(store.loadUserPlaylists().map(\.name), ["Morning", "Morning Copy", "Evening"])
    }

    func testDuplicatingAgainUsesTheNextFreeCopyNumber() throws {
        let morning = makePlaylist(named: "Morning", tracks: [episodeOne])
        model.duplicateUserPlaylist(morning)
        let secondCopy = try XCTUnwrap(model.duplicateUserPlaylist(morning))
        XCTAssertEqual(model.userPlaylist(id: secondCopy)?.name, "Morning Copy 2")
        XCTAssertEqual(model.duplicateUserPlaylistName(for: morning), "Morning Copy 3")
    }

    func testEditingTheCopyLeavesTheOriginalUnchanged() throws {
        let morning = makePlaylist(named: "Morning", tracks: [episodeOne, episodeTwo])
        let copyID = try XCTUnwrap(model.duplicateUserPlaylist(morning))
        model.removeTrack(episodeOne.id, fromUserPlaylist: copyID)
        XCTAssertEqual(model.userPlaylist(id: morning)?.trackIDs, [episodeOne.id, episodeTwo.id])
        XCTAssertEqual(model.userPlaylist(id: copyID)?.trackIDs, [episodeTwo.id])
    }

    func testDuplicatingAMissingPlaylistReportsThatItNoLongerExists() {
        XCTAssertNil(model.duplicateUserPlaylist(UUID()))
        XCTAssertTrue(model.userPlaylists.isEmpty)
        XCTAssertEqual(model.playlistTransferStatusText, "That playlist no longer exists")
        XCTAssertNil(model.duplicateUserPlaylistName(for: UUID()))
    }

    func testMergingAddsOnlyMissingTracksAndKeepsTheSourcePlaylist() throws {
        let source = makePlaylist(named: "Commute", tracks: [episodeTwo, songThree])
        let destination = makePlaylist(named: "Morning", tracks: [episodeOne, episodeTwo])
        XCTAssertEqual(model.mergeUserPlaylist(source, into: destination), 1)
        XCTAssertEqual(model.userPlaylist(id: destination)?.trackIDs, [episodeOne.id, episodeTwo.id, songThree.id])
        XCTAssertEqual(model.userPlaylist(id: source)?.trackIDs, [episodeTwo.id, songThree.id])
        XCTAssertEqual(model.selectedPlaylistID, destination)
        XCTAssertEqual(model.playlistTransferStatusText, "Merged 1 track from Commute into Morning, 1 already there")
        XCTAssertEqual(store.loadUserPlaylists().first { $0.id == destination }?.trackIDs, [episodeOne.id, episodeTwo.id, songThree.id])
    }

    func testMergingWhenEveryTrackIsAlreadyThereChangesNothing() {
        let source = makePlaylist(named: "Commute", tracks: [episodeOne])
        let destination = makePlaylist(named: "Morning", tracks: [episodeOne, episodeTwo])
        model.selectUserPlaylist(id: source)
        XCTAssertEqual(model.mergeUserPlaylist(source, into: destination), 0)
        XCTAssertEqual(model.userPlaylist(id: destination)?.trackIDs, [episodeOne.id, episodeTwo.id])
        XCTAssertEqual(model.selectedPlaylistID, source)
        XCTAssertEqual(model.playlistTransferStatusText, "Nothing merged, every track in Commute is already in Morning")
    }

    func testMergingAPlaylistIntoItselfIsRejected() {
        let morning = makePlaylist(named: "Morning", tracks: [episodeOne])
        XCTAssertNil(model.mergeUserPlaylist(morning, into: morning))
        XCTAssertEqual(model.userPlaylist(id: morning)?.trackIDs, [episodeOne.id])
        XCTAssertEqual(model.playlistTransferStatusText, "A playlist cannot be merged into itself")
        XCTAssertFalse(model.canMergeUserPlaylist(morning, into: morning))
    }

    func testMergingAnEmptyPlaylistIsRejected() {
        let empty = makePlaylist(named: "Empty", tracks: [])
        let morning = makePlaylist(named: "Morning", tracks: [episodeOne])
        XCTAssertNil(model.mergeUserPlaylist(empty, into: morning))
        XCTAssertEqual(model.playlistTransferStatusText, "Empty is empty, so there is nothing to merge")
        XCTAssertFalse(model.canMergeUserPlaylistIntoAnyOther(empty))
    }

    func testMergingWithAMissingPlaylistReportsThatItNoLongerExists() {
        let morning = makePlaylist(named: "Morning", tracks: [episodeOne])
        XCTAssertNil(model.mergeUserPlaylist(morning, into: UUID()))
        XCTAssertEqual(model.playlistTransferStatusText, "That playlist no longer exists")
        XCTAssertNil(model.mergeUserPlaylist(UUID(), into: morning))
    }

    func testMergeTargetsExcludeTheSourceAndMergingNeedsAnotherPlaylist() {
        let morning = makePlaylist(named: "Morning", tracks: [episodeOne])
        XCTAssertTrue(model.userPlaylistMergeTargets(for: morning).isEmpty)
        XCTAssertFalse(model.canMergeUserPlaylistIntoAnyOther(morning))
        let evening = makePlaylist(named: "Evening", tracks: [])
        XCTAssertEqual(model.userPlaylistMergeTargets(for: morning).map(\.id), [evening])
        XCTAssertTrue(model.canMergeUserPlaylistIntoAnyOther(morning))
        XCTAssertTrue(model.canMergeUserPlaylist(morning, into: evening))
    }

    func testMergedPlaylistKeepsWorkingAfterTheModelIsCreatedAgain() {
        let source = makePlaylist(named: "Commute", tracks: [songThree])
        let destination = makePlaylist(named: "Morning", tracks: [episodeOne])
        model.duplicateUserPlaylist(source)
        model.mergeUserPlaylist(source, into: destination)
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: PlaylistOrganizerStubEngine())
        controller.analyzesSilenceOnLoad = false
        let restored = PlayerViewModel(library: [episodeOne, episodeTwo, songThree], controller: controller, libraryStore: store)
        XCTAssertEqual(restored.userPlaylists.map(\.name), ["Commute", "Commute Copy", "Morning"])
        XCTAssertEqual(restored.userPlaylists.first { $0.name == "Morning" }?.trackIDs, [episodeOne.id, songThree.id])
    }
}
