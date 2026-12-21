import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelM5EdgeCaseTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("m5-ui-edge-\(UUID().uuidString)")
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

    private func render<V: View>(_ view: V) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1100)
    }

    func testFailureLimitBannerMessageAndRendering() throws {
        let list = [try broken("a"), try broken("b"), try goodWAV("good")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        let model = PlayerViewModel(library: list, controller: controller)
        model.setErrorRecoveryPolicy(ErrorRecoveryPolicy(consecutiveFailureLimit: 2))
        XCTAssertEqual(model.playWithRecovery(), .stoppedAtFailureLimit(skippedTrackIDs: [list[0].id, list[1].id]))
        XCTAssertEqual(model.errorBannerMessage, "b is damaged or unreadable, stopped after repeated failures")
        XCTAssertTrue(model.canRetryCurrentTrack)
        XCTAssertTrue(model.canSkipFailedTrack)
        render(AudioPlayerRootView(model: model))
        render(PlaybackErrorBanner(model: model, message: model.errorBannerMessage ?? ""))
    }

    func testMissingFileBannerMessageUnderManualPolicy() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let list = [gone, try goodWAV("good")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: gone.id), engine: AVFoundationAudioEngine())
        let model = PlayerViewModel(library: list, controller: controller)
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.errorBannerMessage, "gone is missing")
        XCTAssertTrue(model.canSkipFailedTrack)
    }

    func testAllBrokenQueueBannerCannotSkipPastEnd() throws {
        let list = [try broken("a"), try broken("b", ext: "txt")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        let model = PlayerViewModel(library: list, controller: controller)
        model.playWithRecovery()
        XCTAssertEqual(model.errorBannerMessage, "b is an unsupported format, no playable track remains")
        XCTAssertFalse(model.canSkipFailedTrack)
        XCTAssertTrue(model.canRetryCurrentTrack)
        XCTAssertEqual(model.errorHistory.count, 2)
        render(PlayerControlBar(model: model))
    }

    func testDismissThenRetryFailureShowsBannerAgain() throws {
        let bad = try broken("bad")
        let controller = PlaybackController(playlist: Playlist(tracks: [bad], currentTrackID: bad.id), engine: AVFoundationAudioEngine())
        let model = PlayerViewModel(library: [bad], controller: controller)
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        model.retryCurrentTrack()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.errorHistory.count, 2)
    }

    func testSelectingHealthyQueueTrackClearsBanner() throws {
        let list = [try broken("bad"), try goodWAV("good")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        let model = PlayerViewModel(library: list, controller: controller)
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.selectQueueTrack(id: list[1].id))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertEqual(model.errorHistory.count, 1)
    }

    func testRecoverFromCurrentErrorThroughViewModel() throws {
        let list = [try broken("bad"), try goodWAV("good")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        let model = PlayerViewModel(library: list, controller: controller)
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.setErrorRecoveryPolicy(.automatic)
        XCTAssertEqual(model.recoverFromCurrentError(), .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertNil(model.errorBannerMessage)
        XCTAssertTrue(model.isPlaying)
    }
}
