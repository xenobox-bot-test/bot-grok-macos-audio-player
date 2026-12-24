import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedFilterReasonCountTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-filter-reason-counts-\(UUID().uuidString)")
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

    func testAllFilterTitleCountsEveryPresentFailedTrack() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        XCTAssertEqual(model.failedTrackCount(matching: .all), 3)
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures (3)")
    }

    func testReasonTitlesCountOnlyMatchingFailures() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        XCTAssertEqual(model.failedTrackCount(matching: .damaged), 1)
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged (1)")
        XCTAssertEqual(model.failedTrackCount(matching: .unsupported), 1)
        XCTAssertEqual(model.failedTrackFilterTitle(.unsupported), "Unsupported (1)")
        XCTAssertEqual(model.failedTrackCount(matching: .missing), 1)
        XCTAssertEqual(model.failedTrackFilterTitle(.missing), "Missing (1)")
    }

    func testEmptyReasonKeepsPlainTitle() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        XCTAssertEqual(model.failedTrackCount(matching: .other), 0)
        XCTAssertEqual(model.failedTrackFilterTitle(.other), "Other")
    }

    func testQueueOnlyFailedTrackIsCounted() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: notes.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == notes.id }))
        XCTAssertEqual(model.failedTrackCount(matching: .unsupported), 1)
        XCTAssertEqual(model.failedTrackFilterTitle(.unsupported), "Unsupported (1)")
        XCTAssertEqual(model.failedTrackCount(matching: .all), 1)
    }

    func testClearedFailureIsNotCounted() throws {
        let (model, bad, _, _, _) = try failMixedTracks()
        XCTAssertTrue(model.clearFailedMark(id: bad.id))
        XCTAssertEqual(model.failedTrackCount(matching: .damaged), 0)
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged")
        XCTAssertEqual(model.failedTrackCount(matching: .all), 2)
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures (2)")
    }

    func testTrackInLibraryAndQueueIsCountedOnce() throws {
        let (model, bad, _, _, _) = try failMixedTracks()
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.failedTrackCount(matching: .damaged), 1)
    }

    func testFailureRemovedFromLibraryAndQueueIsNotCounted() throws {
        let bad = try broken("bad")
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([bad, notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.failedTrackCount(matching: .damaged), 0)
        XCTAssertEqual(model.failedTrackFilterTitle(.damaged), "Damaged")
        XCTAssertEqual(model.failedTrackCount(matching: .all), 1)
    }

    func testSelectedFilterDoesNotChangeOtherReasonCountsAndRenders() throws {
        let (model, _, _, _, _) = try failMixedTracks()
        model.failedTrackFilter = .damaged
        XCTAssertEqual(model.failedTrackFilterTitle(.unsupported), "Unsupported (1)")
        XCTAssertEqual(model.failedTrackFilterTitle(.missing), "Missing (1)")
        XCTAssertEqual(model.failedTrackFilterTitle(.all), "All failures (3)")
        render(LibraryTrackListView(model: model))
    }
}
