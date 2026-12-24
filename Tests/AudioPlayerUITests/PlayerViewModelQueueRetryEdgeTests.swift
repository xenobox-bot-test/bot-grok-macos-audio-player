import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelQueueRetryEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("queue-retry-edge-\(UUID().uuidString)")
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

    func testQueueRetryOfUnsupportedTrackKeepsFailedMark() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.queue.contains(where: { $0.id == notes.id }))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        _ = model.retryFailedTrack(id: notes.id)
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == notes.id }))
    }

    func testQueueRetryOfMissingTrackKeepsFailedMark() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(gone.id))
        _ = model.retryFailedTrack(id: gone.id)
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testQueueRetryAfterClearingHistoryDoesNothing() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.clearErrorHistory()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .noError)
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testSecondQueueRetryAfterSuccessDoesNothing() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .noError)
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testQueueRetryOfTrackRemovedFromLibraryAndQueueDoesNothing() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .noError)
    }

    func testDismissingBannerKeepsQueueFailedMarkAndRetryStillWorks() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testRetryingOneQueuedFailureLeavesTheOtherFailed() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.isFailedTrack(second.id))
        try SilentWAV.data(duration: 1).write(to: first.url)
        XCTAssertEqual(model.retryFailedTrack(id: first.id), .retrySucceeded(trackID: first.id))
        XCTAssertFalse(model.isFailedTrack(first.id))
        XCTAssertTrue(model.isFailedTrack(second.id))
        XCTAssertEqual(model.failedTrackCount, 1)
    }

    func testQueueOrderStaysTheSameAfterSuccessfulRetry() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        let before = model.queue.map(\.id)
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertEqual(model.queue.map(\.id), before)
        render(PlaybackQueueView(model: model))
    }
}
