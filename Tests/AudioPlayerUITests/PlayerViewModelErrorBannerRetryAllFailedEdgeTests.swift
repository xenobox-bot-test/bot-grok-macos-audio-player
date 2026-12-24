import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerRetryAllFailedEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-retry-all-failed-edge-\(UUID().uuidString)")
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

    private func repair(_ track: AudioTrack) throws {
        try SilentWAV.data(duration: 1).write(to: track.url)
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

    func testBannerRetryAllFailedLeavesMissingTrackFailed() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRetryAllFailedTracksFromBanner)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == gone.id }))
        XCTAssertTrue(model.isShowingErrorBanner)
    }

    func testBannerRetryAllFailedRetriesRepairedQueueOnlyTrack() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRetryAllFailedTracksFromBanner)
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testBannerRetryAllFailedIgnoresSearchFilter() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        model.searchText = "no-such-track"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.isShowingErrorBanner)
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testAutomaticSkipToPlayableTrackDisablesBannerRetryAllFailed() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isShowingErrorBanner)
        try repair(bad)
        XCTAssertFalse(model.canRetryAllFailedTracksFromBanner)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testBannerRetryAllFailedRetriesRepairedLibraryOnlyTrack() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isShowingErrorBanner)
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testSuccessfulBannerRetryAllFailedDisablesSecondBannerRetry() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canRetryAllFailedTracksFromBanner)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
    }

    func testBannerRetryAllFailedSkipsTrackRemovedFromLibraryAndQueue() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        try repair(bad)
        if model.isShowingErrorBanner {
            XCTAssertFalse(model.canRetryAllFailedTracksFromBanner)
            XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
            XCTAssertTrue(model.isFailedTrack(bad.id))
        } else {
            XCTAssertFalse(model.canRetryAllFailedTracksFromBanner)
            XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
            XCTAssertTrue(model.isFailedTrack(bad.id))
        }
    }

    func testBannerRendersRetryAllFailedWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRetryAllFailedTracksFromBanner)
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 980, height: 80)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        model.select(section: .failed)
        render(LibraryTrackListView(model: model))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }
}
