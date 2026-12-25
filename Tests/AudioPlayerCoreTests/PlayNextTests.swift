import XCTest
@testable import AudioPlayerCore

final class PlayNextPlaylistTests: XCTestCase {
    private func tracks(_ names: [String]) -> [AudioTrack] {
        names.map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func titles(_ playlist: Playlist) -> [String] {
        playlist.tracks.map { $0.url.deletingPathExtension().lastPathComponent }
    }

    func testPlacingLibraryTrackAfterCurrentInsertsItRightAfterPlayingTrack() {
        let list = tracks(["a", "b", "c", "d"])
        var playlist = Playlist(tracks: Array(list[0...2]), currentTrackID: list[0].id)
        XCTAssertTrue(playlist.placeAfterCurrent(list[3]))
        XCTAssertEqual(titles(playlist), ["a", "d", "b", "c"])
        XCTAssertEqual(playlist.currentTrackID, list[0].id)
    }

    func testPlacingLaterQueuedTrackAfterCurrentMovesItUp() {
        let list = tracks(["a", "b", "c", "d"])
        var playlist = Playlist(tracks: list, currentTrackID: list[1].id)
        XCTAssertTrue(playlist.placeAfterCurrent(list[3]))
        XCTAssertEqual(titles(playlist), ["a", "b", "d", "c"])
        XCTAssertEqual(playlist.currentTrackID, list[1].id)
    }

    func testPlacingEarlierQueuedTrackAfterCurrentMovesItPastCurrent() {
        let list = tracks(["a", "b", "c", "d"])
        var playlist = Playlist(tracks: list, currentTrackID: list[2].id)
        XCTAssertTrue(playlist.placeAfterCurrent(list[0]))
        XCTAssertEqual(titles(playlist), ["b", "c", "a", "d"])
        XCTAssertEqual(playlist.currentTrackID, list[2].id)
    }

    func testPlacingTrackThatAlreadyPlaysNextReportsNoChange() {
        let list = tracks(["a", "b", "c"])
        var playlist = Playlist(tracks: list, currentTrackID: list[0].id)
        XCTAssertFalse(playlist.placeAfterCurrent(list[1]))
        XCTAssertEqual(titles(playlist), ["a", "b", "c"])
    }

    func testPlacingCurrentTrackIsRejected() {
        let list = tracks(["a", "b"])
        var playlist = Playlist(tracks: list, currentTrackID: list[0].id)
        XCTAssertFalse(playlist.placeAfterCurrent(list[0]))
        XCTAssertEqual(titles(playlist), ["a", "b"])
    }

    func testPlacingAfterLastTrackAppendsToEnd() {
        let list = tracks(["a", "b", "c"])
        var playlist = Playlist(tracks: Array(list[0...1]), currentTrackID: list[1].id)
        XCTAssertTrue(playlist.placeAfterCurrent(list[2]))
        XCTAssertEqual(titles(playlist), ["a", "b", "c"])
    }

    func testMovingFirstTrackAfterLastCurrentTrackAppendsIt() {
        let list = tracks(["a", "b", "c"])
        var playlist = Playlist(tracks: list, currentTrackID: list[2].id)
        XCTAssertTrue(playlist.placeAfterCurrent(list[0]))
        XCTAssertEqual(titles(playlist), ["b", "c", "a"])
        XCTAssertEqual(playlist.currentTrackID, list[2].id)
    }

    func testPlacingWithoutCurrentTrackPutsTrackAtFront() {
        let list = tracks(["a", "b", "c"])
        var playlist = Playlist(tracks: Array(list[0...1]))
        XCTAssertTrue(playlist.placeAfterCurrent(list[2]))
        XCTAssertEqual(titles(playlist), ["c", "a", "b"])
        XCTAssertNil(playlist.currentTrackID)
    }

    func testPlacingIntoEmptyQueueAddsTrack() {
        let list = tracks(["a"])
        var playlist = Playlist()
        XCTAssertTrue(playlist.placeAfterCurrent(list[0]))
        XCTAssertEqual(titles(playlist), ["a"])
    }

    func testSecondPlayNextGoesBeforeEarlierPlayNext() {
        let list = tracks(["a", "b", "c", "d"])
        var playlist = Playlist(tracks: Array(list[0...1]), currentTrackID: list[0].id)
        XCTAssertTrue(playlist.placeAfterCurrent(list[2]))
        XCTAssertTrue(playlist.placeAfterCurrent(list[3]))
        XCTAssertEqual(titles(playlist), ["a", "d", "c", "b"])
    }
}

final class PlayNextShuffleOrderTests: XCTestCase {
    func testPlacingAfterCurrentPutsTrackRightAfterCurrentInShuffleOrder() {
        let ids = (0..<4).map { _ in UUID() }
        var order = ShuffleOrder()
        order.rebuild(trackIDs: ids, startingAt: ids[0])
        let target = order.order[3]
        order.placeAfterCurrent(target, currentID: ids[0])
        XCTAssertEqual(order.order[1], target)
        XCTAssertEqual(order.current, ids[0])
        XCTAssertEqual(Set(order.order), Set(ids))
    }

