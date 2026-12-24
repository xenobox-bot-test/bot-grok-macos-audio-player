import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryVisibleCountEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-visible-count-edge-\(UUID().uuidString)")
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

    func testWhitespaceOnlySearchKeepsTotalRecordCount() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "   "
        XCTAssertFalse(model.isErrorHistorySearchActive)
        XCTAssertEqual(model.visibleErrorHistoryCount, 3)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "3 records")
    }

    func testReasonFilterAndSearchTogetherNarrowVisibleCount() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        model.errorHistorySearchText = "notes"
        XCTAssertEqual(model.visibleErrorHistoryCount, 0)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "0 of 3 records")
    }

    func testClearingSearchRestoresTotalRecordCount() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "gone"
        XCTAssertEqual(model.errorHistoryVisibleCountText, "1 of 3 records")
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistoryVisibleCountText, "3 records")
    }

    func testClearingHistoryShowsZeroRecords() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.clearErrorHistory()
        XCTAssertEqual(model.visibleErrorHistoryCount, 0)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "0 records")
    }

    func testLibrarySearchDoesNotChangeHistoryCount() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.searchText = "zzzz"
        XCTAssertEqual(model.visibleErrorHistoryCount, 3)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "3 records")
    }

    func testSuccessfulRetryKeepsRecordInVisibleCount() throws {
        let (model, bad, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertEqual(model.errorHistory.count, 3)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "3 records")
        model.errorHistoryResultFilter = .retried
        XCTAssertEqual(model.visibleErrorHistoryCount, 1)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "1 of 3 records")
    }

    func testCaseInsensitiveSearchCountsMatchingRecord() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "BAD"
        XCTAssertEqual(model.visibleErrorHistoryCount, 1)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "1 of 3 records")
    }

    func testResettingReasonFilterRestoresCountAndHistoryRenders() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.errorHistoryVisibleCountText, "1 of 3 records")
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.errorHistoryVisibleCountText, "3 records")
        render(PlaybackErrorHistoryList(model: model))
    }
}
