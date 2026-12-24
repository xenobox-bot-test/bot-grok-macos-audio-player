import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelClearAllFailedMarksEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("clear-all-failed-marks-edge-\(UUID().uuidString)")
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

    func testClearAllFailedMarksClearsUnsupportedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
    }

    func testClearAllFailedMarksClearsMissingTrack() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == gone.id }))
    }

    func testDismissedBannerStillAllowsClearAllFailedMarks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.canClearAllFailedMarks)
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testClearAllFailedMarksWorksAfterAutomaticSkip() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.presentFailedTrackCount, 0)
    }

    func testClearAllFailedMarksIgnoresSearchFilter() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        model.searchText = "no-such-track"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testSuccessfulRetryAloneDisablesClearAllFailedMarks() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryCurrentTrack(), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.hasErrorHistory)
        XCTAssertFalse(model.canClearAllFailedMarks)
        XCTAssertEqual(model.clearAllFailedMarks(), 0)
        XCTAssertTrue(model.errorHistory.contains(where: { $0.trackID == bad.id && $0.result == .retriedSuccessfully }))
    }

    func testClearAllFailedMarksRemovesTracksFromFailedSection() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertFalse(model.visibleTracks.isEmpty)
        let expected = model.failedTrackCount
        XCTAssertEqual(model.clearAllFailedMarks(), expected)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
        XCTAssertTrue(model.library.contains(where: { $0.id == first.id }))
    }

    func testClearAllFailedMarksRendersWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.canClearAllFailedMarks)
        XCTAssertEqual(model.clearAllFailedMarks(), 1)
        model.select(section: .failed)
        render(LibraryTrackListView(model: model))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
        render(PlaybackQueueView(model: model), width: 320, height: 480)
    }
}
