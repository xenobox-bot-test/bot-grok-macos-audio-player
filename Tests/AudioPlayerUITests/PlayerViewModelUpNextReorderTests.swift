import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class UpNextReorderStubEngine: AudioEngine {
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
final class PlayerViewModelUpNextReorderTests: XCTestCase {
    private var tracks: [AudioTrack] = []
    private var model: PlayerViewModel!

    override func setUp() async throws {
        tracks = ["a", "b", "c", "d", "e"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).m4a"), title: $0.uppercased(), album: "Daily Tech", duration: 600, kind: .podcast) }
        model = makeModel(currentIndex: 1)
    }

    private func makeModel(currentIndex: Int?) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: currentIndex.map { tracks[$0].id }),
            engine: UpNextReorderStubEngine()
        )
        return PlayerViewModel(library: tracks, controller: controller)
    }

    private func queueTitles() -> [String] {
        model.queue.map(\.title)
    }

    private func upNextTitles() -> [String] {
        model.upNextTracks.map(\.title)
    }

    func testMoveUpSwapsUpcomingTrackWithTheOneBeforeIt() {
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[3].id, .up))
        XCTAssertEqual(queueTitles(), ["A", "B", "D", "C", "E"])
        XCTAssertEqual(upNextTitles(), ["D", "C", "E"])
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
    }

    func testMoveDownSwapsUpcomingTrackWithTheOneAfterIt() {
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[2].id, .down))
        XCTAssertEqual(upNextTitles(), ["D", "C", "E"])
    }

    func testMoveToTopMakesUpcomingTrackPlayNext() {
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[4].id, .top))
        XCTAssertEqual(queueTitles(), ["A", "B", "E", "C", "D"])
        XCTAssertEqual(upNextTitles().first, "E")
    }

    func testReorderKeepsAlreadyPlayedTracksInPlace() {
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[4].id, .up))
        XCTAssertEqual(Array(queueTitles().prefix(2)), ["A", "B"])
        XCTAssertEqual(upNextTitles(), ["C", "E", "D"])
    }

    func testCurrentAndAlreadyPlayedTracksCannotBeMovedInUpNext() {
        XCTAssertFalse(model.moveInUpNext(trackID: tracks[1].id, .top))
        XCTAssertFalse(model.moveInUpNext(trackID: tracks[0].id, .down))
        XCTAssertFalse(model.canMoveInUpNext(trackID: tracks[1].id, .down))
        XCTAssertNil(model.upNextPosition(of: tracks[0].id))
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D", "E"])
        XCTAssertFalse(model.canUndoUpNextMove)
    }

    func testFirstUpcomingTrackCannotMoveUpOrToTop() {
        XCTAssertFalse(model.canMoveInUpNext(trackID: tracks[2].id, .up))
        XCTAssertFalse(model.canMoveInUpNext(trackID: tracks[2].id, .top))
        XCTAssertTrue(model.canMoveInUpNext(trackID: tracks[2].id, .down))
        XCTAssertFalse(model.moveInUpNext(trackID: tracks[2].id, .up))
    }

    func testLastUpcomingTrackCannotMoveDown() {
        XCTAssertFalse(model.canMoveInUpNext(trackID: tracks[4].id, .down))
        XCTAssertFalse(model.moveInUpNext(trackID: tracks[4].id, .down))
        XCTAssertTrue(model.canMoveInUpNext(trackID: tracks[4].id, .up))
    }

    func testUnknownTrackCannotBeMoved() {
        XCTAssertFalse(model.moveInUpNext(trackID: UUID(), .top))
        XCTAssertFalse(model.canUndoUpNextMove)
    }

    func testWholeQueueIsUpNextWhenNothingIsLoaded() {
        model = makeModel(currentIndex: nil)
        XCTAssertEqual(upNextTitles(), ["A", "B", "C", "D", "E"])
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[0].id, .down))
        XCTAssertEqual(queueTitles(), ["B", "A", "C", "D", "E"])
        XCTAssertNil(model.currentTrack)
    }

    func testUpNextPositionTextShowsPlaybackPosition() {
        XCTAssertEqual(model.upNextPositionText(for: tracks[2].id), "Up Next 1 of 3")
        XCTAssertEqual(model.upNextPositionText(for: tracks[4].id), "Up Next 3 of 3")
        XCTAssertNil(model.upNextPositionText(for: tracks[1].id))
        model.moveInUpNext(trackID: tracks[4].id, .top)
        XCTAssertEqual(model.upNextPositionText(for: tracks[4].id), "Up Next 1 of 3")
    }

    func testNextTrackFollowsReorderedUpNext() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[1].id))
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[4].id, .top))
        model.next()
        XCTAssertEqual(model.currentTrack?.id, tracks[4].id)
    }

    func testReorderDoesNotInterruptPlayback() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[1].id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[3].id, .top))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
    }

    func testUndoMoveRestoresPreviousUpNextOrder() {
        XCTAssertFalse(model.canUndoUpNextMove)
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[4].id, .top))
        XCTAssertTrue(model.canUndoUpNextMove)
        XCTAssertTrue(model.undoUpNextMove())
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D", "E"])
        XCTAssertFalse(model.canUndoUpNextMove)
        XCTAssertFalse(model.undoUpNextMove())
    }

    func testUndoMoveRestoresOrderBeforeTheLatestMoveOnly() {
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[4].id, .top))
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[4].id, .down))
        XCTAssertEqual(upNextTitles(), ["C", "E", "D"])
        XCTAssertTrue(model.undoUpNextMove())
        XCTAssertEqual(upNextTitles(), ["E", "C", "D"])
    }

    func testUndoMoveIsUnavailableAfterQueueChangesAgain() {
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[4].id, .top))
        XCTAssertTrue(model.playLastFromLibrary(trackID: tracks[0].id))
        XCTAssertFalse(model.canUndoUpNextMove)
    }

    func testUndoMoveIsUnavailableAfterCurrentTrackChanges() {
        XCTAssertTrue(model.moveInUpNext(trackID: tracks[4].id, .top))
        XCTAssertTrue(model.selectQueueTrack(id: tracks[4].id))
        XCTAssertFalse(model.canUndoUpNextMove)
    }

    func testShuffleReorderChangesPlaybackOrderWithoutChangingQueueRows() {
        model.toggleShuffle()
        let before = upNextTitles()
        XCTAssertEqual(before.count, 3)
        guard let last = model.upNextTracks.last else { return XCTFail("missing upcoming track") }
        XCTAssertTrue(model.moveInUpNext(trackID: last.id, .top))
        XCTAssertEqual(upNextTitles(), [last.title] + before.dropLast())
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D", "E"])
        XCTAssertEqual(model.upNextPositionText(for: last.id), "Up Next 1 of 3")
    }

    func testShuffleUndoMoveRestoresShuffledPlaybackOrder() {
        model.toggleShuffle()
        let before = upNextTitles()
        guard let last = model.upNextTracks.last else { return XCTFail("missing upcoming track") }
        XCTAssertTrue(model.moveInUpNext(trackID: last.id, .up))
        XCTAssertNotEqual(upNextTitles(), before)
        XCTAssertTrue(model.undoUpNextMove())
        XCTAssertEqual(upNextTitles(), before)
    }

    func testShuffleNextFollowsReorderedUpNext() {
        model.toggleShuffle()
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[1].id))
        guard let last = model.upNextTracks.last else { return XCTFail("missing upcoming track") }
        XCTAssertTrue(model.moveInUpNext(trackID: last.id, .top))
        model.next()
        XCTAssertEqual(model.currentTrack?.id, last.id)
    }
}

