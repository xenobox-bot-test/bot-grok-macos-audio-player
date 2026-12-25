import XCTest
@testable import AudioPlayerCore

final class PlayLastAndClearUpNextTests: XCTestCase {
    private func tracks(_ names: [String]) -> [AudioTrack] {
        names.map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func titles(_ playlist: Playlist) -> [String] {
        playlist.tracks.map { $0.url.deletingPathExtension().lastPathComponent }
    }

    func testPlacingLibraryTrackAtEndAppendsIt() {
        let list = tracks(["a", "b", "c", "d"])
        var playlist = Playlist(tracks: Array(list[0...2]), currentTrackID: list[0].id)
        XCTAssertTrue(playlist.placeAtEnd(list[3]))
        XCTAssertEqual(titles(playlist), ["a", "b", "c", "d"])
        XCTAssertEqual(playlist.currentTrackID, list[0].id)
    }

    func testPlacingQueuedTrackAtEndMovesItBehindEveryOtherTrack() {
        let list = tracks(["a", "b", "c", "d"])
        var playlist = Playlist(tracks: list, currentTrackID: list[0].id)
        XCTAssertTrue(playlist.placeAtEnd(list[1]))
        XCTAssertEqual(titles(playlist), ["a", "c", "d", "b"])
    }

    func testPlacingTrackThatIsAlreadyLastReportsNoChange() {
        let list = tracks(["a", "b", "c"])
        var playlist = Playlist(tracks: list, currentTrackID: list[0].id)
        XCTAssertFalse(playlist.placeAtEnd(list[2]))
        XCTAssertEqual(titles(playlist), ["a", "b", "c"])
    }

    func testCurrentTrackCannotBePlacedAtEnd() {
        let list = tracks(["a", "b", "c"])
        var playlist = Playlist(tracks: list, currentTrackID: list[0].id)
        XCTAssertFalse(playlist.placeAtEnd(list[0]))
        XCTAssertEqual(titles(playlist), ["a", "b", "c"])
    }

    func testPlacingAtEndWithoutCurrentTrackAppendsNewTrack() {
        let list = tracks(["a", "b", "c"])
        var playlist = Playlist(tracks: Array(list[0...1]))
        XCTAssertTrue(playlist.placeAtEnd(list[2]))
        XCTAssertEqual(titles(playlist), ["a", "b", "c"])
        XCTAssertNil(playlist.currentTrackID)
    }

    func testUpcomingTracksAreThoseAfterCurrentTrack() {
        let list = tracks(["a", "b", "c", "d"])
        let playlist = Playlist(tracks: list, currentTrackID: list[1].id)
        XCTAssertEqual(playlist.upcomingTrackIDs(), [list[2].id, list[3].id])
    }

    func testUpcomingTracksAreWholeQueueWhenNothingIsCurrent() {
        let list = tracks(["a", "b"])
        let playlist = Playlist(tracks: list)
        XCTAssertEqual(playlist.upcomingTrackIDs(), [list[0].id, list[1].id])
    }

    func testNoUpcomingTracksWhenCurrentTrackIsLast() {
        let list = tracks(["a", "b"])
        let playlist = Playlist(tracks: list, currentTrackID: list[1].id)
        XCTAssertTrue(playlist.upcomingTrackIDs().isEmpty)
    }

    func testShufflePlaceAtEndMovesTrackBehindEveryShuffledTrack() {
        let list = tracks(["a", "b", "c", "d"])
        var order = ShuffleOrder()
        order.rebuild(trackIDs: list.map(\.id), startingAt: list[0].id)
        let second = order.order[1]
        XCTAssertTrue(order.placeAtEnd(second, currentID: list[0].id))
        XCTAssertEqual(order.order.last, second)
        XCTAssertEqual(order.order.first, list[0].id)
        XCTAssertEqual(order.current, list[0].id)
        XCTAssertEqual(Set(order.order), Set(list.map(\.id)))
    }

    func testShufflePlaceAtEndKeepsTrackThatIsAlreadyLast() {
        let list = tracks(["a", "b", "c"])
        var order = ShuffleOrder()
        order.rebuild(trackIDs: list.map(\.id), startingAt: list[0].id)
        let last = order.order.last!
        XCTAssertFalse(order.placeAtEnd(last, currentID: list[0].id))
        XCTAssertEqual(order.order.last, last)
    }

    func testShufflePlaceAtEndIgnoresCurrentTrack() {
        let list = tracks(["a", "b", "c"])
        var order = ShuffleOrder()
        order.rebuild(trackIDs: list.map(\.id), startingAt: list[0].id)
        let before = order.order
        XCTAssertFalse(order.placeAtEnd(list[0].id, currentID: list[0].id))
        XCTAssertEqual(order.order, before)
    }

    func testShuffleUpcomingFollowsShuffleOrderAfterCurrent() {
        let list = tracks(["a", "b", "c", "d"])
        var order = ShuffleOrder()
        order.rebuild(trackIDs: list.map(\.id), startingAt: list[2].id)
        order.moveTo(order.order[1])
        let current = order.current
        XCTAssertEqual(order.upcomingIDs(currentID: current), Array(order.order[2...]))
    }

    func testShuffleUpcomingIsWholeOrderWhenNothingIsCurrent() {
        let list = tracks(["a", "b", "c"])
        var order = ShuffleOrder()
        order.rebuild(trackIDs: list.map(\.id), startingAt: nil)
        XCTAssertEqual(order.upcomingIDs(currentID: nil), order.order)
    }

    func testShuffleRestoreBringsBackSavedOrderAndPosition() {
        let list = tracks(["a", "b", "c"])
        var order = ShuffleOrder()
        order.rebuild(trackIDs: list.map(\.id), startingAt: list[0].id)
        let saved = order
        order.placeAtEnd(order.order[1], currentID: list[0].id)
        order.restore(order: saved.order, position: saved.position)
        XCTAssertEqual(order, saved)
    }

    func testShuffleRestoreClampsPositionIntoRestoredOrder() {
        var order = ShuffleOrder()
        order.restore(order: [], position: 4)
        XCTAssertNil(order.current)
        let ids = tracks(["a", "b"]).map(\.id)
        order.restore(order: ids, position: 9)
        XCTAssertEqual(order.current, ids[1])
    }
}

@MainActor
private final class QueueEditingStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 100
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() { isPlaying = false }
}

