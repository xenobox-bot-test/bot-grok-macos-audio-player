import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryReasonFilterEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-reason-filter-edge-\(UUID().uuidString)")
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

    private func render<V: View>(_ view: V, width: CGFloat = 420, height: CGFloat = 280) {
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

    func testEmptyHistoryKeepsPlainFilterTitles() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertEqual(model.errorHistoryFilterTitle(.all), "All failures")
        XCTAssertEqual(model.errorHistoryFilterTitle(.damaged), "Damaged")
        XCTAssertEqual(model.errorHistoryFilterTitle(.unsupported), "Unsupported")
        XCTAssertEqual(model.errorHistoryFilterTitle(.missing), "Missing")
        XCTAssertEqual(model.errorHistoryFilterTitle(.other), "Other")
    }

    func testReturningToAllShowsEveryHistoryRecordAgain() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        model.errorHistoryFilter = .all
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        XCTAssertFalse(model.isErrorHistoryFilterActive)
    }

    func testClearingHistoryEmptiesFilteredListAndResetsTitles() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
        model.clearErrorHistory()
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertEqual(model.errorHistoryFilter, .unsupported)
        XCTAssertEqual(model.errorHistoryFilterTitle(.all), "All failures")
        XCTAssertEqual(model.errorHistoryFilterTitle(.unsupported), "Unsupported")
    }

    func testClearingFailedMarkRemovesThatTrackFromFilteredHistory() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        model.errorHistoryFilter = .damaged
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertEqual(model.errorHistoryFilterTitle(.damaged), "Damaged")
        model.errorHistoryFilter = .all
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([notes.id, gone.id]))
    }

    func testSuccessfulRetryKeepsRecordUnderItsReason() throws {
        let (model, bad, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertEqual(model.visibleErrorHistory.first?.result, .retriedSuccessfully)
        XCTAssertEqual(model.errorHistoryFilterTitle(.damaged), "Damaged (1)")
    }

    func testTwoDamagedRecordsShareOneHistoryReasonCount() throws {
        let bad = try broken("bad")
        let otherBad = try broken("other-bad")
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([bad, otherBad, notes, good])
        model.playWithRecovery()
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, otherBad.id]))
        XCTAssertEqual(model.errorHistoryFilterTitle(.damaged), "Damaged (2)")
        XCTAssertEqual(model.errorHistoryFilterTitle(.unsupported), "Unsupported (1)")
    }

    func testDismissingBannerKeepsHistoryReasonFilter() throws {
        let (model, _, notes, _) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertEqual(model.errorHistoryFilter, .unsupported)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
    }

    func testEmptyOtherFilterAndClearedHistoryRender() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .other
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        render(PlaybackErrorHistoryList(model: model))
        model.clearErrorHistory()
        render(PlaybackErrorHistoryList(model: model))
    }
}
