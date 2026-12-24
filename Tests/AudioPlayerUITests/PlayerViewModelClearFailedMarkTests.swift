import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelClearFailedMarkTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("clear-failed-mark-\(UUID().uuidString)")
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

    func testCannotClearMarkOfTrackThatNeverFailed() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.clearFailedMark(id: good.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == good.id }))
    }

    func testClearFailedMarkKeepsTrackAndDropsFailure() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.errorHistory.isEmpty)
    }

    func testClearFailedMarkKeepsOtherFailedTrack() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.clearFailedMark(id: first.id))
        XCTAssertFalse(model.isFailedTrack(first.id))
        XCTAssertFalse(model.errorHistory.contains(where: { $0.trackID == first.id }))
    }

    func testClearFailedMarkClearsQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testClearFailedMarkHidesBannerForThatTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testClearFailedMarkWorksAfterAutomaticSkip() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.presentFailedTrackCount, 0)
    }

    func testSuccessfulRetryPreventsClearFailedMark() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        try SilentWAV.data(duration: 2).write(to: bad.url)
        _ = model.retryFailedTrack(id: bad.id)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.clearFailedMark(id: bad.id))
    }

    func testFailedTrackMenusRenderClearFailure() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        render(LibraryTrackListView(model: model))
        render(PlaybackQueueView(model: model), width: 320, height: 480)
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }
}
