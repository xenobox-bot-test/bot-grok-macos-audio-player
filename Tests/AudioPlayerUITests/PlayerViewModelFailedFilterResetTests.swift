import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedFilterResetTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-filter-reset-\(UUID().uuidString)")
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

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func failMixedTracks() throws -> (PlayerViewModel, AudioTrack, AudioTrack, AudioTrack, AudioTrack) {
        let bad = try broken("bad")
        let notes = try broken("notes", ext: "txt")
        let gone = missing("gone")
        let good = try goodWAV("good")
        let model = makeModel([bad, notes, gone, good])
        model.playWithRecovery()
        model.select(section: .failed)
        return (model, bad, notes, gone, good)
    }

    func testResetFromDamagedShowsEveryFailedTrack() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        XCTAssertTrue(model.canResetFailedTrackFilter)
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(model.failedTrackFilter, .all)
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), Set([bad.id, notes.id, gone.id]))
        XCTAssertFalse(model.canResetFailedTrackFilter)
    }

    func testResetDoesNothingWhenFilterIsAlreadyAll() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        XCTAssertEqual(model.failedTrackFilter, .all)
        XCTAssertFalse(model.canResetFailedTrackFilter)
        XCTAssertFalse(model.resetFailedTrackFilter())
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), Set([bad.id, notes.id, gone.id]))
    }

    func testResetDoesNothingOutsideFailedSection() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .unsupported
        model.select(section: .allTracks)
        XCTAssertFalse(model.canResetFailedTrackFilter)
        XCTAssertFalse(model.resetFailedTrackFilter())
        XCTAssertEqual(model.failedTrackFilter, .unsupported)
    }

    func testResetKeepsFailureMarks() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .missing
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertEqual(model.library.count, 4)
    }

    func testResetAfterClearingMatchingReasonShowsRemainingFailures() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), Set([notes.id, gone.id]))
    }

    func testResetKeepsSearchText() throws {
        let (model, _, notes, _, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        model.searchText = "notes"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(model.searchText, "notes")
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id])
    }

    func testResetShowsQueueOnlyFailedTrackHiddenByReason() throws {
        let notes = try broken("notes", ext: "txt")
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([notes, bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: notes.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == notes.id }))
        model.select(section: .failed)
        model.failedTrackFilter = .damaged
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == notes.id }))
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == notes.id }))
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
    }

    func testResetFromEmptyOtherFilterAndRenders() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .other
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.canResetFailedTrackFilter)
        render(LibraryTrackListView(model: model))
        XCTAssertTrue(model.resetFailedTrackFilter())
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), Set([bad.id, notes.id, gone.id]))
        render(LibraryTrackListView(model: model))
    }
}
