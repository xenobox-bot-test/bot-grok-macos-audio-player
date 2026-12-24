import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerShowFailedEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-show-failed-edge-\(UUID().uuidString)")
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

    func testBannerShowFailedWorksForUnsupportedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == notes.id }))
    }

    func testBannerShowFailedWorksForMissingTrack() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == gone.id }))
    }

    func testSuccessfulRetryClearsBannerShowFailed() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryCurrentTrack(), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.canShowFailedTracksFromBanner)
        XCTAssertFalse(model.showFailedTracksFromBanner())
    }

    func testSkipFromBannerClearsBannerShowFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.skipFailedTrack(), .recovered(trackID: good.id, skippedTrackIDs: [bad.id]))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canShowFailedTracksFromBanner)
        XCTAssertFalse(model.showFailedTracksFromBanner())
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testBannerRemoveClearsBannerShowFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canShowFailedTracksFromBanner)
        XCTAssertFalse(model.showFailedTracksFromBanner())
    }

    func testBannerShowFailedTwiceStaysOnFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.showFailedTracksFromBanner())
        XCTAssertTrue(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.isShowingErrorBanner)
    }

    func testBannerShowFailedKeepsBannerFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.showFailedTracksFromBanner())
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.presentFailedTrackCount, 1)
    }

    func testBannerShowFailedRendersWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 820, height: 80)
    }
}
