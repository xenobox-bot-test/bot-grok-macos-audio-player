import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedFilterResetEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-filter-reset-edge-\(UUID().uuidString)")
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

    func testSecondResetDoesNothing() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .unsupported
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertFalse(model.resetFailedTrackFilter())
        XCTAssertEqual(model.failedTrackFilter, .all)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id, notes.id, gone.id])
    }

    func testLeavingFailedSectionKeepsReasonUntilReset() throws {
        let (model, _, notes, _, _) = try failMixedTracks()
        model.failedTrackFilter = .unsupported
        model.select(section: .allTracks)
        XCTAssertFalse(model.resetFailedTrackFilter())
        model.select(section: .failed)
        XCTAssertEqual(model.failedTrackFilter, .unsupported)
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id])
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(model.failedTrackFilter, .all)
    }

    func testResetFromUnsupportedShowsEveryFailedTrackInLibraryOrder() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .unsupported
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id])
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id, notes.id, gone.id])
    }

    func testResetAfterRemovingMatchingReasonShowsRemainingFailures() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.removeFilteredFailedTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id, gone.id])
    }

    func testDismissingBannerKeepsResetAvailable() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .missing
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.canResetFailedTrackFilter)
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id, notes.id, gone.id])
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testResetKeepsReasonCounts() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        let all = model.failedTrackCount(matching: .all)
        let damaged = model.failedTrackCount(matching: .damaged)
        let unsupported = model.failedTrackCount(matching: .unsupported)
        let missingCount = model.failedTrackCount(matching: .missing)
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(model.failedTrackCount(matching: .all), all)
        XCTAssertEqual(model.failedTrackCount(matching: .damaged), damaged)
        XCTAssertEqual(model.failedTrackCount(matching: .unsupported), unsupported)
        XCTAssertEqual(model.failedTrackCount(matching: .missing), missingCount)
    }

    func testResetAfterClearingEveryFailureLeavesEmptyFailedList() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertGreaterThan(model.clearAllFailedMarks(), 0)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.canResetFailedTrackFilter)
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(model.failedTrackFilter, .all)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertFalse(model.canResetFailedTrackFilter)
    }

    func testResetFromMissingFilterAndRenders() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .missing
        XCTAssertEqual(model.visibleTracks.map(\.id), [gone.id])
        render(LibraryTrackListView(model: model))
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id, notes.id, gone.id])
        render(LibraryTrackListView(model: model))
    }
}
