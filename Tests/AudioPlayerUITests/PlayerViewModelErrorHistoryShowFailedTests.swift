import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryShowFailedTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-show-failed-\(UUID().uuidString)")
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

    func testHistoryCannotShowFailedBeforeAnyFailure() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.canShowFailedTracksFromErrorHistory)
        XCTAssertFalse(model.showFailedTracksFromErrorHistory())
        XCTAssertEqual(model.selectedSection, .allTracks)
    }

    func testHistoryShowFailedSelectsFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.canShowFailedTracksFromErrorHistory)
        XCTAssertTrue(model.showFailedTracksFromErrorHistory())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
    }

    func testHistoryShowFailedWorksAfterAutomaticSkip() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.showFailedTracksFromErrorHistory())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
    }

    func testHistoryShowFailedClearsSearch() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.searchText = "no-such-track"
        XCTAssertTrue(model.showFailedTracksFromErrorHistory())
        XCTAssertEqual(model.searchText, "")
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
    }

    func testHistoryShowFailedIncludesQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.showFailedTracksFromErrorHistory())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
    }

    func testHistoryCannotShowFailedAfterRemovingAllFailedTracks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertFalse(model.canShowFailedTracksFromErrorHistory)
        XCTAssertFalse(model.showFailedTracksFromErrorHistory())
        XCTAssertEqual(model.selectedSection, .allTracks)
    }

    func testSuccessfulRetryClearsHistoryShowFailed() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryCurrentTrack(), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.canShowFailedTracksFromErrorHistory)
        XCTAssertFalse(model.showFailedTracksFromErrorHistory())
    }

    func testErrorHistoryListRendersShowFailedAction() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }
}
