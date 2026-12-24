import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryRowActionTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-row-\(UUID().uuidString)")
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

    private func broken(_ name: String) throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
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

    func testErrorHistoryRowShowsActionsForFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.errorHistory.contains(where: { $0.trackID == bad.id }))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }

    func testErrorHistoryRowRetrySucceedsForRepairedTrack() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }

    func testErrorHistoryRowRemoveDropsFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }

    func testErrorHistoryRowHidesActionsAfterSuccessfulRetry() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.removeFailedTrack(id: bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testErrorHistoryRowKeepsOtherFailedTrackAfterRemovingOne() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertEqual(model.failedTrackCount, 2)
        XCTAssertTrue(model.removeFailedTrack(id: first.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == first.id }))
        XCTAssertTrue(model.isFailedTrack(second.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == second.id }))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }

    func testErrorHistoryRowActionsStayAvailableAfterDismissingBanner() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testErrorHistoryRowRendersWhenHistoryIsEmpty() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertTrue(model.errorHistory.isEmpty)
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }

    func testErrorHistoryRowRendersAfterClearingHistory() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.clearErrorHistory()
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }
}
