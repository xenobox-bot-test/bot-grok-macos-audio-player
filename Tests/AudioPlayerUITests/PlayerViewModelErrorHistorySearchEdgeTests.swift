import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistorySearchEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-search-edge-\(UUID().uuidString)")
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

    private func missing(_ name: String) -> AudioTrack {
        AudioTrack(url: directory.appendingPathComponent(name).appendingPathExtension("mp3"))
    }

    private func makeModel(_ list: [AudioTrack]) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list.first?.id),
            engine: AVFoundationAudioEngine()
        )
        return PlayerViewModel(library: list, controller: controller)
    }

    private func render<V: View>(_ view: V, width: CGFloat = 520, height: CGFloat = 360) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func failMixedTracks() throws -> (PlayerViewModel, AudioTrack, AudioTrack, AudioTrack) {
        let bad = try broken("bad")
        let notes = try broken("notes", ext: "txt")
        let gone = missing("gone")
        let good = try goodWAV("good")
        let model = makeModel([bad, notes, gone, good])
        model.playWithRecovery()
        return (model, bad, notes, gone)
    }

    func testSurroundingWhitespaceIsTrimmedBeforeMatching() throws {
        let (model, bad, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "  bad  "
        XCTAssertTrue(model.isErrorHistorySearchActive)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
    }

    func testZeroWidthSpaceOnlySearchIsInactive() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistorySearchText = "\u{200B}"
        XCTAssertFalse(model.isErrorHistorySearchActive)
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testClearingHistoryKeepsSearchText() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "gone"
        model.clearErrorHistory()
        XCTAssertEqual(model.errorHistorySearchText, "gone")
        XCTAssertTrue(model.isErrorHistorySearchActive)
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
    }

    func testLibrarySearchDoesNotFilterErrorHistory() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.searchText = "bad"
        XCTAssertEqual(model.errorHistorySearchText, "")
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testSearchNarrowsFilteredBulkTargets() throws {
        let (model, bad, _, _) = try failMixedTracks()
        XCTAssertEqual(model.filteredErrorHistoryTrackCount, 3)
        model.errorHistorySearchText = "bad"
        XCTAssertEqual(model.filteredErrorHistoryTrackIDs, [bad.id])
        XCTAssertTrue(model.canRetryFilteredErrorHistoryTracks)
    }

    func testSearchDoesNotChangeFailureMarks() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistorySearchText = "bad"
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testSuccessfulRetryRecordStillMatchesTitleSearch() throws {
        let (model, bad, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistorySearchText = "bad"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertEqual(model.visibleErrorHistory.first?.result, .retriedSuccessfully)
        XCTAssertFalse(model.filteredErrorHistoryTrackIDs.contains(bad.id))
    }

    func testResettingReasonFilterKeepsSearchAndHistoryRenders() throws {
        let (model, _, notes, _) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        model.errorHistorySearchText = "notes"
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.errorHistorySearchText, "notes")
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistorySearchText = "missing-title"
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        render(PlaybackErrorHistoryList(model: model))
    }
}
