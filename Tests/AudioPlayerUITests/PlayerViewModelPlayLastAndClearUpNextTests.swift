import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class QueueEditingViewStubEngine: AudioEngine {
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
final class PlayerViewModelPlayLastAndClearUpNextTests: XCTestCase {
    private var engine: QueueEditingViewStubEngine!
    private var tracks: [AudioTrack] = []
    private var outside: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = QueueEditingViewStubEngine()
        tracks = ["a", "b", "c", "d"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).m4a"), title: $0.uppercased(), album: "Daily Tech", duration: 600, kind: .podcast) }
        outside = AudioTrack(url: URL(fileURLWithPath: "/lib/e.m4a"), title: "E", album: "Daily Tech", duration: 600, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[1].id),
            engine: engine
        )
        model = PlayerViewModel(library: tracks + [outside], controller: controller)
    }

    private func queueTitles() -> [String] {
        model.queue.map(\.title)
    }

    func testPlayLastFromLibraryAppendsTrackToEndOfQueue() {
        XCTAssertTrue(model.playLastFromLibrary(trackID: outside.id))
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D", "E"])
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
    }

    func testPlayLastMovesQueuedTrackToEnd() {
        XCTAssertTrue(model.playLastFromLibrary(trackID: tracks[0].id))
        XCTAssertEqual(queueTitles(), ["B", "C", "D", "A"])
    }

    func testPlayLastDoesNotInterruptPlayback() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[1].id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.playLastFromLibrary(trackID: tracks[2].id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
    }

    func testCurrentTrackCannotPlayLast() {
        XCTAssertFalse(model.canPlayLast(trackID: tracks[1].id))
        XCTAssertFalse(model.playLastFromLibrary(trackID: tracks[1].id))
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D"])
    }

    func testTrackAlreadyLastCannotPlayLastAndShowsPlaysLast() {
        XCTAssertFalse(model.canPlayLast(trackID: tracks[3].id))
        XCTAssertTrue(model.isLastUp(trackID: tracks[3].id))
        XCTAssertEqual(model.playLastMenuTitle(for: tracks[3].id), "Plays Last")
        XCTAssertEqual(model.playLastMenuTitle(for: tracks[2].id), "Play Last")
    }

    func testUnknownTrackCannotPlayLast() {
        XCTAssertFalse(model.canPlayLast(trackID: UUID()))
        XCTAssertFalse(model.playLastFromLibrary(trackID: UUID()))
    }

    func testPlayLastThenNextFromEndReachesThatTrack() {
        XCTAssertTrue(model.playLastFromLibrary(trackID: tracks[0].id))
        model.selectQueueTrack(id: tracks[3].id)
        model.next()
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
    }

    func testPlayLastWithShufflePutsTrackLastInShuffleOrder() {
        model.toggleShuffle()
        XCTAssertTrue(model.playLastFromLibrary(trackID: outside.id))
        XCTAssertEqual(model.controller.shuffleOrder.order.last, outside.id)
        XCTAssertTrue(model.isLastUp(trackID: outside.id))
    }

    func testUpNextTracksAreTracksAfterCurrentTrack() {
        XCTAssertEqual(model.upNextTracks.map(\.title), ["C", "D"])
        XCTAssertEqual(model.upNextCount, 2)
        XCTAssertEqual(model.upNextSummaryText, "2 tracks up next")
        XCTAssertEqual(model.clearUpNextButtonTitle, "Clear Up Next (2)")
        XCTAssertTrue(model.canClearUpNext)
    }

    func testUpNextSummaryUsesSingularForOneTrack() {
        model.selectQueueTrack(id: tracks[2].id)
        XCTAssertEqual(model.upNextSummaryText, "1 track up next")
    }

    func testClearUpNextRemovesOnlyTracksAfterCurrentTrack() {
        XCTAssertEqual(model.clearUpNext(), 2)
        XCTAssertEqual(queueTitles(), ["A", "B"])
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(model.canClearUpNext)
        XCTAssertEqual(model.upNextSummaryText, "Nothing up next")
    }

    func testClearUpNextKeepsLibraryTracks() {
        model.clearUpNext()
        XCTAssertEqual(model.library.count, 5)
    }

    func testClearUpNextDoesNothingWhenNothingIsUpNext() {
        model.selectQueueTrack(id: tracks[3].id)
        XCTAssertEqual(model.clearUpNext(), 0)
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D"])
        XCTAssertFalse(model.canUndoClearUpNext)
    }

    func testClearUpNextWithShuffleRemovesTracksLaterInShuffleOrder() {
        model.toggleShuffle()
        let order = model.controller.shuffleOrder.order
        let index = order.firstIndex(of: tracks[1].id)!
        let later = Set(order[(index + 1)...])
        XCTAssertEqual(Set(model.upNextTracks.map(\.id)), later)
        XCTAssertEqual(model.clearUpNext(), later.count)
        XCTAssertEqual(Set(model.queue.map(\.id)), Set(order[...index]))
    }

    func testUndoClearUpNextRestoresQueueOrder() {
        model.clearUpNext()
        XCTAssertTrue(model.canUndoClearUpNext)
        XCTAssertEqual(model.undoClearUpNextButtonTitle, "Undo Clear (2)")
        XCTAssertTrue(model.undoClearUpNext())
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D"])
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(model.canUndoClearUpNext)
    }

    func testUndoClearUpNextRestoresShuffleOrder() {
        model.toggleShuffle()
        let order = model.controller.shuffleOrder.order
        model.clearUpNext()
        XCTAssertTrue(model.undoClearUpNext())
        XCTAssertEqual(model.controller.shuffleOrder.order, order)
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D"])
    }

    func testUndoClearUpNextIsUnavailableAfterQueueChanges() {
        model.clearUpNext()
        XCTAssertTrue(model.playLastFromLibrary(trackID: outside.id))
        XCTAssertFalse(model.canUndoClearUpNext)
        XCTAssertFalse(model.undoClearUpNext())
        XCTAssertEqual(queueTitles(), ["A", "B", "E"])
    }

    func testUndoClearUpNextIsUnavailableAfterSelectingAnotherTrack() {
        model.clearUpNext()
        model.selectQueueTrack(id: tracks[0].id)
        XCTAssertFalse(model.canUndoClearUpNext)
    }

    func testUndoClearUpNextIsUnavailableBeforeAnyClear() {
        XCTAssertFalse(model.canUndoClearUpNext)
        XCTAssertFalse(model.undoClearUpNext())
    }

    func testSecondClearUpNextReplacesUndoSnapshot() {
        model.clearUpNext()
        model.undoClearUpNext()
        model.selectQueueTrack(id: tracks[0].id)
        XCTAssertEqual(model.clearUpNext(), 3)
        XCTAssertTrue(model.undoClearUpNext())
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D"])
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
    }
}
