import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelM5Tests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("m5-ui-\(UUID().uuidString)")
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
        XCTAssertEqual(host.frame.height, 720)
    }

    func testManualPolicyShowsBannerWithRetryAndSkip() throws {
        let list = [try broken("bad"), try goodWAV("good")]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list[0].id),
            engine: AVFoundationAudioEngine()
        )
        let model = PlayerViewModel(library: list, controller: controller)
        model.setErrorRecoveryPolicy(.manual)
        XCTAssertNil(model.errorBannerMessage)
        model.playWithRecovery()
        XCTAssertEqual(model.errorBannerMessage, "bad is damaged or unreadable")
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRetryCurrentTrack)
        XCTAssertTrue(model.canSkipFailedTrack)
        XCTAssertEqual(model.errorHistory.count, 1)
        render(AudioPlayerRootView(model: model))
        render(PlayerControlBar(model: model))
        render(PlaybackErrorBanner(model: model, message: model.errorBannerMessage ?? ""))
    }

    func testSkipFromBannerRecoversAndClearsBanner() throws {
        let list = [try broken("notes", ext: "txt"), try goodWAV("good")]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list[0].id),
            engine: AVFoundationAudioEngine()
        )
        let model = PlayerViewModel(library: list, controller: controller)
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.errorBannerMessage, "notes is an unsupported format")
        XCTAssertEqual(model.skipFailedTrack(), .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertNil(model.errorBannerMessage)
        XCTAssertFalse(model.canRetryCurrentTrack)
        XCTAssertEqual(model.currentTrack?.id, list[1].id)
        XCTAssertEqual(model.lastRecoveryOutcome, .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
    }

    func testRetryAfterRepairClearsBanner() throws {
        let bad = try broken("repair")
        let controller = PlaybackController(
            playlist: Playlist(tracks: [bad], currentTrackID: bad.id),
            engine: AVFoundationAudioEngine()
        )
        let model = PlayerViewModel(library: [bad], controller: controller)
        model.playWithRecovery()
        XCTAssertEqual(model.errorBannerMessage, "repair is damaged or unreadable, no playable track remains")
        XCTAssertTrue(model.canRetryCurrentTrack)
        XCTAssertFalse(model.canSkipFailedTrack)
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryCurrentTrack(), .retrySucceeded(trackID: bad.id))
        XCTAssertNil(model.errorBannerMessage)
        XCTAssertFalse(model.canRetryCurrentTrack)
    }

    func testDismissErrorBannerHidesMessageButKeepsHistory() throws {
        let bad = try broken("bad")
        let controller = PlaybackController(
            playlist: Playlist(tracks: [bad], currentTrackID: bad.id),
            engine: AVFoundationAudioEngine()
        )
        let model = PlayerViewModel(library: [bad], controller: controller)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertNil(model.currentError)
        XCTAssertEqual(model.errorHistory.count, 1)
        render(PlayerControlBar(model: model))
    }

    func testAutomaticRecoveryReportsMissingFileInHistory() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let list = [gone, try goodWAV("good")]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: gone.id),
            engine: AVFoundationAudioEngine()
        )
        let model = PlayerViewModel(library: list, controller: controller)
        XCTAssertTrue(model.playWithRecovery().didRecover)
        XCTAssertEqual(model.errorHistory.map(\.kind), [.missingFile])
        XCTAssertNil(model.errorBannerMessage)
    }

    func testControlBarRendersSilenceSkippingAndSleepTimerState() throws {
        let song = try goodWAV("song")
        let controller = PlaybackController(
            playlist: Playlist(tracks: [song], currentTrackID: song.id),
            engine: AVFoundationAudioEngine()
        )
        let model = PlayerViewModel(library: [song], controller: controller)
        model.setSilenceSkipping(enabled: true)
        model.startSleepTimer(minutes: 15)
        XCTAssertTrue(model.isSilenceSkippingEnabled)
        XCTAssertEqual(model.sleepTimerRemainingText, "15:00")
        render(PlayerControlBar(model: model))
        model.startSleepTimerAtEndOfTrack()
        XCTAssertEqual(model.sleepTimerRemainingText, "End of track")
        render(AudioPlayerRootView(model: model))
    }

    func testEmptyModelHasNoRecoveryActions() {
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        XCTAssertFalse(model.canRetryCurrentTrack)
        XCTAssertFalse(model.canSkipFailedTrack)
        XCTAssertEqual(model.retryCurrentTrack(), .noError)
        XCTAssertEqual(model.recoverFromCurrentError(), .noError)
        XCTAssertEqual(model.skipFailedTrack(), .noError)
    }
}
