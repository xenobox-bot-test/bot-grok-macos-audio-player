import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionReasonFilterEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-reason-filter-edge-\(UUID().uuidString)")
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

    func testReturningFilterToAllRestoresEveryFailedTrack() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        model.failedTrackFilter = .all
        XCTAssertFalse(model.isFailedTrackFilterActive)
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), Set([bad.id, notes.id, gone.id]))
    }

    func testSuccessfulRetryDropsTrackFromDamagedFilter() throws {
        let (model, bad, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testClearingFailureDropsTrackFromItsReasonFilter() throws {
        let (model, _, notes, _, _) = try failMixedTracks()
        model.failedTrackFilter = .unsupported
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id])
        XCTAssertTrue(model.clearFailedMark(id: notes.id))
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testRemovingFailedTrackDropsItFromItsReasonFilter() throws {
        let (model, _, _, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .missing
        XCTAssertEqual(model.visibleTracks.map(\.id), [gone.id])
        XCTAssertTrue(model.removeFailedTrack(id: gone.id))
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertFalse(model.library.contains(where: { $0.id == gone.id }))
    }

    func testOtherFilterIsEmptyWhenNoOtherFailureExists() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .other
        XCTAssertTrue(model.isFailedTrackFilterActive)
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testDismissingBannerKeepsReasonFilterResults() throws {
        let (model, bad, _, _, _) = try failMixedTracks()
        model.dismissErrorBanner()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
    }

    func testClearingAllFailuresEmptiesFilteredFailedSection() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertFalse(model.visibleTracks.isEmpty)
        XCTAssertGreaterThan(model.clearAllFailedMarks(), 0)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        model.failedTrackFilter = .all
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testReasonFilterStaysSelectedAfterLeavingFailedSection() throws {
        let (model, bad, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        model.select(section: .allTracks)
        model.select(section: .failed)
        XCTAssertEqual(model.failedTrackFilter, .damaged)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        render(LibraryTrackListView(model: model))
    }
}
