import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedTrackMarkEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-track-mark-edge-\(UUID().uuidString)")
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

    func testUnknownTrackIDIsNotMarkedFailed() throws {
        let model = makeModel([try goodWAV("good")])
        XCTAssertFalse(model.isFailedTrack(UUID()))
        XCTAssertEqual(model.failedTrackCount, 0)
    }

    func testDismissingBannerKeepsFailedMark() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackCount, 1)
    }

    func testFailureLimitStopMarksTheFailedTrack() throws {
        let first = try broken("first")
        let good = try goodWAV("good")
        let model = makeModel([first, good])
        model.setConsecutiveFailureLimit(1)
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertFalse(model.isFailedTrack(good.id))
        XCTAssertEqual(model.failedTrackCount, 1)
        XCTAssertEqual(model.errorHistory.last?.result, .stoppedAtFailureLimit)
    }

    func testAllBrokenTracksStayMarkedWhenNoneCanPlay() throws {
        let first = try broken("first")
        let second = try broken("second", ext: "txt")
        let model = makeModel([first, second])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.isFailedTrack(second.id))
        XCTAssertEqual(model.failedTrackCount, 2)
    }

    func testClearingEmptyHistoryLeavesFailedCountAtZero() throws {
        let model = makeModel([try goodWAV("good")])
        model.clearErrorHistory()
        XCTAssertEqual(model.failedTrackCount, 0)
    }

    func testFailedRetryKeepsFailedMark() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        _ = model.retryCurrentTrack()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackCount, 1)
    }

    func testSearchDoesNotChangeFailedMark() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.searchText = "good"
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.failedTrackCount, 1)
        render(LibraryTrackListView(model: model))
    }

    func testQueueAndLibraryRenderAfterClearingFailedMarks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.clearErrorHistory()
        XCTAssertFalse(model.isFailedTrack(bad.id))
        render(LibraryTrackListView(model: model))
        render(PlaybackQueueView(model: model), width: 360, height: 480)
    }
}
