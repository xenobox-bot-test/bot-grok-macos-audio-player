import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerRemoveEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-remove-edge-\(UUID().uuidString)")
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

    func testAutomaticSkipHidesBannerSoBannerRemoveDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canRemoveBannerFailedTrack)
        XCTAssertFalse(model.removeBannerFailedTrack())
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testBannerRemoveWorksWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRemoveBannerFailedTrack)
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testBannerRemoveDropsQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.canRemoveBannerFailedTrack)
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testSuccessfulRetryClearsBannerRemove() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryCurrentTrack(), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.canRemoveBannerFailedTrack)
        XCTAssertFalse(model.removeBannerFailedTrack())
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testBannerRemoveKeepsErrorHistory() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertEqual(model.errorHistory.count, 1)
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testBannerRemoveDropsTrackFromFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.presentFailedTrackCount, 0)
    }

    func testSkipFromBannerClearsBannerRemove() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.skipFailedTrack(), .recovered(trackID: good.id, skippedTrackIDs: [bad.id]))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canRemoveBannerFailedTrack)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testBannerRemoveRendersWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 720, height: 80)
    }
}
