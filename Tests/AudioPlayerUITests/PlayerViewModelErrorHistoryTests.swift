import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-\(UUID().uuidString)")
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

    func testHistoryIsEmptyBeforeAnyFailure() throws {
        let model = makeModel([try goodWAV("good")])
        XCTAssertFalse(model.hasErrorHistory)
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors")
        XCTAssertTrue(model.errorHistoryLines.isEmpty)
    }

    func testManualFailureAppearsInHistoryAsStoppedByPolicy() throws {
        let list = [try broken("bad"), try goodWAV("good")]
        let model = makeModel(list)
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.hasErrorHistory)
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors (1)")
        XCTAssertEqual(model.errorHistoryLines, ["bad is damaged or unreadable, stopped on the failed track"])
    }

    func testAutomaticSkipRecordsSkippedResult() throws {
        let list = [try broken("notes", ext: "txt"), try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        XCTAssertEqual(model.currentTrack?.id, list[1].id)
        XCTAssertEqual(model.errorHistoryLines, ["notes is an unsupported format, skipped to the next track"])
    }

    func testDismissingBannerKeepsHistory() throws {
        let list = [try broken("bad"), try goodWAV("good")]
        let model = makeModel(list)
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertEqual(model.errorHistory.count, 1)
        XCTAssertTrue(model.hasErrorHistory)
    }

    func testClearingHistoryEmptiesListAndResetsTitle() throws {
        let list = [try broken("bad"), try goodWAV("good")]
        let model = makeModel(list)
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.clearErrorHistory()
        XCTAssertFalse(model.hasErrorHistory)
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors")
        XCTAssertTrue(model.errorHistoryLines.isEmpty)
    }

    func testSeveralFailuresKeepTheirOrder() throws {
        let list = [try broken("first"), try broken("second", ext: "txt"), try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistory.map(\.trackTitle), ["first", "second"])
        XCTAssertEqual(model.errorHistoryButtonTitle, "Errors (2)")
        XCTAssertEqual(model.errorHistoryLines.count, 2)
    }

    func testHistoryViewsRender() throws {
        let list = [try broken("bad"), try goodWAV("good")]
        let model = makeModel(list)
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
        render(PlayerControlBar(model: model))
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
        model.clearErrorHistory()
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
    }
}
