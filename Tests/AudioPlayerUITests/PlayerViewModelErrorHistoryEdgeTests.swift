import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-edge-\(UUID().uuidString)")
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

    func testClearingEmptyHistoryLeavesTitleUnchanged() throws {
        let model = makeModel([try goodWAV("good")])
        model.clearErrorHistory()
        XCTAssertFalse(model.hasErrorHistory)
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors")
        XCTAssertTrue(model.errorHistoryLines.isEmpty)
    }

    func testClearingHistoryKeepsVisibleErrorBanner() throws {
        let list = [try broken("bad"), try goodWAV("good")]
        let model = makeModel(list)
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        model.clearErrorHistory()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertFalse(model.hasErrorHistory)
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors")
    }

    func testMissingFileHistoryLineNamesMissingAndSkip() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let list = [gone, try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistoryLines, ["gone is missing, skipped to the next track"])
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors (1)")
    }

    func testOnlyBrokenTrackHistoryLineSaysNoPlayableTrackRemains() throws {
        let model = makeModel([try broken("repair")])
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistoryLines, ["repair is damaged or unreadable, no playable track remains"])
        XCTAssertTrue(model.hasErrorHistory)
    }

    func testFailureLimitOfOneRecordsRepeatedFailureStop() throws {
        let list = [try broken("first"), try goodWAV("good")]
        let model = makeModel(list)
        model.setConsecutiveFailureLimit(1)
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistoryLines, ["first is damaged or unreadable, stopped after repeated failures"])
        XCTAssertEqual(model.currentTrack?.id, list[0].id)
    }

    func testFailureAfterClearStartsHistoryAtOne() throws {
        let list = [try broken("first"), try broken("second", ext: "txt"), try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors (2)")
        model.clearErrorHistory()
        XCTAssertFalse(model.selectQueueTrack(id: list[1].id))
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistory.map(\.trackTitle), ["second"])
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors (1)")
    }

    func testSuccessfulRetryKeepsHistoryAsRetriedSuccessfully() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryCurrentTrack(), .retrySucceeded(trackID: bad.id))
        XCTAssertEqual(model.errorHistoryLines, ["repair is damaged or unreadable, retried successfully"])
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors (1)")
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testHistoryListRendersMissingAndClearedStates() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let list = [gone, try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
        model.clearErrorHistory()
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
        render(PlayerControlBar(model: model))
    }
}
