import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionFilteredBulkActionEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-filtered-bulk-edge-\(UUID().uuidString)")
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

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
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
        model.select(section: .failed)
        return (model, bad, notes, gone, good)
    }

    func testMissingFilterRemoveDropsOnlyMissingTrack() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .missing
        XCTAssertEqual(model.removeFilteredFailedTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == gone.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
    }

    func testSecondFilteredRemoveRemovesNothing() throws {
        let (model, bad, notes, _, _) = try failMixedTracks()
        model.failedTrackFilter = .unsupported
        XCTAssertEqual(model.removeFilteredFailedTracks(), 1)
        XCTAssertEqual(model.removeFilteredFailedTracks(), 0)
        XCTAssertFalse(model.canRemoveFilteredFailedTracks)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
    }

    func testFilteredRetryOfStillBrokenTrackKeepsOtherReasonsFailed() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.retryFilteredFailedTracks(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertEqual(model.filteredFailedTrackIDs, [bad.id])
    }

    func testFilteredRemoveKeepsRemainingLibraryOrder() throws {
        let (model, bad, notes, gone, good) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.removeFilteredFailedTracks(), 1)
        XCTAssertEqual(model.library.map(\.id), [notes.id, gone.id, good.id])
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testDismissingBannerKeepsFilteredRemoveAvailable() throws {
        let (model, _, notes, _, _) = try failMixedTracks()
        model.dismissErrorBanner()
        model.failedTrackFilter = .unsupported
        XCTAssertTrue(model.canRemoveFilteredFailedTracks)
        XCTAssertEqual(model.removeFilteredFailedTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == notes.id }))
    }

    func testClearedFailureIsExcludedFromFilteredRemove() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.filteredFailedTrackCount, 0)
        XCTAssertEqual(model.removeFilteredFailedTracks(), 0)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testQueueOnlyFailedTrackRetrySucceedsWhenRepaired() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: notes.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == notes.id }))
        model.select(section: .failed)
        model.failedTrackFilter = .unsupported
        try SilentWAV.data(duration: 1).write(to: notes.url)
        XCTAssertEqual(model.retryFilteredFailedTracks(), 1)
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == notes.id }))
    }

    func testFilteredRemoveEmptiesMatchingReasonAndRenders() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        XCTAssertEqual(model.removeFilteredFailedTracks(), 1)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        model.failedTrackFilter = .all
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), Set([notes.id, gone.id]))
        render(LibraryTrackListView(model: model))
    }
}
