import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistorySearchClearEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-search-clear-edge-\(UUID().uuidString)")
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

    func testSecondClearSearchDoesNothing() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "bad"
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertFalse(model.canClearErrorHistorySearch)
        XCTAssertFalse(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistorySearchText, "")
    }

    func testZeroWidthSpaceOnlySearchCannotBeCleared() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistorySearchText = "\u{200B}"
        XCTAssertFalse(model.canClearErrorHistorySearch)
        XCTAssertFalse(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistorySearchText, "\u{200B}")
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testClearSearchRestoresStoredHistoryOrder() throws {
        let (model, _, _, _) = try failMixedTracks()
        let order = model.errorHistory.map(\.trackID)
        model.errorHistorySearchText = "gone"
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), order)
    }

    func testClearingHistoryKeepsSearchClearAvailable() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "gone"
        model.clearErrorHistory()
        XCTAssertTrue(model.canClearErrorHistorySearch)
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistorySearchText, "")
        XCTAssertTrue(model.errorHistory.isEmpty)
    }

    func testClearSearchDoesNotChangeLibrarySearch() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.searchText = "bad"
        model.errorHistorySearchText = "gone"
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.searchText, "bad")
        XCTAssertEqual(model.errorHistorySearchText, "")
    }

    func testClearSearchAfterSuccessfulRetryStillShowsRetriedRecord() throws {
        let (model, bad, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistorySearchText = "notes"
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertTrue(model.visibleErrorHistory.contains { $0.trackID == bad.id && $0.result == .retriedSuccessfully })
    }

    func testClearSearchDoesNotChangeFailedSectionReason() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.selectedSection = .failed
        model.failedTrackFilter = .missing
        model.errorHistorySearchText = "bad"
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.failedTrackFilter, .missing)
    }

    func testClearSearchKeepsResultFilterAndHistoryRenders() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.errorHistoryResultFilter = .stopped
        model.errorHistorySearchText = "bad"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertTrue(model.clearErrorHistorySearch())
        XCTAssertEqual(model.errorHistoryResultFilter, .stopped)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        render(PlaybackErrorHistoryList(model: model))
    }
}
