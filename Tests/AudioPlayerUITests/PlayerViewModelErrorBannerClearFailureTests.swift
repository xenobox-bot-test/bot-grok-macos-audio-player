import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerClearFailureTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-clear-failure-\(UUID().uuidString)")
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

    func testCannotClearBannerFailureWithoutBanner() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.canClearBannerFailedMark)
        XCTAssertFalse(model.clearBannerFailedMark())
    }

    func testBannerClearFailureKeepsTrackAndHidesBanner() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canClearBannerFailedMark)
        XCTAssertTrue(model.clearBannerFailedMark())
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.errorHistory.isEmpty)
    }

    func testBannerClearFailureKeepsOtherFailedTrack() throws {
        let first = try broken("first")
        let second = try broken("second")
        let model = makeModel([first, second])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.isFailedTrack(second.id))
        XCTAssertTrue(model.isShowingErrorBanner)
        let bannerTrackID = try XCTUnwrap(model.currentError?.trackID)
        let otherTrackID = bannerTrackID == first.id ? second.id : first.id
        XCTAssertTrue(model.clearBannerFailedMark())
        XCTAssertFalse(model.isFailedTrack(bannerTrackID))
        XCTAssertTrue(model.isFailedTrack(otherTrackID))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testBannerClearFailureClearsQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.clearBannerFailedMark())
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testDismissedBannerCannotClearFailure() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertFalse(model.canClearBannerFailedMark)
        XCTAssertFalse(model.clearBannerFailedMark())
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testAutomaticSkipHidesBannerSoBannerClearDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canClearBannerFailedMark)
        XCTAssertFalse(model.clearBannerFailedMark())
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testBannerClearFailureWorksWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.clearBannerFailedMark())
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testBannerRendersClearFailure() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 820, height: 80)
    }
}
