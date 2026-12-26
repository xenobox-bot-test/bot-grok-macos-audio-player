import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class UpNextSortStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() {
        isPlaying = false
    }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelUpNextSortTests: XCTestCase {
    private var engine = UpNextSortStubEngine()
    private let earlier = AudioTrack(url: URL(fileURLWithPath: "/queue/earlier.mp3"), title: "Earlier Episode", album: "Daily Brief", duration: 1500, kind: .podcast)
    private let current = AudioTrack(url: URL(fileURLWithPath: "/queue/current.mp3"), title: "Current Episode", album: "Daily Brief", duration: 600, kind: .podcast)
    private let long = AudioTrack(url: URL(fileURLWithPath: "/queue/long.mp3"), title: "Long Interview", album: "Daily Brief", duration: 3600, kind: .podcast)
    private let short = AudioTrack(url: URL(fileURLWithPath: "/queue/short.mp3"), title: "Short Update", album: "Daily Brief", duration: 300, kind: .podcast)
    private let medium = AudioTrack(url: URL(fileURLWithPath: "/queue/medium.mp3"), title: "Medium Talk", album: "Daily Brief", duration: 1200, kind: .podcast)
    private let last = AudioTrack(url: URL(fileURLWithPath: "/queue/last.mp3"), title: "Last Talk", album: "Daily Brief", duration: 1200, kind: .podcast)

    private func makeModel(currentIndex: Int? = 1) -> PlayerViewModel {
        engine = UpNextSortStubEngine()
        let tracks = [earlier, current, long, short, medium, last]
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: currentIndex.map { tracks[$0].id }),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: tracks, controller: controller)
        if currentIndex != nil {
            _ = controller.loadCurrentTrack()
        }
        return model
    }

    func testMenuOffersFourSortOrders() {
        let model = makeModel()
        XCTAssertEqual(model.upNextSortOrders.map { model.upNextSortTitle(for: $0) }, ["Reverse Order", "Shortest First", "Longest First", "Unplayed First"])
        XCTAssertTrue(model.canSortUpNext)
        XCTAssertEqual(model.sortUpNextMenuHelp, "Reorder the 4 tracks in Up Next without changing the track playing")
    }

    func testMenuIsDisabledWithFewerThanTwoUpcomingTracks() {
        let model = makeModel(currentIndex: 5)
        XCTAssertFalse(model.canSortUpNext)
        XCTAssertFalse(model.sortUpNext(by: .reverse))
        XCTAssertEqual(model.upNextSortStatusText, "Up Next needs at least two tracks to sort")
    }

    func testReverseTurnsUpNextAroundAndKeepsTracksBeforeTheCurrentOne() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertEqual(model.queue.map(\.id), [earlier.id, current.id, last.id, medium.id, short.id, long.id])
        XCTAssertEqual(model.currentTrack?.id, current.id)
        XCTAssertEqual(model.upNextSortStatusText, "Reversed Up Next (4 tracks)")
    }

    func testShortestFirstPutsTheShortestUpcomingTrackNext() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .shortestFirst))
        XCTAssertEqual(model.upNextTracks.map(\.id), [short.id, medium.id, last.id, long.id])
        XCTAssertEqual(model.queue.map(\.id).prefix(2), [earlier.id, current.id])
        XCTAssertEqual(model.upNextSortStatusText, "Sorted Up Next by shortest first (4 tracks)")
    }

    func testLongestFirstPutsTheLongestUpcomingTrackNext() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .longestFirst))
        XCTAssertEqual(model.upNextTracks.map(\.id), [long.id, medium.id, last.id, short.id])
    }

    func testUnplayedFirstMovesPlayedUpcomingTracksToTheEnd() {
        let model = makeModel()
        XCTAssertTrue(model.markPlayed(trackID: long.id))
        XCTAssertTrue(model.markPlayed(trackID: medium.id))
        XCTAssertTrue(model.canSortUpNext(by: .unplayedFirst))
        XCTAssertTrue(model.sortUpNext(by: .unplayedFirst))
        XCTAssertEqual(model.upNextTracks.map(\.id), [short.id, last.id, long.id, medium.id])
        XCTAssertEqual(model.listeningStatus(for: long.id), .played)
    }

    func testSortThatWouldNotChangeTheOrderIsDisabled() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .shortestFirst))
        XCTAssertFalse(model.canSortUpNext(by: .shortestFirst))
        XCTAssertFalse(model.sortUpNext(by: .shortestFirst))
        XCTAssertEqual(model.upNextSortStatusText, "Up Next is already in that order")
        XCTAssertTrue(model.canUndoUpNextSort)
    }

    func testSortingKeepsPlaybackRunningAtTheSamePosition() {
        let model = makeModel()
        model.togglePlayPause()
        engine.currentTime = 75
        XCTAssertTrue(model.sortUpNext(by: .longestFirst))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, current.id)
        XCTAssertEqual(engine.currentTime, 75)
    }

    func testSortsTheWholeQueueWhenNothingIsCurrent() {
        let model = makeModel(currentIndex: nil)
        XCTAssertEqual(model.upNextCount, 6)
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertEqual(model.queue.map(\.id), [last.id, medium.id, short.id, long.id, current.id, earlier.id])
    }

    func testShuffleSortChangesTheUpcomingShuffleOrder() {
        let model = makeModel()
        model.toggleShuffle()
        let before = model.upNextTracks.map(\.id)
        XCTAssertGreaterThanOrEqual(before.count, 2)
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertEqual(model.upNextTracks.map(\.id), Array(before.reversed()))
        XCTAssertEqual(model.currentTrack?.id, current.id)
    }

    func testUndoRestoresTheOrderBeforeTheSort() {
        let model = makeModel()
        XCTAssertFalse(model.canUndoUpNextSort)
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertTrue(model.canUndoUpNextSort)
        XCTAssertTrue(model.undoUpNextSort())
        XCTAssertEqual(model.queue.map(\.id), [earlier.id, current.id, long.id, short.id, medium.id, last.id])
        XCTAssertFalse(model.canUndoUpNextSort)
        XCTAssertEqual(model.upNextSortStatusText, "Restored the previous Up Next order")
    }

    func testUndoRestoresTheShuffleOrderBeforeTheSort() {
        let model = makeModel()
        model.toggleShuffle()
        let before = model.upNextTracks.map(\.id)
        XCTAssertTrue(model.sortUpNext(by: .shortestFirst) || model.sortUpNext(by: .longestFirst))
        XCTAssertNotEqual(model.upNextTracks.map(\.id), before)
        XCTAssertTrue(model.undoUpNextSort())
        XCTAssertEqual(model.upNextTracks.map(\.id), before)
    }

    func testUndoIsUnavailableAfterUpNextChangesAgain() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertTrue(model.removeFromQueue(trackID: short.id))
        XCTAssertFalse(model.canUndoUpNextSort)
        XCTAssertFalse(model.undoUpNextSort())
    }

    func testUndoReturnsToTheOrderBeforeTheLatestSort() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        let reversed = model.queue.map(\.id)
        XCTAssertTrue(model.sortUpNext(by: .shortestFirst))
        XCTAssertTrue(model.undoUpNextSort())
        XCTAssertEqual(model.queue.map(\.id), reversed)
    }

    func testRemovingPlayedTracksAfterASortShowsTheRemovalResultInsteadOfTheSortResult() {
        let model = makeModel()
        XCTAssertTrue(model.markPlayed(trackID: long.id))
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertEqual(model.upNextSortStatusText, "Reversed Up Next (4 tracks)")
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 1)
        XCTAssertNil(model.upNextSortStatusText)
        XCTAssertEqual(model.queuePlayedRemovalStatusText, "Removed 1 played track from the queue")
    }

    func testRemovingPlayedTracksWithNothingPlayedAfterASortShowsTheRemovalMessage() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .shortestFirst))
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 0)
        XCTAssertNil(model.upNextSortStatusText)
        XCTAssertEqual(model.queuePlayedRemovalStatusText, "There are no played tracks to remove from the queue")
    }

    func testSavingTheQueueAfterASortShowsTheSaveResultInsteadOfTheSortResult() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertNotNil(model.saveQueueAsPlaylist(named: "Evening"))
        XCTAssertNil(model.upNextSortStatusText)
        XCTAssertEqual(model.queuePlaylistStatusText, "Saved the queue as Evening with 6 tracks")
    }

    func testSortingAfterRemovingPlayedTracksShowsTheSortResultInsteadOfTheRemovalResult() {
        let model = makeModel()
        XCTAssertTrue(model.markPlayed(trackID: long.id))
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 1)
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertNil(model.queuePlayedRemovalStatusText)
        XCTAssertEqual(model.upNextSortStatusText, "Reversed Up Next (3 tracks)")
    }

    func testSortingAfterSavingTheQueueShowsTheSortResultInsteadOfTheSaveResult() {
        let model = makeModel()
        XCTAssertNotNil(model.saveQueueAsPlaylist(named: "Evening"))
        XCTAssertTrue(model.sortUpNext(by: .longestFirst))
        XCTAssertNil(model.queuePlaylistStatusText)
        XCTAssertEqual(model.upNextSortStatusText, "Sorted Up Next by longest first (4 tracks)")
    }

    func testUndoingASortAfterASaveAttemptKeepsTheSortUndoResultVisible() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertTrue(model.undoUpNextSort())
        XCTAssertNil(model.saveQueueAsPlaylist(named: "   "))
        XCTAssertNil(model.upNextSortStatusText)
        XCTAssertEqual(model.queuePlaylistStatusText, "Enter a playlist name")
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertTrue(model.undoUpNextSort())
        XCTAssertNil(model.queuePlaylistStatusText)
        XCTAssertEqual(model.upNextSortStatusText, "Restored the previous Up Next order")
    }
}
