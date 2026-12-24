import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerClearFailureEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-clear-failure-edge-\(UUID().uuidString)")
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

    func testBannerClearFailureClearsUnsupportedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.clearBannerFailedMark())
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testBannerClearFailureClearsMissingTrack() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.clearBannerFailedMark())
        XCTAssertFalse(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == gone.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testSecondBannerClearFailureDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.clearBannerFailedMark())
        XCTAssertFalse(model.canClearBannerFailedMark)
        XCTAssertFalse(model.clearBannerFailedMark())
    }

    func testSuccessfulRetryDisablesBannerClearFailure() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryCurrentTrack(), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.canClearBannerFailedMark)
        XCTAssertFalse(model.clearBannerFailedMark())
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testSkipFromBannerKeepsFailedMarkAndDisablesBannerClear() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canClearBannerFailedMark)
        XCTAssertFalse(model.clearBannerFailedMark())
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testBannerClearFailureRemovesTrackFromFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.clearBannerFailedMark())
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
    }

    func testBannerClearFailureDropsOnlyThatTracksHistory() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertFalse(model.errorHistory.isEmpty)
        XCTAssertTrue(model.clearBannerFailedMark())
        XCTAssertFalse(model.errorHistory.contains(where: { $0.trackID == bad.id }))
        XCTAssertFalse(model.hasErrorHistory)
    }

    func testBannerRendersClearFailureWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.canClearBannerFailedMark)
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 820, height: 80)
    }
}
