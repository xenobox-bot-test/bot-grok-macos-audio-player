import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistorySearchClearTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-search-clear-\(UUID().uuidString)")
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

    func testClearSearchShowsEveryHistoryRecord() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistorySearchText = "bad"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertTrue(model.canClearErrorHistorySearch)
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistorySearchText, "")
        XCTAssertFalse(model.isErrorHistorySearchActive)
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testClearSearchDoesNothingWhenSearchIsEmpty() throws {
        let (model, _, _, _) = try failMixedTracks()
        XCTAssertFalse(model.canClearErrorHistorySearch)
        XCTAssertFalse(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistorySearchText, "")
    }

    func testWhitespaceOnlySearchCannotBeCleared() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistorySearchText = "   "
        XCTAssertFalse(model.canClearErrorHistorySearch)
        XCTAssertFalse(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistorySearchText, "   ")
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testClearSearchKeepsStoredHistory() throws {
        let (model, _, _, _) = try failMixedTracks()
        let stored = model.errorHistory
        model.errorHistorySearchText = "gone"
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistory, stored)
    }

    func testClearSearchKeepsReasonAndResultFilters() throws {
        let (model, _, notes, _) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        model.errorHistoryResultFilter = .skipped
        model.errorHistorySearchText = "notes"
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistoryFilter, .unsupported)
        XCTAssertEqual(model.errorHistoryResultFilter, .skipped)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
    }

    func testClearSearchRestoresFilteredBulkTargets() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "missing-title"
        XCTAssertEqual(model.filteredErrorHistoryTrackCount, 0)
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.filteredErrorHistoryTrackCount, 3)
    }

    func testClearSearchKeepsFailureMarks() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistorySearchText = "bad"
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testClearSearchAfterNoMatchesAndHistoryRenders() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistorySearchText = "missing-title"
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        render(PlaybackErrorHistoryList(model: model))
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        render(PlaybackErrorHistoryList(model: model))
    }
}
