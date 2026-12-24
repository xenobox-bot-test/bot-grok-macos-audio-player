import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistorySearchTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-search-\(UUID().uuidString)")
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

    func testEmptySearchShowsEveryHistoryRecord() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        XCTAssertEqual(model.errorHistorySearchText, "")
        XCTAssertFalse(model.isErrorHistorySearchActive)
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testSearchShowsHistoryRecordsWhoseTitleContainsQuery() throws {
        let (model, _, notes, _) = try failMixedTracks()
        model.errorHistorySearchText = "note"
        XCTAssertTrue(model.isErrorHistorySearchActive)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
    }

    func testSearchIgnoresLetterCase() throws {
        let (model, bad, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "BAD"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
    }

    func testSearchWithNoMatchingTitleShowsNoRecords() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "missing-title"
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertEqual(model.errorHistory.count, 3)
    }

    func testSearchCombinesWithReasonFilter() throws {
        let (model, bad, notes, _) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        model.errorHistorySearchText = "bad"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        model.errorHistorySearchText = "notes"
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
    }

    func testSearchCombinesWithResultFilter() throws {
        let (model, bad, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistoryResultFilter = .retried
        model.errorHistorySearchText = "bad"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
    }

    func testSearchDoesNotChangeStoredHistory() throws {
        let (model, _, _, _) = try failMixedTracks()
        let stored = model.errorHistory
        model.errorHistorySearchText = "gone"
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
        XCTAssertEqual(model.errorHistory, stored)
    }

    func testWhitespaceSearchIsInactiveAndHistoryRenders() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistorySearchText = "   "
        XCTAssertFalse(model.isErrorHistorySearchActive)
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistorySearchText = "gone"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [gone.id])
        render(PlaybackErrorHistoryList(model: model))
    }
}
