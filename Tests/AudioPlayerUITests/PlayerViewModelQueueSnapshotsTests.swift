import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class QueueSnapshotStubEngine: AudioEngine {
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
final class PlayerViewModelQueueSnapshotsTests: XCTestCase {
    private var engine: QueueSnapshotStubEngine!
    private var store: InMemoryQueueSnapshotStore!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var third: AudioTrack!

    override func setUp() async throws {
        engine = QueueSnapshotStubEngine()
        store = InMemoryQueueSnapshotStore()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/ep1.mp3"), title: "Episode 1", artist: "Daily Tech", duration: 600, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/ep2.mp3"), title: "Episode 2", artist: "Daily Tech", duration: 480, kind: .podcast)
        third = AudioTrack(url: URL(fileURLWithPath: "/lib/ep3.mp3"), title: "Episode 3", artist: "History", duration: 300, kind: .podcast)
    }

    private func makeModel(queue: [AudioTrack]? = nil, library: [AudioTrack]? = nil) -> PlayerViewModel {
        let queueTracks = queue ?? [first!, second!]
        let libraryTracks = library ?? [first!, second!, third!]
        let controller = PlaybackController(
            playlist: Playlist(tracks: queueTracks, currentTrackID: queueTracks.first?.id),
            engine: engine
        )
        return PlayerViewModel(
            library: libraryTracks,
            controller: controller,
            queueSnapshotStore: store
        )
    }

    func testCaptureAndRestoreReplaceRestoresOrderTrackAndPosition() {
        let model = makeModel()
        XCTAssertTrue(model.selectQueueTrack(id: second.id))
        XCTAssertTrue(model.seek(to: 145))

        let savedID = model.captureQueueSnapshot(name: "Tech Deep Dive", note: "Midway through Ep 2")
        XCTAssertNotNil(savedID)
        XCTAssertEqual(store.saveCount, 1)

        model.controller.setPlaylist(Playlist(tracks: [third], currentTrackID: third.id))
        XCTAssertEqual(model.queue.map(\.id), [third.id])

        XCTAssertTrue(model.restoreQueueSnapshot(id: savedID!, mode: .replaceQueue))
        XCTAssertEqual(model.queue.map(\.id), [first.id, second.id])
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertEqual(model.currentTime, 145, accuracy: 0.5)
    }

    func testRestoreAppendAddsSnapshotTracksWithoutRemovingCurrentQueue() {
        let model = makeModel(queue: [first, second])
        let savedID = model.captureQueueSnapshot(name: "Backlog")
        XCTAssertNotNil(savedID)

        model.controller.setPlaylist(Playlist(tracks: [third], currentTrackID: third.id))
        XCTAssertTrue(model.restoreQueueSnapshot(id: savedID!, mode: .appendToQueue))
        XCTAssertEqual(model.queue.map(\.id), [third.id, first.id, second.id])
    }

    func testRestoreFailsWhenAllTracksAreMissingFromLibrary() {
        let removedTrack = AudioTrack(url: URL(fileURLWithPath: "/lib/gone.mp3"), title: "Gone", duration: 120, kind: .podcast)
        let preloaded = QueueSnapshot(name: "Old", entries: [QueueSnapshotEntry(track: removedTrack)])
        store = InMemoryQueueSnapshotStore(snapshots: [preloaded])
        let model = makeModel(queue: [first], library: [first])

        XCTAssertFalse(model.restoreQueueSnapshot(id: preloaded.id, mode: .replaceQueue))
        XCTAssertEqual(model.queueSnapshotErrorText, QueueSnapshotError.noAvailableTracks.message)
    }

    func testRenameDeleteAndRecoveryWarningHandling() {
        store = InMemoryQueueSnapshotStore(simulatedRecoveryWarning: "Recovered from corrupt file")
        let model = makeModel()
        XCTAssertEqual(model.queueSnapshotRecoveryWarningText, "Recovered from corrupt file")
        model.dismissQueueSnapshotRecoveryWarning()
        XCTAssertNil(model.queueSnapshotRecoveryWarningText)

        let id = model.captureQueueSnapshot(name: "Walk")!
        XCTAssertTrue(model.updateQueueSnapshot(id: id, name: "Long Walk", note: "Updated"))
        XCTAssertEqual(model.queueSnapshots.first?.name, "Long Walk")
        XCTAssertEqual(model.queueSnapshots.first?.note, "Updated")

        XCTAssertTrue(model.deleteQueueSnapshot(id: id))
        XCTAssertTrue(model.queueSnapshots.isEmpty)
    }

    func testQueueSnapshotsViewBuilds() {
        let model = makeModel()
        _ = model.captureQueueSnapshot(name: "Commute", note: "Morning")
        let view = QueueSnapshotsView(model: model, onClose: {})
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 500)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 600)
    }
}
