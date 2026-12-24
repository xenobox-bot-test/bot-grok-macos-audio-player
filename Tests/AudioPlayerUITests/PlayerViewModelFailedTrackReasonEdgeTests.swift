import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedTrackReasonEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-track-reason-edge-\(UUID().uuidString)")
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

    func testDismissingBannerKeepsFailedReason() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertEqual(model.failedTrackReason(for: bad.id), "damaged or unreadable")
    }

    func testRetryOfStillBrokenTrackKeepsFailedReason() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        _ = model.retryFailedTrack(id: bad.id)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackReason(for: bad.id), "damaged or unreadable")
    }

    func testTwoFailedTracksKeepSeparateReasons() throws {
        let bad = try broken("bad")
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([bad, notes, good])
        model.playWithRecovery()
        XCTAssertEqual(model.failedTrackReason(for: bad.id), "damaged or unreadable")
        XCTAssertEqual(model.failedTrackReason(for: notes.id), "an unsupported format")
        XCTAssertNil(model.failedTrackReason(for: good.id))
    }

    func testSearchDoesNotClearFailedReason() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        model.searchText = "good"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.failedTrackReason(for: bad.id), "damaged or unreadable")
    }

    func testRemovingFailedTrackKeepsHistoryReason() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackReason(for: bad.id), "damaged or unreadable")
    }

    func testQueueOnlyUnsupportedTrackKeepsUnsupportedReason() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: notes.id))
        XCTAssertEqual(model.failedTrackReason(for: notes.id), "an unsupported format")
        render(PlaybackQueueView(model: model), width: 360, height: 480)
    }

    func testBulkRetrySuccessClearsFailedReason() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryAllFailedTracks(), 1)
        XCTAssertNil(model.failedTrackReason(for: bad.id))
    }

    func testFailedReasonRendersOnFailedSectionAndQueue() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(model.failedTrackReason(for: bad.id), "damaged or unreadable")
        render(LibraryTrackListView(model: model))
        render(PlaybackQueueView(model: model), width: 360, height: 480)
    }
}
