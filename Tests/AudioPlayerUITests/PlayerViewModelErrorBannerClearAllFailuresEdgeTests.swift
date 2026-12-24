import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerClearAllFailuresEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-clear-all-failures-edge-\(UUID().uuidString)")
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

    func testBannerClearAllFailuresClearsMissingTrack() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canClearAllFailedMarksFromBanner)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == gone.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testBannerClearAllFailuresClearsQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testBannerClearAllFailuresIgnoresSearchFilter() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        model.searchText = "no-such-track"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testBannerClearAllFailuresRemovesTracksFromFailedSection() throws {
        let first = try broken("first")
        let second = try broken("second")
        let model = makeModel([first, second])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        model.select(section: .failed)
        XCTAssertFalse(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.isShowingErrorBanner)
        let expected = model.failedTrackCount
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), expected)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
        XCTAssertTrue(model.library.contains(where: { $0.id == first.id }))
    }

    func testAutomaticSkipToPlayableTrackDisablesBannerClearAllFailures() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canClearAllFailedMarksFromBanner)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testBannerClearAllFailuresClearsRemovedFailedTrackHistory() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        if model.isShowingErrorBanner {
            XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
            XCTAssertFalse(model.isFailedTrack(bad.id))
            XCTAssertFalse(model.hasErrorHistory)
        } else {
            XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 0)
            XCTAssertTrue(model.isFailedTrack(bad.id))
        }
    }

    func testBannerRendersClearAllFailuresWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.canClearAllFailedMarksFromBanner)
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 980, height: 80)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        model.select(section: .failed)
        render(LibraryTrackListView(model: model))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }

    func testBannerClearAllFailuresDropsFailedHistoryAndKeepsTracks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertFalse(model.errorHistory.isEmpty)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
        XCTAssertFalse(model.errorHistory.contains(where: { $0.trackID == bad.id }))
        XCTAssertFalse(model.hasErrorHistory)
        XCTAssertEqual(model.failedTrackCount, 0)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }
}
