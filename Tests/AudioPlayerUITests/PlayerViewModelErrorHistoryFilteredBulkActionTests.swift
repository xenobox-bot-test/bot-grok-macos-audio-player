import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryFilteredBulkActionTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-filtered-bulk-\(UUID().uuidString)")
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

    func testClearFilteredDamagedHistoryMarksKeepsOtherFailures() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.filteredErrorHistoryTrackIDs, [bad.id])
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRemoveFilteredUnsupportedHistoryTracksKeepsOtherFailures() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        XCTAssertEqual(model.filteredErrorHistoryTrackIDs, [notes.id])
        XCTAssertEqual(model.removeFilteredErrorHistoryTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testRetryFilteredDamagedHistoryTrackSucceedsAfterRepair() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.retryFilteredErrorHistoryTracks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testAllHistoryFilterCoversEveryPresentFailedTrack() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        XCTAssertEqual(model.errorHistoryFilter, .all)
        XCTAssertEqual(Set(model.filteredErrorHistoryTrackIDs), Set([bad.id, notes.id, gone.id]))
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 3)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isFailedTrack(notes.id))
        XCTAssertFalse(model.isFailedTrack(gone.id))
    }

    func testRetriedSuccessfullyRecordIsNotAFilteredHistoryTarget() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackID), [bad.id])
        XCTAssertTrue(model.filteredErrorHistoryTrackIDs.isEmpty)
        XCTAssertFalse(model.canClearFilteredErrorHistoryMarks)
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 0)
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testQueueOnlyFailedTrackIsIncludedInFilteredHistoryActions() throws {
        let (model, bad, _, _) = try failMixedTracks()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.controller.queue.contains(where: { $0.id == bad.id }))
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.filteredErrorHistoryTrackIDs, [bad.id])
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testEmptyOtherHistoryFilterDoesNothing() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.errorHistoryFilter = .other
        XCTAssertTrue(model.filteredErrorHistoryTrackIDs.isEmpty)
        XCTAssertFalse(model.canRetryFilteredErrorHistoryTracks)
        XCTAssertFalse(model.canRemoveFilteredErrorHistoryTracks)
        XCTAssertFalse(model.canClearFilteredErrorHistoryMarks)
        XCTAssertEqual(model.retryFilteredErrorHistoryTracks(), 0)
        XCTAssertEqual(model.removeFilteredErrorHistoryTracks(), 0)
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testFilteredHistoryActionsDoNotChangeFailedSectionFilterAndRender() throws {
        let (model, bad, notes, gone) = try failMixedTracks()
        model.select(section: .failed)
        model.failedTrackFilter = .unsupported
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.filteredErrorHistoryTrackIDs, [gone.id])
        render(PlaybackErrorHistoryList(model: model))
        XCTAssertEqual(model.clearFilteredErrorHistoryMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertEqual(model.failedTrackFilter, .unsupported)
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id])
        render(PlaybackErrorHistoryList(model: model))
    }
}