    func testPlacingNewTrackAfterCurrentInsertsIt() {
        let ids = (0..<3).map { _ in UUID() }
        var order = ShuffleOrder()
        order.rebuild(trackIDs: Array(ids[0...1]), startingAt: ids[0])
        order.placeAfterCurrent(ids[2], currentID: ids[0])
        XCTAssertEqual(order.order[1], ids[2])
        XCTAssertEqual(order.order.count, 3)
    }

    func testPlacingWithoutCurrentPutsTrackFirst() {
        let ids = (0..<3).map { _ in UUID() }
        var order = ShuffleOrder()
        order.rebuild(trackIDs: ids, startingAt: nil)
        let last = order.order[2]
        order.placeAfterCurrent(last, currentID: nil)
        XCTAssertEqual(order.order.first, last)
    }

    func testPlacingCurrentTrackLeavesOrderUnchanged() {
        let ids = (0..<3).map { _ in UUID() }
        var order = ShuffleOrder()
        order.rebuild(trackIDs: ids, startingAt: ids[1])
        let before = order
        order.placeAfterCurrent(ids[1], currentID: ids[1])
        XCTAssertEqual(order, before)
    }
}

@MainActor
final class PlayNextControllerTests: XCTestCase {
    private var engine: MockAudioEngine!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        engine = MockAudioEngine()
        tracks = ["a", "b", "c", "d"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func makeController(current: Int?) -> PlaybackController {
        PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: current.map { tracks[$0].id }), engine: engine)
    }

    func testPlayNextMakesTrackPlayAfterCurrentWhenAdvancing() {
        let controller = makeController(current: 0)
        XCTAssertTrue(controller.playNext(tracks[3]))
        XCTAssertEqual(controller.queue.map(\.id), [tracks[0].id, tracks[3].id, tracks[1].id, tracks[2].id])
        XCTAssertNotEqual(controller.next(), .reachedBoundary)
        XCTAssertEqual(controller.currentTrack?.id, tracks[3].id)
    }

    func testPlayNextKeepsPlaybackRunningOnCurrentTrack() {
        let controller = makeController(current: 0)
        controller.play()
        XCTAssertTrue(controller.playNext(tracks[2]))
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(controller.currentTrack?.id, tracks[0].id)
    }

    func testPlayNextWhileShuffledMakesTrackTheNextShuffledTrack() {
        for _ in 0..<20 {
            let controller = makeController(current: 0)
            controller.setShuffleEnabled(true)
            let last = controller.shuffleOrder.order[3]
            XCTAssertTrue(controller.playNext(tracks.first { $0.id == last }!))
            XCTAssertTrue(controller.isNextInPlaybackOrder(last))
            XCTAssertNotEqual(controller.next(), .reachedBoundary)
            XCTAssertEqual(controller.currentTrack?.id, last)
        }
    }

    func testPlayNextOfLibraryTrackWhileShuffledAddsItToShuffleOrderNext() {
        let controller = makeController(current: 1)
        controller.setShuffleEnabled(true)
        let extra = AudioTrack(url: URL(fileURLWithPath: "/lib/extra.mp3"), duration: 100)
        XCTAssertTrue(controller.playNext(extra))
        XCTAssertEqual(controller.shuffleOrder.order.count, 5)
        XCTAssertTrue(controller.isNextInPlaybackOrder(extra.id))
    }

    func testPlayNextForTrackAlreadyNextReportsNoChange() {
        let controller = makeController(current: 0)
        XCTAssertFalse(controller.playNext(tracks[1]))
    }

    func testPlayNextForCurrentTrackIsRejected() {
        let controller = makeController(current: 2)
        XCTAssertFalse(controller.playNext(tracks[2]))
        XCTAssertEqual(controller.queue.map(\.id), tracks.map(\.id))
    }

    func testNextInPlaybackOrderIsTrackAfterCurrent() {
        let controller = makeController(current: 1)
        XCTAssertTrue(controller.isNextInPlaybackOrder(tracks[2].id))
        XCTAssertFalse(controller.isNextInPlaybackOrder(tracks[3].id))
        XCTAssertFalse(controller.isNextInPlaybackOrder(tracks[1].id))
    }

