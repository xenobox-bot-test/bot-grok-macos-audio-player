import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryResultFilterEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-result-filter-edge-\(UUID().uuidString)")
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

    private func render<V: View>(_ view: V, width: CGFloat = 520, height: CGFloat = 320) {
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

    func testStoppedResultShowsNoPlayableTrackRecords() throws {
        let first = try broken("first")
        let second = try broken("second")
        let model = makeModel([first, second])
        model.playWithRecovery()
        XCTAssertTrue(model.errorHistory.allSatisfy { $0.result == .stoppedNoPlayableTrack })
        model.errorHistoryResultFilter = .stopped
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([first.id, second.id]))
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
    }

    func testStoppedResultShowsFailureLimitRecords() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.setConsecutiveFailureLimit(1)
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistory.first?.result, .stoppedAtFailureLimit)
        model.errorHistoryResultFilter = .stopped
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [first.id])
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.stopped), "Stopped (1)")
    }

    func testClearingHistoryKeepsResultFilterAndShowsNoRecords() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryResultFilter = .skipped
        model.clearErrorHistory()
        XCTAssertEqual(model.errorHistoryResultFilter, .skipped)
        XCTAssertTrue(model.isErrorHistoryResultFilterActive)
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.skipped), "Skipped")
    }

    func testResettingReasonFilterKeepsResultFilter() throws {
        let (model, bad, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistoryFilter = .damaged
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.errorHistoryFilter, .all)
        XCTAssertEqual(model.errorHistoryResultFilter, .retried)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
    }

    func testResultFilterDoesNotChangeFailedSectionReason() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .missing
        model.errorHistoryResultFilter = .skipped
        XCTAssertEqual(model.failedTrackFilter, .missing)
        XCTAssertEqual(model.errorHistoryFilter, .all)
    }

    func testRetriedResultLeavesNoFilteredBulkTarget() throws {
        let (model, bad, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistoryResultFilter = .retried
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertTrue(model.filteredErrorHistoryTrackIDs.isEmpty)
        XCTAssertFalse(model.canRetryFilteredErrorHistoryTracks)
        XCTAssertFalse(model.canRemoveFilteredErrorHistoryTracks)
        XCTAssertFalse(model.canClearFilteredErrorHistoryMarks)
    }

    func testSkippedResultKeepsFilteredBulkTargets() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryResultFilter = .skipped
        XCTAssertEqual(Set(model.filteredErrorHistoryTrackIDs), Set([bad.id, notes.id, gone.id]))
        XCTAssertTrue(model.canClearFilteredErrorHistoryMarks)
    }

    func testWaitingResultIsEmptyAndStoppedHistoryRenders() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryResultFilter = .waiting
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.waiting), "Waiting")
        render(PlaybackErrorHistoryList(model: model))
        let first = try broken("limit")
        let good = try goodWAV("after")
        let limited = makeModel([first, good])
        limited.setConsecutiveFailureLimit(1)
        limited.playWithRecovery()
        limited.errorHistoryResultFilter = .stopped
        XCTAssertEqual(limited.visibleErrorHistory.map(\.trackID), [first.id])
        render(PlaybackErrorHistoryList(model: limited))
    }
}