final class UpNextReorderCoreTests: XCTestCase {
    private let ids = (0..<5).map { _ in UUID() }

    func testPlaylistReorderUpcomingKeepsPlayedPrefixAndCurrentTrack() {
        var playlist = Playlist(tracks: ids.map { AudioTrack(id: $0, url: URL(fileURLWithPath: "/lib/\($0).m4a")) }, currentTrackID: ids[1])
        XCTAssertTrue(playlist.reorderUpcoming([ids[4], ids[2], ids[3]]))
        XCTAssertEqual(playlist.tracks.map(\.id), [ids[0], ids[1], ids[4], ids[2], ids[3]])
        XCTAssertEqual(playlist.currentTrackID, ids[1])
    }

    func testPlaylistReorderUpcomingRejectsMismatchedIDs() {
        var playlist = Playlist(tracks: ids.map { AudioTrack(id: $0, url: URL(fileURLWithPath: "/lib/\($0).m4a")) }, currentTrackID: ids[1])
        XCTAssertFalse(playlist.reorderUpcoming([ids[0], ids[2], ids[3]]))
        XCTAssertFalse(playlist.reorderUpcoming([ids[2], ids[3]]))
        XCTAssertFalse(playlist.reorderUpcoming([ids[2], ids[3], ids[4]]))
        XCTAssertEqual(playlist.tracks.map(\.id), ids)
    }

    func testShuffleOrderReorderUpcomingKeepsHistoryAndCurrent() {
        var order = ShuffleOrder()
        order.restore(order: ids, position: 1)
        XCTAssertTrue(order.reorderUpcoming([ids[3], ids[4], ids[2]], currentID: ids[1]))
        XCTAssertEqual(order.order, [ids[0], ids[1], ids[3], ids[4], ids[2]])
        XCTAssertEqual(order.current, ids[1])
    }

    func testShuffleOrderReorderUpcomingRejectsDuplicatesAndUnchangedOrder() {
        var order = ShuffleOrder()
        order.restore(order: ids, position: 1)
        XCTAssertFalse(order.reorderUpcoming([ids[2], ids[2], ids[4]], currentID: ids[1]))
        XCTAssertFalse(order.reorderUpcoming([ids[2], ids[3], ids[4]], currentID: ids[1]))
        XCTAssertEqual(order.order, ids)
    }
}
