import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionClearHistoryEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-clear-history-edge-\(UUID().uuidString)")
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

    func testClearFromFailedSectionClearsUnsupportedTrackMark() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
    }

    func testClearFromFailedSectionClearsMissingTrackMark() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == gone.id }))
    }

    func testSecondClearFromFailedSectionDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.canClearErrorHistoryFromFailedSection)
        XCTAssertFalse(model.clearErrorHistoryFromFailedSection())
        XCTAssertTrue(model.errorHistory.isEmpty)
    }

    func testClearFromFailedSectionClearsBothFailedMarks() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.isFailedTrack(first.id))
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.isFailedTrack(first.id))
        XCTAssertFalse(model.isFailedTrack(second.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == first.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == second.id }))
    }

    func testDismissingBannerKeepsFailedSectionClear() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        model.select(section: .failed)
        XCTAssertTrue(model.canClearErrorHistoryFromFailedSection)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testClearFromFailedSectionDisablesHistoryShowFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.canShowFailedTracksFromErrorHistory)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.canShowFailedTracksFromErrorHistory)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
    }

    func testClearFromFailedSectionKeepsSelectedFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testFailedSectionRendersClearActionAfterAutomaticSkip() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.canClearErrorHistoryFromFailedSection)
        render(LibraryTrackListView(model: model))
    }
}
