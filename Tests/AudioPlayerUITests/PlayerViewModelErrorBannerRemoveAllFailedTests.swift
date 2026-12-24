import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerRemoveAllFailedTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-remove-all-failed-\(UUID().uuidString)")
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

    func testCannotRemoveAllFailedTracksFromBannerWithoutBanner() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.canRemoveAllFailedTracksFromBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 0)
        XCTAssertEqual(model.library.map(\.id), [good.id])
    }

    func testBannerRemoveAllFailedRemovesFailedTrackAndKeepsPlayableTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRemoveAllFailedTracksFromBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.library.map(\.id), [good.id])
        XCTAssertFalse(model.canRemoveAllFailedTracksFromBanner)
    }

    func testDismissedBannerCannotRemoveAllFailedTracksFromBanner() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.canRemoveAllFailedTracksFromBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 0)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testBannerRemoveAllFailedRemovesEveryFailedTrack() throws {
        let first = try broken("first")
        let second = try broken("second")
        let model = makeModel([first, second])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.isFailedTrack(second.id))
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 2)
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertTrue(model.queue.isEmpty)
    }

    func testBannerRemoveAllFailedRemovesQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.library.map(\.id), [good.id])
    }

    func testBannerRemoveAllFailedKeepsSuccessfullyRetriedTrack() throws {
        let repaired = try broken("repaired")
        let stillBroken = try broken("still-broken")
        let model = makeModel([repaired, stillBroken])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        try SilentWAV.data(duration: 1).write(to: repaired.url)
        XCTAssertEqual(model.retryFailedTrack(id: repaired.id), .retrySucceeded(trackID: repaired.id))
        XCTAssertFalse(model.isFailedTrack(repaired.id))
        XCTAssertTrue(model.isFailedTrack(stillBroken.id))
        if model.isShowingErrorBanner {
            XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
            XCTAssertTrue(model.library.contains(where: { $0.id == repaired.id }))
            XCTAssertFalse(model.library.contains(where: { $0.id == stillBroken.id }))
        } else {
            XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 0)
            XCTAssertTrue(model.library.contains(where: { $0.id == stillBroken.id }))
        }
    }

    func testAutomaticSkipToPlayableTrackDisablesBannerRemoveAllFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canRemoveAllFailedTracksFromBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 0)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testBannerRendersRemoveAllFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 1200, height: 80)
        XCTAssertTrue(model.canRemoveAllFailedTracksFromBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }
}
