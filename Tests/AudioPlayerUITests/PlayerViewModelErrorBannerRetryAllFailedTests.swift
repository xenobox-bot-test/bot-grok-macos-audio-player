import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerRetryAllFailedTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-retry-all-failed-\(UUID().uuidString)")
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

    func testCannotRetryAllFailedTracksFromBannerWithoutBanner() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.canRetryAllFailedTracksFromBanner)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
    }

    func testBannerRetryAllFailedRetriesRepairedTrack() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRetryAllFailedTracksFromBanner)
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testBannerRetryAllFailedLeavesStillBrokenTrackFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRetryAllFailedTracksFromBanner)
    }

    func testDismissedBannerCannotRetryAllFailedTracksFromBanner() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        try repair(bad)
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.canRetryAllFailedTracksFromBanner)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testBannerRetryAllFailedRetriesEveryRepairedTrack() throws {
        let first = try broken("first")
        let second = try broken("second")
        let model = makeModel([first, second])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.isFailedTrack(second.id))
        XCTAssertTrue(model.isShowingErrorBanner)
        try repair(first)
        try repair(second)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 2)
        XCTAssertFalse(model.isFailedTrack(first.id))
        XCTAssertFalse(model.isFailedTrack(second.id))
    }

    func testBannerRetryAllFailedRetriesOnlyTheRepairedTrack() throws {
        let repaired = try broken("repaired")
        let stillBroken = try broken("still-broken")
        let model = makeModel([repaired, stillBroken])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        XCTAssertTrue(model.isFailedTrack(repaired.id))
        XCTAssertTrue(model.isFailedTrack(stillBroken.id))
        XCTAssertTrue(model.isShowingErrorBanner)
        try repair(repaired)
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.isFailedTrack(repaired.id))
        XCTAssertTrue(model.isFailedTrack(stillBroken.id))
    }

    func testBannerRetryAllFailedClearsUnsupportedTrackWhenRepairedAsAudio() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertEqual(model.retryAllFailedTracksFromBanner(), 0)
        XCTAssertTrue(model.isFailedTrack(notes.id))
    }

    func testBannerRendersRetryAllFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 1100, height: 80)
        XCTAssertTrue(model.canRetryAllFailedTracksFromBanner)
    }
}
