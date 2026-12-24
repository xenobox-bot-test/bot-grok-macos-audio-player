import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryResultFilterResetTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-result-filter-reset-\(UUID().uuidString)")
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

    func testResetFromRetriedShowsEveryHistoryRecord() throws {
        let (model, bad, notes, gone) = try failMixedTracksAndRetryDamaged()
        model.errorHistoryResultFilter = .retried
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertTrue(model.canResetErrorHistoryResultFilter)
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.errorHistoryResultFilter, .all)
        XCTAssertFalse(model.isErrorHistoryResultFilterActive)
        XCTAssertFalse(model.canResetErrorHistoryResultFilter)
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testResetWhenAlreadyAllResultsDoesNothing() throws {
        let (model, _, _, _) = try failMixedTracks()
        XCTAssertFalse(model.canResetErrorHistoryResultFilter)
        XCTAssertFalse(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.errorHistoryResultFilter, .all)
    }

    func testResetKeepsStoredHistory() throws {
        let (model, _, _, _) = try failMixedTracksAndRetryDamaged()
        let stored = model.errorHistory
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.errorHistory, stored)
    }

    func testResetDoesNotChangeReasonFilter() throws {
        let (model, bad, _, _) = try failMixedTracksAndRetryDamaged()
        model.errorHistoryFilter = .damaged
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.errorHistoryFilter, .damaged)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
    }

    func testEmptyStoppedResultResetsToStoredHistory() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryResultFilter = .stopped
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testResetAfterClearingHistoryKeepsEmptyList() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryResultFilter = .skipped
        model.clearErrorHistory()
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
    }

    func testResetKeepsFailureMarks() throws {
        let (model, _, notes, gone) = try failMixedTracksAndRetryDamaged()
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testStoppedResetAndHistoryRender() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.errorHistoryResultFilter = .stopped
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertTrue(model.resetErrorHistoryResultFilter())
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistoryResultFilter = .waiting
        render(PlaybackErrorHistoryList(model: model))
    }
}