@MainActor
final class PlaybackControllerQueueEditingTests: XCTestCase {
    private var list: [AudioTrack] = []
    private var engine: QueueEditingStubEngine!
    private var controller: PlaybackController!

    override func setUp() async throws {
        list = ["a", "b", "c", "d"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
        engine = QueueEditingStubEngine()
        controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[1].id), engine: engine)
    }

    private func ids() -> [UUID] { controller.queue.map(\.id) }

    func testPlayLastMovesQueuedTrackToEndOfQueue() {
        XCTAssertTrue(controller.playLast(list[0]))
        XCTAssertEqual(ids(), [list[1].id, list[2].id, list[3].id, list[0].id])
        XCTAssertEqual(controller.currentTrack?.id, list[1].id)
    }

    func testPlayLastAppendsTrackThatIsNotQueued() {
        let extra = AudioTrack(url: URL(fileURLWithPath: "/lib/e.mp3"), duration: 100)
        XCTAssertTrue(controller.playLast(extra))
        XCTAssertEqual(ids().last, extra.id)
    }

    func testPlayLastRefusesCurrentTrack() {
        XCTAssertFalse(controller.playLast(list[1]))
        XCTAssertEqual(ids(), list.map(\.id))
    }

    func testLastInPlaybackOrderIsFinalQueueTrack() {
        XCTAssertTrue(controller.isLastInPlaybackOrder(list[3].id))
        XCTAssertFalse(controller.isLastInPlaybackOrder(list[2].id))
        XCTAssertFalse(controller.isLastInPlaybackOrder(list[1].id))
    }

    func testPlayLastInShuffleMakesTrackLastInShuffleOrder() {
        controller.setShuffleEnabled(true)
        let target = controller.shuffleOrder.order[1]
        XCTAssertTrue(controller.playLast(list.first { $0.id == target }!))
        XCTAssertEqual(controller.shuffleOrder.order.last, target)
        XCTAssertEqual(ids().last, target)
        XCTAssertTrue(controller.isLastInPlaybackOrder(target))
    }

    func testPlayLastInShuffleAddsNewTrackAtEndOfShuffleOrder() {
        controller.setShuffleEnabled(true)
        let extra = AudioTrack(url: URL(fileURLWithPath: "/lib/e.mp3"), duration: 100)
        XCTAssertTrue(controller.playLast(extra))
        XCTAssertEqual(controller.shuffleOrder.order.last, extra.id)
    }

    func testClearUpcomingKeepsCurrentAndEarlierTracks() {
        let removed = controller.clearUpcomingTracks()
        XCTAssertEqual(removed.map(\.id), [list[2].id, list[3].id])
        XCTAssertEqual(ids(), [list[0].id, list[1].id])
        XCTAssertEqual(controller.currentTrack?.id, list[1].id)
    }

    func testClearUpcomingKeepsPlaybackRunning() {
        XCTAssertTrue(controller.load(trackID: list[1].id))
        XCTAssertTrue(controller.play())
        controller.clearUpcomingTracks()
        XCTAssertTrue(controller.isPlaying)
        XCTAssertTrue(engine.isPlaying)
    }

    func testClearUpcomingRemovesWholeQueueWhenNothingIsCurrent() {
        let idle = PlaybackController(playlist: Playlist(tracks: list), engine: engine)
        XCTAssertEqual(idle.clearUpcomingTracks().count, 4)
        XCTAssertTrue(idle.queue.isEmpty)
    }

    func testClearUpcomingInShuffleRemovesTracksLaterInShuffleOrder() {
        controller.setShuffleEnabled(true)
        let order = controller.shuffleOrder.order
        let index = order.firstIndex(of: list[1].id)!
        let later = Array(order[(index + 1)...])
        let removed = controller.clearUpcomingTracks()
        XCTAssertEqual(Set(removed.map(\.id)), Set(later))
        XCTAssertEqual(Set(ids()), Set(order[...index]))
        XCTAssertTrue(controller.upcomingTrackIDs().isEmpty)
    }

    func testClearUpcomingWithNothingUpcomingRemovesNothing() {
        XCTAssertTrue(controller.load(trackID: list[3].id))
        XCTAssertTrue(controller.clearUpcomingTracks().isEmpty)
        XCTAssertEqual(ids(), list.map(\.id))
    }

    func testRestoreBringsBackClearedTracksAndCurrentTrack() {
        let before = controller.queueArrangement()
        controller.clearUpcomingTracks()
        XCTAssertTrue(controller.restoreQueueArrangement(before))
        XCTAssertEqual(controller.queueArrangement(), before)
        XCTAssertEqual(ids(), list.map(\.id))
    }

    func testRestoreBringsBackShuffleOrder() {
        controller.setShuffleEnabled(true)
        let before = controller.queueArrangement()
        controller.clearUpcomingTracks()
        XCTAssertTrue(controller.restoreQueueArrangement(before))
        XCTAssertEqual(controller.shuffleOrder.order, before.shuffleOrder)
        XCTAssertEqual(controller.shuffleOrder.position, before.shufflePosition)
    }

    func testRestoreRefusesWhenCurrentTrackChanged() {
        let before = controller.queueArrangement()
        controller.clearUpcomingTracks()
        XCTAssertTrue(controller.load(trackID: list[0].id))
        XCTAssertFalse(controller.restoreQueueArrangement(before))
        XCTAssertEqual(ids(), [list[0].id, list[1].id])
    }
}
