import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionBulkActionEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-bulk-edge-\(UUID().uuidString)")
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

    func testFailedSectionTitleCountsUnsupportedFailedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        XCTAssertEqual(model.failedSectionTitle, "Failed (1)")
    }

    func testFailedSectionTitleCountsMissingFailedTrack() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        XCTAssertEqual(model.failedSectionTitle, "Failed (1)")
    }

    func testClearingHistoryDropsFailedSectionCount() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        model.clearErrorHistory()
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
    }

    func testDismissingBannerKeepsFailedSectionCount() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        XCTAssertEqual(model.failedSectionTitle, "Failed (1)")
    }

    func testSearchDoesNotChangePresentFailedTrackCount() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        model.searchText = "good"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        XCTAssertEqual(model.failedSectionTitle, "Failed (1)")
    }

    func testSuccessfulRetryDropsFailedSectionCount() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
    }

    func testRemovingQueueOnlyFailedTrackDropsFailedSectionCount() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
    }

    func testFailedSectionBulkActionsRenderWhenSearchHidesFailedTracks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        model.searchText = "good"
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        render(LibraryTrackListView(model: model))
        render(LibrarySidebarView(model: model), width: 240, height: 480)
    }
}
