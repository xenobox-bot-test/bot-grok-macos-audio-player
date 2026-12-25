import XCTest
@testable import AudioPlayerCore

@MainActor
final class ShuffleAndRepeatTests: XCTestCase {
    private var engine: MockAudioEngine!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        engine = MockAudioEngine()
        tracks = ["a", "b", "c", "d"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func makeController(startIndex: Int = 0) -> PlaybackController {
        PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: tracks[startIndex].id), engine: engine)
    }

    func testModesStartOffAndShuffleStartsDisabled() {
        let controller = makeController()
        XCTAssertEqual(controller.repeatMode, .off)
        XCTAssertFalse(controller.isShuffleEnabled)
        XCTAssertTrue(controller.shuffleOrder.isEmpty)
    }

    func testCycleRepeatModeGoesOffAllOneAndBackToOff() {
        let controller = makeController()
        controller.cycleRepeatMode()
        XCTAssertEqual(controller.repeatMode, .all)
        controller.cycleRepeatMode()
        XCTAssertEqual(controller.repeatMode, .one)
        controller.cycleRepeatMode()
        XCTAssertEqual(controller.repeatMode, .off)
        XCTAssertEqual(RepeatMode.one.symbolName, "repeat.1")
        XCTAssertEqual(RepeatMode.all.title, "Repeat All")
    }

    func testRepeatOffStopsAtEndOfQueueWhenTrackFinishes() {
        let controller = makeController(startIndex: 3)
        controller.play()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, tracks[3])
        XCTAssertEqual(controller.state, .stopped)
    }

    func testRepeatOffKeepsFinishedTrackStoppedWhenNextTrackExists() {
        let controller = makeController()
        controller.play()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, tracks[0])
        XCTAssertEqual(controller.state, .stopped)
    }

    func testRepeatAllAdvancesToNextTrackAndKeepsPlayingWhenTrackFinishes() {
        let controller = makeController()
        controller.setRepeatMode(.all)
        controller.play()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, tracks[1])
        XCTAssertEqual(controller.state, .playing)
        XCTAssertTrue(engine.isPlaying)
    }

    func testRepeatAllWrapsFromLastTrackToFirstWhenTrackFinishes() {
        let controller = makeController(startIndex: 3)
        controller.setRepeatMode(.all)
        controller.play()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, tracks[0])
        XCTAssertTrue(controller.isPlaying)
    }

    func testRepeatAllWrapsNextAndPreviousButtons() {
        let controller = makeController(startIndex: 3)
        controller.setRepeatMode(.all)
        XCTAssertEqual(controller.next(), .moved(tracks[0]))
        XCTAssertEqual(controller.previous(), .moved(tracks[3]))
        controller.setRepeatMode(.off)
        XCTAssertEqual(controller.next(), .reachedBoundary)
    }

    func testRepeatOneReplaysSameTrackWhenItFinishes() {
        let controller = makeController(startIndex: 1)
        controller.setRepeatMode(.one)
        controller.play()
        engine.currentTime = 100
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, tracks[1])
        XCTAssertEqual(controller.state, .playing)
        XCTAssertEqual(controller.currentTime, 0)
    }

    func testRepeatOneStillLetsNextButtonMoveToFollowingTrack() {
        let controller = makeController()
        controller.setRepeatMode(.one)
        controller.play()
        XCTAssertEqual(controller.next(), .moved(tracks[1]))
        XCTAssertTrue(controller.isPlaying)
    }

    func testEndOfTrackSleepTimerStopsPlaybackEvenWithRepeatAll() {
        let controller = makeController()
        controller.setRepeatMode(.all)
        controller.play()
        controller.startSleepTimerAtEndOfTrack()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, tracks[0])
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testFinishWhilePausedDoesNotAdvanceInRepeatAll() {
        let controller = makeController()
        controller.setRepeatMode(.all)
        controller.loadCurrentTrack()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, tracks[0])
        XCTAssertEqual(controller.state, .paused)
    }

    func testShuffleOrderStartsAtCurrentTrackAndContainsEveryTrackOnce() {
        var generator = SeededGenerator(seed: 7)
        var order = ShuffleOrder()
        let ids = tracks.map(\.id)
        order.rebuild(trackIDs: ids, startingAt: ids[2], using: &generator)
        XCTAssertEqual(order.current, ids[2])
        XCTAssertEqual(Set(order.order), Set(ids))
        XCTAssertEqual(order.order.count, ids.count)
    }

    func testShuffleOrderSynchronizeDropsRemovedTracksAndAppendsNewOnes() {
        var order = ShuffleOrder()
        let ids = tracks.map(\.id)
        order.rebuild(trackIDs: ids, startingAt: ids[0])
        let newID = UUID()
        order.synchronize(trackIDs: [ids[0], ids[2], newID], currentID: ids[2])
        XCTAssertEqual(Set(order.order), Set([ids[0], ids[2], newID]))
        XCTAssertEqual(order.current, ids[2])
        XCTAssertEqual(order.order.last, newID)
    }

    func testEnablingShuffleVisitsEveryTrackBeforeStoppingWhenRepeatIsOff() {
        let controller = makeController(startIndex: 2)
        controller.setShuffleEnabled(true)
        XCTAssertEqual(controller.shuffleOrder.current, tracks[2].id)
        var visited = [controller.currentTrack!.id]
        controller.play()
        for _ in 0..<3 {
            controller.trackDidFinish()
            XCTAssertTrue(controller.isPlaying)
            visited.append(controller.currentTrack!.id)
        }
        XCTAssertEqual(Set(visited), Set(tracks.map(\.id)))
        XCTAssertEqual(visited, controller.shuffleOrder.order)
        controller.trackDidFinish()
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertEqual(controller.currentTrack?.id, visited.last)
    }

    func testShuffleWithRepeatAllWrapsToStartOfShuffleOrder() {
        let controller = makeController()
        controller.setShuffleEnabled(true)
        controller.setRepeatMode(.all)
        let order = controller.shuffleOrder.order
        controller.play()
        for _ in 0..<tracks.count {
            controller.trackDidFinish()
        }
        XCTAssertEqual(controller.currentTrack?.id, order[0])
        XCTAssertTrue(controller.isPlaying)
    }

    func testShufflePreviousReturnsToTrackPlayedBeforeInShuffleOrder() {
        let controller = makeController()
        controller.setShuffleEnabled(true)
        let first = controller.currentTrack
        XCTAssertNotEqual(controller.next(), .reachedBoundary)
        let second = controller.currentTrack
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(controller.previous(), .moved(first!))
        XCTAssertEqual(controller.previous(), .reachedBoundary)
    }

    func testShuffleFollowsQueueChangesWhenTrackIsAdded() {
        let controller = makeController()
        controller.setShuffleEnabled(true)
        let extra = AudioTrack(url: URL(fileURLWithPath: "/lib/e.mp3"), duration: 100)
        XCTAssertTrue(controller.enqueue(extra))
        var visited = Set([controller.currentTrack!.id])
        for _ in 0..<4 {
            guard case .moved(let track) = controller.next() else { break }
            visited.insert(track.id)
        }
        XCTAssertTrue(visited.contains(extra.id))
        XCTAssertEqual(visited.count, 5)
    }

    func testDisablingShuffleRestoresQueueOrderForNext() {
        let controller = makeController()
        controller.setShuffleEnabled(true)
        controller.toggleShuffle()
        XCTAssertFalse(controller.isShuffleEnabled)
        XCTAssertTrue(controller.shuffleOrder.isEmpty)
        XCTAssertEqual(controller.next(), .moved(tracks[1]))
    }

    func testRepeatOneWithShuffleReplaysCurrentTrackOnFinish() {
        let controller = makeController(startIndex: 1)
        controller.setShuffleEnabled(true)
        controller.setRepeatMode(.one)
        controller.play()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, tracks[1])
        XCTAssertTrue(controller.isPlaying)
    }
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
