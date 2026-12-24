import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryFilterResetEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-filter-reset-edge-\(UUID().uuidString)")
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

    func testSecondResetDoesNothing() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertFalse(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.errorHistoryFilter, .all)
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testResetFromUnsupportedShowsEveryHistoryRecordInStoredOrder() throws {
        let (model, _, notes, _) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.visibleErrorHistory.map(\.id), model.errorHistory.map(\.id))
    }

    func testResetAfterClearingMatchingReasonShowsRemainingHistory() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([notes.id, gone.id]))
    }

    func testDismissingBannerKeepsHistoryResetAvailable() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .missing
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertTrue(model.canResetErrorHistoryFilter)
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testResetKeepsHistoryReasonTitles() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        let all = model.errorHistoryFilterTitle(.all)
        let damaged = model.errorHistoryFilterTitle(.damaged)
        let unsupported = model.errorHistoryFilterTitle(.unsupported)
        let missingTitle = model.errorHistoryFilterTitle(.missing)
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.errorHistoryFilterTitle(.all), all)
        XCTAssertEqual(model.errorHistoryFilterTitle(.damaged), damaged)
        XCTAssertEqual(model.errorHistoryFilterTitle(.unsupported), unsupported)
        XCTAssertEqual(model.errorHistoryFilterTitle(.missing), missingTitle)
    }

    func testResetAfterSuccessfulRetryStillShowsRetriedRecord() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertEqual(model.visibleErrorHistory.first?.result, .retriedSuccessfully)
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        XCTAssertEqual(model.visibleErrorHistory.first(where: { $0.trackID == bad.id })?.result, .retriedSuccessfully)
    }

    func testResetDoesNotChangeFailedSectionReason() throws {
        let (model, _, notes, _) = try failMixedTracks()
        model.select(section: .failed)
        model.failedTrackFilter = .unsupported
        model.errorHistoryFilter = .missing
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.failedTrackFilter, .unsupported)
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id])
        XCTAssertTrue(model.canResetFailedTrackFilter)
    }

    func testResetFromMissingFilterAndRenders() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [gone.id])
        render(PlaybackErrorHistoryList(model: model))
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        render(PlaybackErrorHistoryList(model: model))
    }
}
