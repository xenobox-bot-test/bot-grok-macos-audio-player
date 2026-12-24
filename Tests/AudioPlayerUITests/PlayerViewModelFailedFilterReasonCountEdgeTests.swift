import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedFilterReasonCountEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-filter-reason-count-edge-\(UUID().uuidString)")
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

    func testSearchDoesNotChangeReasonCounts() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        model.searchText = "notes"
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures (3)")
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged (1)")
        XCTAssertEqual(model.failedTrackFilterTitle(.unsupported), "Unsupported (1)")
        XCTAssertEqual(model.failedTrackFilterTitle(.missing), "Missing (1)")
    }

    func testClearFilteredDropsMatchingReasonCount() throws {
        let (model, bad, notes, _, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.clearFilteredFailedMarks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged")
        XCTAssertEqual(model.failedTrackFilterTitle(.unsupported), "Unsupported (1)")
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures (2)")
        XCTAssertTrue(model.isFailedTrack(notes.id))
    }

    func testRemoveFilteredDropsMatchingReasonCount() throws {
        let (model, _, notes, _, _) = try failMixedTracks()
        model.failedTrackFilter = .unsupported
        XCTAssertEqual(model.removeFilteredFailedTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertEqual(model.failedTrackFilterTitle(.unsupported), "Unsupported")
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged (1)")
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures (2)")
    }

    func testSuccessfulFilteredRetryDropsReasonCount() throws {
        let (model, bad, _, _, _) = try failMixedTracks()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.retryFilteredFailedTracks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged")
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures (2)")
    }

    func testTwoDamagedTracksShareOneReasonCount() throws {
        let bad = try broken("bad")
        let otherBad = try broken("other-bad")
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([bad, otherBad, notes, good])
        model.playWithRecovery()
        XCTAssertEqual(model.failedTrackCount(matching: .damaged), 2)
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged (2)")
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures (3)")
    }

    func testDismissingBannerKeepsReasonCounts() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        model.dismissErrorBanner()
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures (3)")
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged (1)")
        XCTAssertEqual(model.failedTrackFilterTitle(.missing), "Missing (1)")
    }

    func testNoFailuresKeepPlainTitles() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        model.select(section: .failed)
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures")
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged")
        XCTAssertEqual(model.failedTrackFilterTitle(.unsupported), "Unsupported")
        XCTAssertEqual(model.failedTrackFilterTitle(.missing), "Missing")
        XCTAssertEqual(model.failedTrackFilterTitle(.other), "Other")
    }

    func testClearAllFailuresResetsReasonTitlesAndRenders() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        XCTAssertEqual(model.clearAllFailedMarks(), 3)
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures")
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged")
        XCTAssertEqual(model.failedTrackFilterTitle(.unsupported), "Unsupported")
        XCTAssertEqual(model.failedTrackFilterTitle(.missing), "Missing")
        render(LibraryTrackListView(model: model))
    }
}
