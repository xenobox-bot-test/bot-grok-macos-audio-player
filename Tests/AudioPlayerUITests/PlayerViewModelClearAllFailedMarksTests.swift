import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelClearAllFailedMarksTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("clear-all-failed-marks-\(UUID().uuidString)")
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

    func testCannotClearAllFailedMarksBeforeAnyFailure() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.canClearAllFailedMarks)
        XCTAssertEqual(model.clearAllFailedMarks(), 0)
    }

    func testClearAllFailedMarksKeepsTracksAndDropsFailures() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.canClearAllFailedMarks)
        let expected = model.failedTrackCount
        XCTAssertGreaterThanOrEqual(expected, 1)
        XCTAssertEqual(model.clearAllFailedMarks(), expected)
        XCTAssertFalse(model.isFailedTrack(first.id))
        XCTAssertFalse(model.isFailedTrack(second.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == first.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == second.id }))
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
    }

    func testClearAllFailedMarksKeepsSuccessfulRetryHistory() throws {
        let bad = try broken("bad")
        let repaired = try broken("repaired")
        let good = try goodWAV("good")
        let model = makeModel([bad, repaired, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(repaired.id))
        try SilentWAV.data(duration: 2).write(to: repaired.url)
        XCTAssertEqual(model.retryFailedTrack(id: repaired.id), .retrySucceeded(trackID: repaired.id))
        XCTAssertFalse(model.isFailedTrack(repaired.id))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.errorHistory.contains(where: { $0.trackID == repaired.id && $0.result == .retriedSuccessfully }))
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.errorHistory.contains(where: { $0.trackID == repaired.id && $0.result == .retriedSuccessfully }))
        XCTAssertFalse(model.errorHistory.contains(where: { $0.trackID == bad.id }))
    }

    func testClearAllFailedMarksClearsQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testClearAllFailedMarksClearsRemovedFailedTrackHistory() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.hasErrorHistory)
    }

    func testClearAllFailedMarksHidesBannerForFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testSecondClearAllFailedMarksDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.canClearAllFailedMarks)
        XCTAssertEqual(model.clearAllFailedMarks(), 0)
    }

    func testFailedSectionAndHistoryRenderClearAllFailures() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        render(LibraryTrackListView(model: model))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }
}
