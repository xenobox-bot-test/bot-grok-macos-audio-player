import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryFilteredBulkActionEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-filtered-bulk-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func goodWAV(_ name: String) throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: 2).write(to: url)
        return AudioTrack(url: url, duration: 2)
    }

    private func broken(_ name: String, ext: String = "wav") throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension(ext)
        try Data("broken".utf8).write(to: url)
        return AudioTrack(url: url)
    }

    private func missing(_ name: String) -> AudioTrack {
        AudioTrack(url: directory.appendingPathComponent(name).appendingPathExtension("mp3"))
    }

    private func makeModel(_ list: [AudioTrack]) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list.first?.id),
            engine: AVFoundationAudioEngine()
        )
        return PlayerViewModel(library: list, controller: controller)
    }

    private func render<V: View>(_ view: V, width: CGFloat = 520, height: CGFloat = 320) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func failMixedTracks() throws -> (PlayerViewModel, AudioTrack, AudioTrack, AudioTrack, AudioTrack) {
        let bad = try broken("bad")
        let notes = try broken("notes", ext: "txt")
        let gone = missing("gone")
        let good = try goodWAV("good")
        let model = makeModel([bad, notes, gone, good])
        model.playWithRecovery()
        return (model, bad, notes, gone, good)
    }

    func testMissingHistoryFilterRemoveDropsOnlyMissingTrack() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.removeFilteredErrorHistoryTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == gone.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
    }

    func testSecondFilteredHistoryRemoveRemovesNothing() throws {
        let (model, bad, notes, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.removeFilteredErrorHistoryTracks(), 1)
        XCTAssertEqual(model.removeFilteredErrorHistoryTracks(), 0)
        XCTAssertFalse(model.canRemoveFilteredErrorHistoryTracks)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.library.contains(where: { $0.id == notes.id }))
    }

    func testFilteredHistoryRetryOfStillBrokenTrackKeepsOtherReasonsFailed() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.retryFilteredErrorHistoryTracks(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertEqual(model.filteredErrorHistoryTrackIDs, [bad.id])
    }

    func testFilteredHistoryRemoveKeepsRemainingLibraryOrder() throws {
        let (model, bad, notes, gone, good) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.removeFilteredErrorHistoryTracks(), 1)
        XCTAssertEqual(model.library.map(\.id), [notes.id, gone.id, good.id])
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testDismissingBannerKeepsFilteredHistoryClearAvailable() throws {
        let (model, _, notes, _, _) = try failMixedTracks()
        model.dismissErrorBanner()
        model.errorHistoryFilter = .unsupported
        XCTAssertTrue(model.canClearFilteredErrorHistoryMarks)
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
    }

    func testClearedFailureIsExcludedFromFilteredHistoryRemove() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.filteredErrorHistoryTrackCount, 0)
        XCTAssertEqual(model.removeFilteredErrorHistoryTracks(), 0)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testFailureRemovedFromLibraryAndQueueIsExcludedFromFilteredHistoryClear() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        model.errorHistoryFilter = .all
        XCTAssertEqual(Set(model.filteredErrorHistoryTrackIDs), Set([notes.id, gone.id]))
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 2)
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertFalse(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testSecondFilteredHistoryClearClearsNothingAndRenders() throws {
        let (model, bad, notes, gone, good) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 1)
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 0)
        XCTAssertFalse(model.canClearFilteredErrorHistoryMarks)
        XCTAssertEqual(model.library.map(\.id), [bad.id, notes.id, gone.id, good.id])
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
        render(PlaybackErrorHistoryList(model: model))
    }
}
