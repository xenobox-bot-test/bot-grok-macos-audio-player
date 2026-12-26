import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class UpNextShuffleStubEngine: AudioEngine {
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

private struct UpNextShuffleTestGenerator: RandomNumberGenerator {
    var state: UInt64 = 42

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

@MainActor
final class PlayerViewModelUpNextShuffleTests: XCTestCase {
    private var engine = UpNextShuffleStubEngine()
    private let earlier = AudioTrack(url: URL(fileURLWithPath: "/queue/earlier.mp3"), title: "Earlier Episode", album: "Daily Brief", duration: 1500, kind: .podcast)
    private let current = AudioTrack(url: URL(fileURLWithPath: "/queue/current.mp3"), title: "Current Episode", album: "Daily Brief", duration: 600, kind: .podcast)
    private let long = AudioTrack(url: URL(fileURLWithPath: "/queue/long.mp3"), title: "Long Interview", album: "Daily Brief", duration: 3600, kind: .podcast)
    private let short = AudioTrack(url: URL(fileURLWithPath: "/queue/short.mp3"), title: "Short Update", album: "Daily Brief", duration: 300, kind: .podcast)
    private let medium = AudioTrack(url: URL(fileURLWithPath: "/queue/medium.mp3"), title: "Medium Talk", album: "Daily Brief", duration: 1200, kind: .podcast)
    private let last = AudioTrack(url: URL(fileURLWithPath: "/queue/last.mp3"), title: "Last Talk", album: "Daily Brief", duration: 1200, kind: .podcast)

    private func makeModel(currentIndex: Int? = 1) -> PlayerViewModel {
        engine = UpNextShuffleStubEngine()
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

    func testButtonIsAvailableWhenUpNextHasTwoOrMoreTracks() {
        let model = makeModel()
        XCTAssertTrue(model.canShuffleUpNext)
        XCTAssertEqual(model.shuffleUpNextHelp, "Shuffle the 4 tracks in Up Next without changing the track playing")
        XCTAssertFalse(model.canUndoUpNextShuffle)
    }

    func testButtonIsDisabledWithFewerThanTwoUpcomingTracks() {
        let model = makeModel(currentIndex: 5)
        XCTAssertFalse(model.canShuffleUpNext)
        XCTAssertFalse(model.shuffleUpNext())
        XCTAssertEqual(model.upNextShuffleStatusText, "Up Next needs at least two tracks to shuffle")
        XCTAssertEqual(model.queue.map(\.id), [earlier.id, current.id, long.id, short.id, medium.id, last.id])
    }

    func testShuffleReordersUpNextAndKeepsTheCurrentAndEarlierTracks() {
        let model = makeModel()
        let before = model.upNextTracks.map(\.id)
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertNotEqual(model.upNextTracks.map(\.id), before)
        XCTAssertEqual(Set(model.upNextTracks.map(\.id)), Set(before))
        XCTAssertEqual(Array(model.queue.map(\.id).prefix(2)), [earlier.id, current.id])
        XCTAssertEqual(model.currentTrack?.id, current.id)
        XCTAssertEqual(model.upNextShuffleStatusText, "Shuffled Up Next (4 tracks)")
    }

    func testSeededShuffleIsRepeatable() {
        let first = makeModel()
        var firstGenerator = UpNextShuffleTestGenerator()
        XCTAssertTrue(first.shuffleUpNext(using: &firstGenerator))
        let second = makeModel()
        var secondGenerator = UpNextShuffleTestGenerator()
        XCTAssertTrue(second.shuffleUpNext(using: &secondGenerator))
        XCTAssertEqual(first.upNextTracks.map(\.id), second.upNextTracks.map(\.id))
    }

    func testShuffleKeepsPlaybackRunningAtTheSamePosition() {
        let model = makeModel()
        model.togglePlayPause()
        engine.currentTime = 75
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, current.id)
        XCTAssertEqual(engine.currentTime, 75)
    }

    func testShufflesTheWholeQueueWhenNothingIsCurrent() {
        let model = makeModel(currentIndex: nil)
        XCTAssertEqual(model.upNextCount, 6)
        let before = model.queue.map(\.id)
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertNotEqual(model.queue.map(\.id), before)
        XCTAssertEqual(Set(model.queue.map(\.id)), Set(before))
        XCTAssertNil(model.currentTrack)
        XCTAssertEqual(model.upNextShuffleStatusText, "Shuffled Up Next (6 tracks)")
    }

    func testShuffleChangesTheUpcomingShuffleOrder() {
        let model = makeModel()
        model.toggleShuffle()
        let before = model.upNextTracks.map(\.id)
        XCTAssertGreaterThanOrEqual(before.count, 2)
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertNotEqual(model.upNextTracks.map(\.id), before)
        XCTAssertEqual(Set(model.upNextTracks.map(\.id)), Set(before))
        XCTAssertEqual(model.currentTrack?.id, current.id)
    }

    func testUndoRestoresTheOrderBeforeTheShuffle() {
        let model = makeModel()
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertTrue(model.canUndoUpNextShuffle)
        XCTAssertTrue(model.undoUpNextShuffle())
        XCTAssertEqual(model.queue.map(\.id), [earlier.id, current.id, long.id, short.id, medium.id, last.id])
        XCTAssertFalse(model.canUndoUpNextShuffle)
        XCTAssertEqual(model.upNextShuffleStatusText, "Restored the Up Next order from before the shuffle")
    }

    func testUndoRestoresTheShuffleOrderBeforeTheShuffleUpNext() {
        let model = makeModel()
        model.toggleShuffle()
        let before = model.upNextTracks.map(\.id)
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertTrue(model.undoUpNextShuffle())
        XCTAssertEqual(model.upNextTracks.map(\.id), before)
    }

    func testUndoReturnsToTheOrderBeforeTheLatestShuffle() {
        let model = makeModel()
        XCTAssertTrue(model.shuffleUpNext())
        let firstShuffle = model.queue.map(\.id)
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertTrue(model.undoUpNextShuffle())
        XCTAssertEqual(model.queue.map(\.id), firstShuffle)
    }

    func testUndoIsUnavailableAfterUpNextChangesAgain() {
        let model = makeModel()
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertTrue(model.removeFromQueue(trackID: short.id))
        XCTAssertFalse(model.canUndoUpNextShuffle)
        XCTAssertFalse(model.undoUpNextShuffle())
    }

    func testUndoIsUnavailableAfterSortingUpNext() {
        let model = makeModel()
        XCTAssertTrue(model.shuffleUpNext())
        let shuffled = model.upNextTracks.map(\.id)
        let changed = model.sortUpNext(by: .reverse) || model.sortUpNext(by: .shortestFirst)
        XCTAssertTrue(changed)
        XCTAssertNotEqual(model.upNextTracks.map(\.id), shuffled)
        XCTAssertFalse(model.canUndoUpNextShuffle)
    }

    func testSortingAfterAShuffleShowsTheSortResultInsteadOfTheShuffleResult() {
        let model = makeModel()
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertEqual(model.upNextShuffleStatusText, "Shuffled Up Next (4 tracks)")
        XCTAssertTrue(model.sortUpNext(by: .reverse) || model.sortUpNext(by: .shortestFirst) || model.sortUpNext(by: .longestFirst))
        XCTAssertNil(model.upNextShuffleStatusText)
        XCTAssertNotNil(model.upNextSortStatusText)
    }

    func testShufflingAfterASortShowsTheShuffleResultInsteadOfTheSortResult() {
        let model = makeModel()
        XCTAssertTrue(model.sortUpNext(by: .reverse))
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertNil(model.upNextSortStatusText)
        XCTAssertEqual(model.upNextShuffleStatusText, "Shuffled Up Next (4 tracks)")
    }

    func testRemovingPlayedTracksAfterAShuffleShowsTheRemovalMessage() {
        let model = makeModel()
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 0)
        XCTAssertNil(model.upNextShuffleStatusText)
        XCTAssertEqual(model.queuePlayedRemovalStatusText, "There are no played tracks to remove from the queue")
    }

    func testShuffleAfterRemovingPlayedTracksShowsTheShuffleResult() {
        let model = makeModel()
        XCTAssertTrue(model.markPlayed(trackID: long.id))
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 1)
        XCTAssertTrue(model.shuffleUpNext())
        XCTAssertNil(model.queuePlayedRemovalStatusText)
        XCTAssertEqual(model.upNextShuffleStatusText, "Shuffled Up Next (3 tracks)")
    }
}