    func testNextInPlaybackOrderAtEndWrapsOnlyWithRepeatAll() {
        let controller = makeController(current: 3)
        XCTAssertFalse(controller.isNextInPlaybackOrder(tracks[0].id))
        controller.setRepeatMode(.all)
        XCTAssertTrue(controller.isNextInPlaybackOrder(tracks[0].id))
    }

    func testNextInPlaybackOrderWithoutCurrentTrackIsFirstTrack() {
        let controller = makeController(current: nil)
        XCTAssertTrue(controller.isNextInPlaybackOrder(tracks[0].id))
        XCTAssertFalse(controller.isNextInPlaybackOrder(tracks[1].id))
    }

    func testNextInPlaybackOrderIsFalseForTrackOutsideQueue() {
        let controller = makeController(current: 0)
        XCTAssertFalse(controller.isNextInPlaybackOrder(UUID()))
    }
}

@MainActor
final class PlayNextBeforePlaybackStartsShuffleTests: XCTestCase {
    private var engine: MockAudioEngine!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        engine = MockAudioEngine()
        tracks = ["a", "b", "c", "d"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func makeController(queue: [AudioTrack], current: AudioTrack? = nil) -> PlaybackController {
        PlaybackController(playlist: Playlist(tracks: queue, currentTrackID: current?.id), engine: engine)
    }

    func testNextWhileShuffledBeforePlaybackStartsPlaysFirstShuffledTrack() {
        for _ in 0..<20 {
            let controller = makeController(queue: tracks)
            controller.setShuffleEnabled(true)
            let first = controller.shuffleOrder.order[0]
            XCTAssertNil(controller.currentTrack)
            XCTAssertNotEqual(controller.next(), .reachedBoundary)
            XCTAssertEqual(controller.currentTrack?.id, first)
        }
    }

    func testPlayNextWhileShuffledBeforePlaybackStartsMakesChosenTrackPlayOnNext() {
        for _ in 0..<20 {
            let controller = makeController(queue: tracks)
            controller.setShuffleEnabled(true)
            let target = tracks.first { !controller.isNextInPlaybackOrder($0.id) }!
            XCTAssertTrue(controller.playNext(target))
            XCTAssertTrue(controller.isNextInPlaybackOrder(target.id))
            XCTAssertNotEqual(controller.next(), .reachedBoundary)
            XCTAssertEqual(controller.currentTrack?.id, target.id)
        }
    }

    func testPlayNextOfLibraryTrackWhileShuffledBeforePlaybackStartsPlaysItOnNext() {
        let controller = makeController(queue: tracks)
        controller.setShuffleEnabled(true)
        let extra = AudioTrack(url: URL(fileURLWithPath: "/lib/extra.mp3"), duration: 100)
        XCTAssertTrue(controller.playNext(extra))
        XCTAssertEqual(controller.queue.first?.id, extra.id)
        XCTAssertNotEqual(controller.next(), .reachedBoundary)
        XCTAssertEqual(controller.currentTrack?.id, extra.id)
    }

    func testShuffledNextAfterStartingBeforePlaybackVisitsEveryTrackOnce() {
        let controller = makeController(queue: tracks)
        controller.setShuffleEnabled(true)
        var visited: [UUID] = []
        for _ in 0..<tracks.count {
            guard case .moved(let track) = controller.next() else { break }
            visited.append(track.id)
        }
        XCTAssertEqual(visited, controller.shuffleOrder.order)
        XCTAssertEqual(Set(visited).count, tracks.count)
        XCTAssertEqual(controller.next(), .reachedBoundary)
    }

    func testPlayNextBeforePlaybackStartsWithoutShuffleStillPlaysChosenTrackOnNext() {
        let controller = makeController(queue: tracks)
        XCTAssertTrue(controller.playNext(tracks[2]))
        XCTAssertNotEqual(controller.next(), .reachedBoundary)
        XCTAssertEqual(controller.currentTrack?.id, tracks[2].id)
    }

    func testShuffledNextWithCurrentTrackStillAdvancesToFollowingShuffledTrack() {
        let controller = makeController(queue: tracks, current: tracks[0])
        controller.setShuffleEnabled(true)
        let second = controller.shuffleOrder.order[1]
        XCTAssertNotEqual(controller.next(), .reachedBoundary)
        XCTAssertEqual(controller.currentTrack?.id, second)
    }
}
