import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionClearFilteredEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-clear-filtered-edge-\(UUID().uuidString)")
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

    func testSecondClearFilteredClearsNothing() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .unsupported
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertEqual(model.clearFilteredFailedMarks(), 0)
        XCTAssertFalse(model.canClearFilteredFailedMarks)
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testClearFilteredKeepsLibraryOrder() throws {
        let (model, bad, notes, gone, good) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertEqual(model.library.map(\.id), [bad.id, notes.id, gone.id, good.id])
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testDismissingBannerKeepsClearFilteredAvailable() throws {
        let (model, _, notes, _, _) = try failMixedTracks()
        model.dismissErrorBanner()
        model.failedTrackFilter = .unsupported
        XCTAssertTrue(model.canClearFilteredFailedMarks)
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
    }

    func testClearFilteredOfBannerTrackHidesBanner() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        model.select(section: .failed)
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testClearFilteredLeavesFailureRemovedFromLibraryAndQueue() throws {
        let bad = try broken("bad")
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([bad, notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
        model.select(section: .failed)
        model.failedTrackFilter = .all
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testClearFilteredEmptiesMatchingReasonAndRenders() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        model.failedTrackFilter = .all
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), Set([notes.id, gone.id]))
        render(LibraryTrackListView(model: model))
    }

    func testQueueOnlyDamagedTrackMarkIsCleared() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        model.select(section: .failed)
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testTrackInLibraryAndQueueIsClearedOnce() throws {
        let (model, bad, notes, _, _) = try failMixedTracks()
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.filteredFailedTrackIDs, [bad.id])
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
    }
}
