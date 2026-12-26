import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class QueuePlayedRemovalStubEngine: AudioEngine {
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
final class PlayerViewModelQueuePlayedRemovalTests: XCTestCase {
    private var engine = QueuePlayedRemovalStubEngine()
    private let first = AudioTrack(url: URL(fileURLWithPath: "/queue/played-one.mp3"), title: "Episode One", album: "Daily Brief", duration: 600, kind: .podcast)
    private let second = AudioTrack(url: URL(fileURLWithPath: "/queue/played-two.mp3"), title: "Episode Two", album: "Daily Brief", duration: 600, kind: .podcast)
    private let third = AudioTrack(url: URL(fileURLWithPath: "/queue/played-three.mp3"), title: "Episode Three", album: "Daily Brief", duration: 600, kind: .podcast)
    private let fourth = AudioTrack(url: URL(fileURLWithPath: "/queue/played-four.mp3"), title: "Episode Four", album: "Daily Brief", duration: 600, kind: .podcast)

    private func makeModel(inLibrary: Bool = true, currentIndex: Int = 1) -> PlayerViewModel {
        engine = QueuePlayedRemovalStubEngine()
        let tracks = [first, second, third, fourth]
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[currentIndex].id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: inLibrary ? tracks : [], controller: controller)
        _ = controller.loadCurrentTrack()
        return model
    }

    func testButtonIsDisabledWhenNoQueueTrackIsPlayed() {
        let model = makeModel()
        XCTAssertFalse(model.canRemovePlayedTracksFromQueue)
        XCTAssertEqual(model.removePlayedFromQueueButtonTitle, "Remove Played")
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 0)
        XCTAssertEqual(model.queue.count, 4)
        XCTAssertEqual(model.queuePlayedRemovalStatusText, "There are no played tracks to remove from the queue")
    }

    func testRemovesPlayedTracksBeforeAndAfterTheCurrentTrack() {
        let model = makeModel()
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertTrue(model.markPlayed(trackID: fourth.id))
        XCTAssertEqual(model.playedQueueTrackIDs, [first.id, fourth.id])
        XCTAssertEqual(model.removePlayedFromQueueButtonTitle, "Remove Played (2)")
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 2)
        XCTAssertEqual(model.queue.map(\.id), [second.id, third.id])
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertEqual(model.queuePlayedRemovalStatusText, "Removed 2 played tracks from the queue")
        XCTAssertFalse(model.canRemovePlayedTracksFromQueue)
    }

    func testKeepsTheCurrentTrackEvenWhenItIsPlayed() {
        let model = makeModel()
        XCTAssertTrue(model.markPlayed(trackID: second.id))
        XCTAssertFalse(model.canRemovePlayedTracksFromQueue)
        model.togglePlayPause()
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 0)
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertTrue(model.isPlaying)
    }

    func testRemovingPlayedTracksKeepsPlaybackRunning() {
        let model = makeModel()
        model.togglePlayPause()
        engine.currentTime = 90
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 1)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertEqual(engine.currentTime, 90)
    }

    func testSingleRemovalUsesSingularStatusText() {
        let model = makeModel()
        XCTAssertTrue(model.markPlayed(trackID: third.id))
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 1)
        XCTAssertEqual(model.queuePlayedRemovalStatusText, "Removed 1 played track from the queue")
    }

    func testUndoRestoresRemovedTracksAtTheirOriginalPositions() {
        let model = makeModel()
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertTrue(model.markPlayed(trackID: third.id))
        XCTAssertFalse(model.canUndoRemovePlayedTracksFromQueue)
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 2)
        XCTAssertTrue(model.canUndoRemovePlayedTracksFromQueue)
        XCTAssertEqual(model.undoRemovePlayedFromQueueButtonTitle, "Undo Remove Played (2)")
        XCTAssertTrue(model.undoRemovePlayedTracksFromQueue())
        XCTAssertEqual(model.queue.map(\.id), [first.id, second.id, third.id, fourth.id])
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertEqual(model.listeningStatus(for: first.id), .played)
        XCTAssertEqual(model.listeningStatus(for: third.id), .played)
        XCTAssertFalse(model.canUndoRemovePlayedTracksFromQueue)
        XCTAssertEqual(model.queuePlayedRemovalStatusText, "Restored 2 played tracks to the queue")
    }

    func testUndoRestoresPlayedStatusOfTracksThatWereOnlyInTheQueue() {
        let model = makeModel(inLibrary: false)
        XCTAssertTrue(model.markPlayed(trackID: fourth.id))
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 1)
        XCTAssertTrue(model.undoRemovePlayedTracksFromQueue())
        XCTAssertEqual(model.queue.map(\.id), [first.id, second.id, third.id, fourth.id])
        XCTAssertEqual(model.listeningStatus(for: fourth.id), .played)
        XCTAssertTrue(model.canRemovePlayedTracksFromQueue)
    }

    func testUndoIsUnavailableAfterTheQueueChangesAgain() {
        let model = makeModel()
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 1)
        XCTAssertTrue(model.removeFromQueue(trackID: fourth.id))
        XCTAssertFalse(model.canUndoRemovePlayedTracksFromQueue)
        XCTAssertFalse(model.undoRemovePlayedTracksFromQueue())
    }

    func testRemovedPlayedTracksAppearInRemovedTracks() {
        let model = makeModel()
        let before = model.removedTracksLog.records.count
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertEqual(model.removePlayedTracksFromQueue(), 1)
        XCTAssertEqual(model.removedTracksLog.records.count, before + 1)
        XCTAssertTrue(model.removedTracksLog.records.contains { $0.trackID == first.id })
    }

    func testHelpExplainsWhatWillBeRemoved() {
        let model = makeModel()
        XCTAssertEqual(model.removePlayedFromQueueHelp, "There are no played tracks in the queue besides the one playing")
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertEqual(model.removePlayedFromQueueHelp, "Remove 1 played track from the queue and keep the track playing")
        XCTAssertTrue(model.markPlayed(trackID: third.id))
        XCTAssertEqual(model.removePlayedFromQueueHelp, "Remove 2 played tracks from the queue and keep the track playing")
    }
}
