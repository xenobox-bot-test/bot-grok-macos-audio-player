import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionBulkActionTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-bulk-\(UUID().uuidString)")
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

    func testFailedSectionTitleHasNoCountBeforeAnyFailure() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
        render(LibrarySidebarView(model: model), width: 240, height: 480)
    }

    func testFailedSectionTitleShowsPresentFailedTrackCount() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertEqual(model.presentFailedTrackCount, 2)
        XCTAssertEqual(model.failedSectionTitle, "Failed (2)")
        render(LibrarySidebarView(model: model), width: 240, height: 480)
    }

    func testFailedSectionBulkRemoveClearsPresentFailedTracks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
        XCTAssertTrue(model.visibleTracks.isEmpty)
        render(LibraryTrackListView(model: model))
    }

    func testFailedSectionBulkRetrySucceedsForRepairedTrack() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryAllFailedTracks(), 1)
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        model.select(section: .failed)
        render(LibraryTrackListView(model: model))
    }

    func testPresentFailedTrackCountIncludesQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        XCTAssertEqual(model.failedSectionTitle, "Failed (1)")
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
    }

    func testPresentFailedTrackCountDropsAfterRemovingFailedTrackEverywhere() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertEqual(model.failedTrackCount, 1)
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
    }

    func testFailedSectionBulkActionsRenderOnFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        render(LibraryTrackListView(model: model))
        model.select(section: .allTracks)
        render(LibraryTrackListView(model: model))
    }

    func testFailedSectionBulkRetryLeavesStillBrokenTrackPresent() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }
}
