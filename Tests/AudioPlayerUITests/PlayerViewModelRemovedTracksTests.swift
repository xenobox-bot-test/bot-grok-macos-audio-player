import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRemovedTracksTests: XCTestCase {
    private let one = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Brief", duration: 600, kind: .podcast)
    private let two = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Brief", duration: 600, kind: .podcast)
    private let three = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Episode Three", album: "Daily Brief", duration: 600, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 200, kind: .music)

    private func makeModel(
        store: InMemoryRemovedTracksStore = InMemoryRemovedTracksStore(),
        queue: [AudioTrack]? = nil
    ) -> PlayerViewModel {
        let list = [one, two, three, song]
        let controller = PlaybackController(playlist: Playlist(tracks: queue ?? list), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: list, controller: controller, removedTracksStore: store)
    }

    func testDefaultsAndEmptyHistory() {
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        XCTAssertEqual(model.removedTracksLog, .standard)
        XCTAssertEqual(model.removedTracksButtonTitle, "Removed Tracks")
        XCTAssertFalse(model.canClearRemovedTracks)
        XCTAssertFalse(model.canRestoreLastRemovedTrack)
        XCTAssertFalse(model.restoreLastRemovedTrack())
        XCTAssertEqual(model.removedTracksErrorText, "No removed tracks to restore")
        XCTAssertEqual(model.clearRemovedTracks(), 0)
    }

    func testLoadsPersistedHistoryAndRecoveryWarning() {
        let record = RemovedTrackRecord(track: two, source: .queue, index: 1)
        let store = InMemoryRemovedTracksStore(
            log: RemovedTracksLog(records: [record]),
            simulatedRecoveryWarning: "Removed Tracks history was corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertEqual(model.removedTrackRecords.map(\.title), ["Episode Two"])
        XCTAssertEqual(model.removedTracksButtonTitle, "Removed Tracks (1)")
        XCTAssertEqual(model.removedTracksRecoveryWarningText, "Removed Tracks history was corrupted and reset.")
        model.dismissRemovedTracksRecoveryWarning()
        XCTAssertNil(model.removedTracksRecoveryWarningText)
    }

    func testQueueRemovalIsRecordedAndRestoredToOriginalPosition() {
        let store = InMemoryRemovedTracksStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.removeFromQueue(trackID: two.id))
        XCTAssertEqual(model.queue.map(\.id), [one.id, three.id, song.id])
        XCTAssertEqual(model.removedTrackRecords.map(\.title), ["Episode Two"])
        XCTAssertEqual(model.removedTrackRecords.first?.source, .queue)
        XCTAssertEqual(model.removedTrackRecords.first?.index, 1)
        XCTAssertEqual(store.savedLog.records.count, 1)
        XCTAssertEqual(model.removedTrackRowDetail(model.removedTrackRecords[0]), "From Queue, position 2, Daily Brief, 10:00")

        let recordID = model.removedTrackRecords[0].id
        XCTAssertTrue(model.restoreRemovedTrack(recordID))
        XCTAssertEqual(model.queue.map(\.id), [one.id, two.id, three.id, song.id])
        XCTAssertTrue(model.removedTrackRecords.isEmpty)
        XCTAssertEqual(model.removedTracksStatusText, "Restored Episode Two to the queue")
        XCTAssertTrue(store.savedLog.records.isEmpty)
        XCTAssertFalse(model.restoreRemovedTrack(recordID))
        XCTAssertEqual(model.removedTracksErrorText, "That removed track is no longer in the history")
    }

    func testRestoreToEndWhenOriginalPositionIsOff() {
        let model = makeModel()
        model.removeFromQueue(trackID: one.id)
        XCTAssertTrue(model.setRemovedTracksRestoresToOriginalPosition(false))
        XCTAssertFalse(model.setRemovedTracksRestoresToOriginalPosition(false))
        XCTAssertTrue(model.restoreLastRemovedTrack())
        XCTAssertEqual(model.queue.map(\.id), [two.id, three.id, song.id, one.id])
    }

    func testLibraryRemovalIsRecordedAndRestoredToOriginalIndex() {
        let model = makeModel(queue: [])
        XCTAssertTrue(model.removeFromLibrary(trackID: two.id))
        XCTAssertEqual(model.library.map(\.id), [one.id, three.id, song.id])
        XCTAssertEqual(model.removedTrackRecords.first?.source, .library)
        XCTAssertEqual(model.removedTrackRecords.first?.index, 1)
        XCTAssertTrue(model.restoreLastRemovedTrack())
        XCTAssertEqual(model.library.map(\.id), [one.id, two.id, three.id, song.id])
        XCTAssertEqual(model.removedTracksStatusText, "Restored Episode Two to the library")
    }

    func testClearingUpNextRecordsEachRemovedTrack() {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: one.id))
        XCTAssertEqual(model.clearUpNext(), 3)
        XCTAssertEqual(Set(model.removedTrackRecords.map(\.title)), ["Episode Two", "Episode Three", "Song"])
        XCTAssertTrue(model.removedTrackRecords.allSatisfy { $0.source == .queue })
        XCTAssertEqual(model.restoreVisibleRemovedTracks(), 3)
        XCTAssertEqual(Set(model.queue.map(\.id)), Set([one.id, two.id, three.id, song.id]))
        XCTAssertTrue(model.removedTrackRecords.isEmpty)
    }

    func testAlreadyPresentTrackIsNotRestoredTwice() {
        let model = makeModel()
        model.removeFromQueue(trackID: two.id)
        let record = model.removedTrackRecords[0]
        XCTAssertTrue(model.enqueueFromLibrary(trackID: two.id))
        XCTAssertTrue(model.removedTrackIsPresent(record))
        XCTAssertFalse(model.restoreRemovedTrack(record.id))
        XCTAssertEqual(model.removedTracksErrorText, "Episode Two is already in the queue")
        XCTAssertEqual(model.removedTrackRecords.count, 1)
        XCTAssertTrue(model.forgetRemovedTrack(record.id))
        XCTAssertTrue(model.removedTrackRecords.isEmpty)
        XCTAssertEqual(model.removedTracksStatusText, "Forgot Episode Two")
        XCTAssertFalse(model.forgetRemovedTrack(record.id))
    }

    func testRecordingOptionsSearchAndFilters() {
        let model = makeModel()
        XCTAssertTrue(model.setRemovedTracksRecordsQueueRemovals(false))
        model.removeFromQueue(trackID: two.id)
        XCTAssertTrue(model.removedTrackRecords.isEmpty)
        model.removeFromLibrary(trackID: song.id)
        XCTAssertEqual(model.removedTrackRecords.map(\.title), ["Song"])
        XCTAssertTrue(model.setRemovedTracksRecordingEnabled(false))
        model.removeFromLibrary(trackID: three.id)
        XCTAssertEqual(model.removedTrackRecords.map(\.title), ["Song"])

        model.removedTracksSearchText = "song"
        XCTAssertEqual(model.visibleRemovedTrackRecords.count, 1)
        model.removedTracksSearchText = "nothing"
        XCTAssertTrue(model.visibleRemovedTrackRecords.isEmpty)
        model.removedTracksSearchText = ""
        model.removedTracksSourceFilter = .queue
        XCTAssertTrue(model.visibleRemovedTrackRecords.isEmpty)
        model.removedTracksSourceFilter = .library
        XCTAssertEqual(model.visibleRemovedTrackRecords.count, 1)
    }

    func testHistoryLimitClearAndResetKeepHistoryRules() {
        let store = InMemoryRemovedTracksStore()
        let model = makeModel(store: store)
        model.removeFromQueue(trackID: one.id)
        model.removeFromQueue(trackID: two.id)
        XCTAssertTrue(model.setRemovedTracksHistoryLimit(20))
        XCTAssertFalse(model.setRemovedTracksHistoryLimit(20))
        XCTAssertEqual(model.removedTracksLog.historyLimit, 20)
        model.presentRemovedTracks()
        XCTAssertTrue(model.isRemovedTracksPresented)
        model.closeRemovedTracks()
        XCTAssertFalse(model.isRemovedTracksPresented)
        XCTAssertEqual(model.clearRemovedTracks(), 2)
        XCTAssertEqual(model.removedTracksStatusText, "Cleared 2 removed tracks")
        XCTAssertTrue(store.savedLog.records.isEmpty)
        model.setRemovedTracksRecordingEnabled(false)
        XCTAssertTrue(model.resetRemovedTracksSettings())
        XCTAssertTrue(model.removedTracksLog.isRecordingEnabled)
        XCTAssertEqual(model.removedTracksLog.historyLimit, 50)
        XCTAssertEqual(model.removedTracksStatusText, "Removed Tracks settings reset to defaults")
    }
}
