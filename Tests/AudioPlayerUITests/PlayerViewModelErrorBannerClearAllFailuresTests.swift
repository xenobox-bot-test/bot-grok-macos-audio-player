import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerClearAllFailuresTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-clear-all-failures-\(UUID().uuidString)")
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

    func testCannotClearAllFailedMarksFromBannerWithoutBanner() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.canClearAllFailedMarksFromBanner)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 0)
    }

    func testBannerClearAllFailuresKeepsTracksAndHidesBanner() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canClearAllFailedMarksFromBanner)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canClearAllFailedMarksFromBanner)
    }

    func testBannerClearAllFailuresClearsEveryFailedTrack() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.isFailedTrack(second.id))
        XCTAssertTrue(model.isShowingErrorBanner)
        let expected = model.failedTrackCount
        XCTAssertEqual(expected, 2)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), expected)
        XCTAssertFalse(model.isFailedTrack(first.id))
        XCTAssertFalse(model.isFailedTrack(second.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == first.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == second.id }))
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testDismissedBannerCannotClearAllFailedMarksFromBanner() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.canClearAllFailedMarks)
        XCTAssertFalse(model.canClearAllFailedMarksFromBanner)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testBannerClearAllFailuresKeepsSuccessfulRetryHistory() throws {
        let bad = try broken("bad")
        let repaired = try broken("repaired")
        let good = try goodWAV("good")
        let model = makeModel([bad, repaired, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(repaired.id))
        try SilentWAV.data(duration: 2).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(repaired.id))
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(repaired.id))
        XCTAssertTrue(model.errorHistory.contains(where: { $0.trackID == bad.id && $0.result == .retriedSuccessfully }))
        XCTAssertFalse(model.errorHistory.contains(where: { $0.trackID == repaired.id }))
    }

    func testBannerClearAllFailuresClearsUnsupportedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testSecondBannerClearAllFailuresDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 1)
        XCTAssertEqual(model.clearAllFailedMarksFromBanner(), 0)
        XCTAssertFalse(model.canClearAllFailedMarksFromBanner)
    }

    func testBannerRendersClearAllFailures() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 980, height: 80)
        XCTAssertTrue(model.canClearAllFailedMarksFromBanner)
    }
}
