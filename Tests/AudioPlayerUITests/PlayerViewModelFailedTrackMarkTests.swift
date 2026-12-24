import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedTrackMarkTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-track-mark-\(UUID().uuidString)")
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

    func testNoTrackIsMarkedBeforeAnyFailure() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.isFailedTrack(good.id))
        XCTAssertEqual(model.failedTrackCount, 0)
    }

    func testSkippedDamagedTrackIsMarkedFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isFailedTrack(good.id))
        XCTAssertEqual(model.failedTrackCount, 1)
    }

    func testUnsupportedAndMissingTracksAreMarkedFailed() throws {
        let notes = try broken("notes", ext: "txt")
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([notes, gone, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertFalse(model.isFailedTrack(good.id))
        XCTAssertEqual(model.failedTrackCount, 2)
    }

    func testManualStopMarksTheFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackCount, 1)
    }

    func testSuccessfulRetryClearsFailedMark() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryCurrentTrack(), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackCount, 0)
        XCTAssertEqual(model.errorHistory.count, 1)
    }

    func testClearingHistoryClearsFailedMarks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        model.clearErrorHistory()
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackCount, 0)
    }

    func testRepeatedFailureOfSameTrackCountsOnce() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackCount, 1)
    }

    func testLibraryAndQueueRenderFailedMarks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        render(LibraryTrackListView(model: model))
        render(PlaybackQueueView(model: model), width: 360, height: 480)
        render(AudioPlayerRootView(model: model))
    }
}
