import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelClearFailedMarkEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("clear-failed-mark-edge-\(UUID().uuidString)")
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

    func testClearFailedMarkClearsUnsupportedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.clearFailedMark(id: notes.id))
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
    }

    func testClearFailedMarkClearsMissingTrack() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.clearFailedMark(id: gone.id))
        XCTAssertFalse(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == gone.id }))
    }

    func testSecondClearFailedMarkDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        XCTAssertFalse(model.clearFailedMark(id: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testClearFailedMarkLeavesOtherFailedTrackFailed() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.isFailedTrack(second.id))
        XCTAssertTrue(model.clearFailedMark(id: first.id))
        XCTAssertFalse(model.isFailedTrack(first.id))
        XCTAssertTrue(model.isFailedTrack(second.id))
        XCTAssertTrue(model.errorHistory.contains(where: { $0.trackID == second.id }))
        XCTAssertEqual(model.presentFailedTrackCount, 1)
        XCTAssertEqual(model.failedSectionTitle, "Failed (1)")
    }

    func testDismissingBannerKeepsClearFailedMark() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testUnknownTrackIDCannotClearFailedMark() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertFalse(model.clearFailedMark(id: UUID()))
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testClearFailedMarkRemovesTrackFromFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.failedSectionTitle, "Failed")
    }

    func testFailedTrackMenusRenderClearFailureAfterAutomaticSkip() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        render(LibraryTrackListView(model: model))
        render(PlaybackQueueView(model: model), width: 320, height: 480)
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }
}
