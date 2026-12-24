import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionClearHistoryTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-clear-history-\(UUID().uuidString)")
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

    func testCannotClearFailedSectionHistoryBeforeAnyFailure() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        model.select(section: .failed)
        XCTAssertFalse(model.canClearErrorHistoryFromFailedSection)
        XCTAssertFalse(model.clearErrorHistoryFromFailedSection())
    }

    func testCannotClearHistoryOutsideFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.selectedSection, .allTracks)
        XCTAssertTrue(model.hasErrorHistory)
        XCTAssertFalse(model.canClearErrorHistoryFromFailedSection)
        XCTAssertFalse(model.clearErrorHistoryFromFailedSection())
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testClearFromFailedSectionRemovesFailedMarksAndKeepsTracks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testClearFromFailedSectionClearsQueueOnlyFailedMark() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        model.select(section: .failed)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testClearFromFailedSectionWorksAfterAutomaticSkip() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertFalse(model.isShowingErrorBanner)
        model.select(section: .failed)
        XCTAssertTrue(model.canClearErrorHistoryFromFailedSection)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testClearFromFailedSectionClearsHistoryAfterFailedTracksWereRemoved() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        model.select(section: .failed)
        XCTAssertEqual(model.presentFailedTrackCount, 0)
        XCTAssertTrue(model.hasErrorHistory)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.hasErrorHistory)
    }

    func testClearFromFailedSectionClearsSearchIndependentMarks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        model.searchText = "no-such-track"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.errorHistory.isEmpty)
    }

    func testFailedSectionRendersClearAction() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        render(LibraryTrackListView(model: model))
    }
}
