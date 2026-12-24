import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionReasonFilterTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-reason-filter-\(UUID().uuidString)")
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

    func testFailedSectionShowsEveryFailedTrackByDefault() throws {
        let (model, bad, notes, gone, good) = try failMixedTracks()
        XCTAssertEqual(model.failedTrackFilter, .all)
        XCTAssertFalse(model.isFailedTrackFilterActive)
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), Set([bad.id, notes.id, gone.id]))
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == good.id }))
    }

    func testDamagedFilterShowsOnlyDamagedFailedTracks() throws {
        let (model, bad, notes, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertTrue(model.isFailedTrackFilterActive)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == notes.id }))
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == gone.id }))
    }

    func testUnsupportedFilterShowsOnlyUnsupportedFailedTracks() throws {
        let (model, _, notes, _, _) = try failMixedTracks()
        model.failedTrackFilter = .unsupported
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id])
    }

    func testMissingFilterShowsOnlyMissingFailedTracks() throws {
        let (model, _, _, gone, _) = try failMixedTracks()
        model.failedTrackFilter = .missing
        XCTAssertEqual(model.visibleTracks.map(\.id), [gone.id])
    }

    func testReasonFilterDoesNotChangeOtherSections() throws {
        let (model, bad, notes, gone, good) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        model.select(section: .allTracks)
        XCTAssertFalse(model.isFailedTrackFilterActive)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id, notes.id, gone.id, good.id])
    }

    func testReasonFilterCombinesWithSearch() throws {
        let bad = try broken("alpha-bad")
        let otherBad = try broken("beta-bad")
        let notes = try broken("alpha-notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([bad, otherBad, notes, good])
        model.playWithRecovery()
        model.select(section: .failed)
        model.failedTrackFilter = .damaged
        model.searchText = "alpha"
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
    }

    func testReasonFilterIncludesQueueOnlyFailedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: notes.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == notes.id }))
        model.select(section: .failed)
        model.failedTrackFilter = .unsupported
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id])
        model.failedTrackFilter = .damaged
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testFailedSectionRendersReasonFilter() throws {
        let (model, bad, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        render(LibraryTrackListView(model: model))
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        XCTAssertEqual(FailedTrackFilter.allCases.map(\.title), ["All failures", "Damaged", "Unsupported", "Missing", "Other"])
        XCTAssertTrue(FailedTrackFilter.other.matches(.failedToStart))
        XCTAssertTrue(FailedTrackFilter.other.matches(.unknown("x")))
        XCTAssertFalse(FailedTrackFilter.other.matches(.corruptedFile))
    }
}
