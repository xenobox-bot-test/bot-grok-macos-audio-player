import XCTest
@testable import AudioPlayerCore

@MainActor
final class ShuffleQueueRemovalTests: XCTestCase {
    private var engine: MockAudioEngine!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        engine = MockAudioEngine()
        tracks = ["a", "b", "c", "d", "e"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func makeShuffledController(startingAt index: Int) -> PlaybackController {
        let controller = PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: tracks[index].id), engine: engine)
        controller.setShuffleEnabled(true)
        return controller
    }

    private func advanceShuffle(of controller: PlaybackController, steps: Int) {
        for _ in 0..<steps {
            XCTAssertNotEqual(controller.next(), .reachedBoundary)
        }
    }

    func testRemovingPlayingTrackWhileShuffledContinuesWithNextTrackInShuffleOrder() {
        for _ in 0..<20 {
            let controller = makeShuffledController(startingAt: 0)
            let order = controller.shuffleOrder.order
            controller.play()
            XCTAssertTrue(controller.removeFromQueue(id: order[0]))
            XCTAssertEqual(controller.currentTrack?.id, order[1])
            XCTAssertTrue(controller.isPlaying)
            XCTAssertFalse(controller.shuffleOrder.order.contains(order[0]))
            XCTAssertEqual(controller.shuffleOrder.current, order[1])
        }
    }

    func testRemovingPlayingTrackInMiddleOfShuffleOrderContinuesWithFollowingShuffledTrack() {
        let controller = makeShuffledController(startingAt: 2)
        let order = controller.shuffleOrder.order
        advanceShuffle(of: controller, steps: 2)
        controller.play()
        XCTAssertEqual(controller.currentTrack?.id, order[2])
        XCTAssertTrue(controller.removeFromQueue(id: order[2]))
        XCTAssertEqual(controller.currentTrack?.id, order[3])
        XCTAssertTrue(controller.isPlaying)
    }

    func testRemovingLastShuffledTrackWhilePlayingFallsBackToPreviousShuffledTrackWhenRepeatIsOff() {
        let controller = makeShuffledController(startingAt: 1)
        let order = controller.shuffleOrder.order
        advanceShuffle(of: controller, steps: order.count - 1)
        controller.play()
        XCTAssertEqual(controller.currentTrack?.id, order.last)
        XCTAssertTrue(controller.removeFromQueue(id: order.last!))
        XCTAssertEqual(controller.currentTrack?.id, order[order.count - 2])
        XCTAssertTrue(controller.isPlaying)
    }

    func testRemovingLastShuffledTrackWhilePlayingWrapsToFirstShuffledTrackWithRepeatAll() {
        let controller = makeShuffledController(startingAt: 3)
        controller.setRepeatMode(.all)
        let order = controller.shuffleOrder.order
        advanceShuffle(of: controller, steps: order.count - 1)
        controller.play()
        XCTAssertTrue(controller.removeFromQueue(id: order.last!))
        XCTAssertEqual(controller.currentTrack?.id, order[0])
        XCTAssertTrue(controller.isPlaying)
    }

    func testRemovingPausedCurrentTrackWhileShuffledSelectsNextShuffledTrackWithoutPlaying() {
        let controller = makeShuffledController(startingAt: 0)
        let order = controller.shuffleOrder.order
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.removeFromQueue(id: order[0]))
        XCTAssertEqual(controller.currentTrack?.id, order[1])
        XCTAssertFalse(controller.isPlaying)
    }

    func testRemovingOtherTrackWhileShuffledKeepsPlayingTrackAndDropsRemovedFromShuffleOrder() {
        let controller = makeShuffledController(startingAt: 0)
        let order = controller.shuffleOrder.order
        controller.play()
        XCTAssertTrue(controller.removeFromQueue(id: order[3]))
        XCTAssertEqual(controller.currentTrack?.id, order[0])
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(controller.shuffleOrder.order, order.filter { $0 != order[3] })
        XCTAssertEqual(controller.next(), .moved(tracks.first { $0.id == order[1] }!))
    }

    func testRemovingOnlyTrackWhileShuffledLeavesQueueEmpty() {
        let only = tracks[0]
        let controller = PlaybackController(playlist: Playlist(tracks: [only], currentTrackID: only.id), engine: engine)
        controller.setShuffleEnabled(true)
        controller.play()
        XCTAssertTrue(controller.removeFromQueue(id: only.id))
        XCTAssertNil(controller.currentTrack)
        XCTAssertTrue(controller.queue.isEmpty)
        XCTAssertTrue(controller.shuffleOrder.isEmpty)
    }

    func testRemovingPlayingTrackWithoutShuffleStillContinuesWithNextQueueTrack() {
        let controller = PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: tracks[1].id), engine: engine)
        controller.play()
        XCTAssertTrue(controller.removeFromQueue(id: tracks[1].id))
        XCTAssertEqual(controller.currentTrack?.id, tracks[2].id)
        XCTAssertTrue(controller.isPlaying)
    }
}
