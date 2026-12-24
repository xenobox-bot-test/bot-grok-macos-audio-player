import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryReasonFilterTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-reason-filter-\(UUID().uuidString)")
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

    func testAllFilterShowsEveryHistoryRecord() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        XCTAssertEqual(model.errorHistoryFilter, .all)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), model.errorHistory.map(\.trackID))
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        XCTAssertFalse(model.isErrorHistoryFilterActive)
    }

    func testDamagedFilterShowsOnlyDamagedHistory() throws {
        let (model, bad, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertTrue(model.isErrorHistoryFilterActive)
    }

    func testUnsupportedFilterShowsOnlyUnsupportedHistory() throws {
        let (model, _, notes, _) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
    }

    func testMissingFilterShowsOnlyMissingHistory() throws {
        let (model, _, _, gone) = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [gone.id])
    }

    func testOtherFilterHidesKnownReasons() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .other
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertFalse(model.errorHistory.isEmpty)
    }

    func testFilterDoesNotChangeStoredHistory() throws {
        let (model, _, _, _) = try failMixedTracks()
        let stored = model.errorHistory
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.errorHistory, stored)
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
    }

    func testFilterTitlesCountMatchingHistoryRecords() throws {
        let (model, _, _, _) = try failMixedTracks()
        XCTAssertEqual(model.errorHistoryFilterTitle(.all), "All failures (\(model.errorHistory.count))")
        XCTAssertEqual(model.errorHistoryFilterTitle(.damaged), "Damaged (1)")
        XCTAssertEqual(model.errorHistoryFilterTitle(.unsupported), "Unsupported (1)")
        XCTAssertEqual(model.errorHistoryFilterTitle(.missing), "Missing (1)")
        XCTAssertEqual(model.errorHistoryFilterTitle(.other), "Other")
    }

    func testHistoryReasonFilterDoesNotChangeFailedSectionFilterAndRenders() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.select(section: .failed)
        model.failedTrackFilter = .damaged
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.failedTrackFilter, .damaged)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
        XCTAssertTrue(model.isFailedTrack(gone.id))
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistoryFilter = .other
        render(PlaybackErrorHistoryList(model: model))
    }
}
