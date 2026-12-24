import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryResultFilterResetEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-result-filter-reset-edge-\(UUID().uuidString)")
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

    private func failMixedTracksAndRetryDamaged() throws -> (PlayerViewModel, AudioTrack, AudioTrack, AudioTrack) {
        let (model, bad, notes, gone) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        return (model, bad, notes, gone)
    }

    func testSecondResultResetDoesNothing() throws {
        let (model, _, _, _) = try failMixedTracksAndRetryDamaged()
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertFalse(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.errorHistoryResultFilter, .all)
        XCTAssertFalse(model.canResetErrorHistoryResultFilter)
    }

    func testResetFromSkippedRestoresStoredHistoryOrder() throws {
        let (model, _, _, _) = try failMixedTracksAndRetryDamaged()
        let storedIDs = model.errorHistory.map(\.id)
        model.errorHistoryResultFilter = .skipped
        XCTAssertEqual(model.visibleErrorHistory.count, 2)
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.visibleErrorHistory.map(\.id), storedIDs)
    }

    func testDismissingBannerKeepsResultResetAvailable() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.errorHistoryResultFilter = .stopped
        model.dismissErrorBanner()
        XCTAssertTrue(model.canResetErrorHistoryResultFilter)
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.errorHistoryResultFilter, .all)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
    }

    func testResetKeepsResultTitles() throws {
        let (model, _, _, _) = try failMixedTracksAndRetryDamaged()
        let skippedTitle = model.errorHistoryResultFilterTitle(.skipped)
        let retriedTitle = model.errorHistoryResultFilterTitle(.retried)
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.skipped), skippedTitle)
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.retried), retriedTitle)
        XCTAssertEqual(skippedTitle, "Skipped (2)")
        XCTAssertEqual(retriedTitle, "Retried (1)")
    }

    func testResetAfterSuccessfulRetryStillShowsRetriedRecord() throws {
        let (model, bad, _, _) = try failMixedTracksAndRetryDamaged()
        model.errorHistoryResultFilter = .skipped
        XCTAssertNil(model.visibleErrorHistory.first(where: { $0.trackID == bad.id }))
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.visibleErrorHistory.first(where: { $0.trackID == bad.id })?.result, .retriedSuccessfully)
    }

    func testResetDoesNotChangeFailedSectionReason() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .missing
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.failedTrackFilter, .missing)
    }

    func testResetRestoresFilteredBulkTargetsHiddenByRetriedResult() throws {
        let (model, _, notes, gone) = try failMixedTracksAndRetryDamaged()
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.filteredErrorHistoryTrackIDs.isEmpty)
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(Set(model.filteredErrorHistoryTrackIDs), Set([notes.id, gone.id]))
        XCTAssertTrue(model.canClearFilteredErrorHistoryMarks)
    }

    func testResetFromFailureLimitStopAndRenders() throws {
        let first = try broken("first")
        let good = try goodWAV("good")
        let model = makeModel([first, good])
        model.setConsecutiveFailureLimit(1)
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistory.first?.result, .stoppedAtFailureLimit)
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [first.id])
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistoryResultFilter = .waiting
        render(PlaybackErrorHistoryList(model: model))
    }
}
