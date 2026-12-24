import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryFilterResetTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-filter-reset-\(UUID().uuidString)")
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

    func testResetFromDamagedShowsEveryHistoryRecord() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertTrue(model.canResetErrorHistoryFilter)
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.errorHistoryFilter, .all)
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        XCTAssertFalse(model.canResetErrorHistoryFilter)
    }

    func testResetDoesNothingWhenHistoryFilterIsAlreadyAll() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        XCTAssertEqual(model.errorHistoryFilter, .all)
        XCTAssertFalse(model.canResetErrorHistoryFilter)
        XCTAssertFalse(model.resetErrorHistoryFilter())
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testResetKeepsStoredHistory() throws {
        let (model, _, _, _) = try failMixedTracks()
        let stored = model.errorHistory
        model.errorHistoryFilter = .missing
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.errorHistory, stored)
    }

    func testResetDoesNotChangeFailedSectionFilter() throws {
        let (model, bad, _, _) = try failMixedTracks()
        model.select(section: .failed)
        model.failedTrackFilter = .damaged
        model.errorHistoryFilter = .unsupported
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.failedTrackFilter, .damaged)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
    }

    func testResetFromEmptyOtherFilterShowsEveryHistoryRecord() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .other
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
    }

    func testResetAfterClearingHistoryKeepsEmptyList() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        model.clearErrorHistory()
        XCTAssertTrue(model.canResetErrorHistoryFilter)
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(model.errorHistoryFilter, .all)
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
    }

    func testResetKeepsFailureMarks() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testResetFromUnsupportedAndRenders() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [notes.id])
        render(PlaybackErrorHistoryList(model: model))
        XCTAssertTrue(model.resetErrorHistoryFilter())
        XCTAssertEqual(Set(model.visibleErrorHistory.map(\.trackID)), Set([bad.id, notes.id, gone.id]))
        render(PlaybackErrorHistoryList(model: model))
    }
}
