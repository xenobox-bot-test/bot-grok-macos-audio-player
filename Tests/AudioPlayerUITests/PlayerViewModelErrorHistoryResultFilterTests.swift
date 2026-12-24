import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryResultFilterTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-result-filter-\(UUID().uuidString)")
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

    func testAllResultsShowsEveryHistoryRecord() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        XCTAssertEqual(model.errorHistoryResultFilter, .all)
        XCTAssertFalse(model.isErrorHistoryResultFilterActive)
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        XCTAssertTrue(model.errorHistory.allSatisfy { $0.result == .skippedToNextTrack })
    }

    func testSkippedResultShowsSkippedHistoryRecords() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.isErrorHistoryResultFilterActive)
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testRetriedResultShowsSuccessfullyRetriedRecord() throws {
        let (model, bad, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistoryResultFilter = .retried
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertEqual(model.visibleErrorHistory.first?.result, .retriedSuccessfully)
    }

    func testStoppedResultShowsManualPolicyStop() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistory.first?.result, .stoppedByPolicy)
        model.errorHistoryResultFilter = .stopped
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
    }

    func testResultFilterCombinesWithReasonFilter() throws {
        let (model, bad, notes, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistoryFilter = .damaged
        model.errorHistoryResultFilter = .retried
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
    }

    func testResultFilterDoesNotChangeStoredHistory() throws {
        let (model, _, _, _) = try failMixedTracks()
        let stored = model.errorHistory
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertEqual(model.errorHistory, stored)
    }

    func testResultTitlesCountMatchingHistoryRecords() throws {
        let (model, bad, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.all), "All results (\(model.errorHistory.count))")
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.skipped), "Skipped (2)")
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.retried), "Retried (1)")
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.stopped), "Stopped")
        XCTAssertEqual(model.errorHistoryResultFilterTitle(.waiting), "Waiting")
    }

    func testEmptyRetriedResultAndStoppedHistoryRender() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        render(PlaybackErrorHistoryList(model: model))
        let stopped = try broken("stopped")
        let good = try goodWAV("later")
        let manual = makeModel([stopped, good])
        manual.setErrorRecoveryPolicy(.manual)
        manual.playWithRecovery()
        manual.errorHistoryResultFilter = .stopped
        XCTAssertEqual(manual.visibleErrorHistory.map(\.trackID), [stopped.id])
        render(PlaybackErrorHistoryList(model: manual))
    }
}
