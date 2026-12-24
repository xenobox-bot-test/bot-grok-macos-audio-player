import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionQueueOnlyTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-queue-only-\(UUID().uuidString)")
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

    func testFailedSectionKeepsFailedTrackLeftOnlyInQueue() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        render(LibraryTrackListView(model: model))
    }

    func testFailedSectionDoesNotDuplicateTrackInLibraryAndQueue() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
    }

    func testFailedSectionDropsQueueOnlyTrackAfterSuccessfulRetry() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.select(section: .failed)
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testFailedSectionDropsQueueOnlyTrackWhenRemovedFromQueue() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        model.select(section: .failed)
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testSearchNarrowsQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        model.select(section: .failed)
        model.searchText = "good"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        model.searchText = "bad"
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
    }

    func testFailedSectionKeepsQueueOnlyUnsupportedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: notes.id))
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [notes.id])
    }

    func testFailedSectionListsLibraryFailureBeforeQueueOnlyFailure() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertEqual(model.failedTrackCount, 2)
        XCTAssertTrue(model.removeFromLibrary(trackID: first.id))
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [second.id, first.id])
    }

    func testOtherSectionsDoNotGainQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        model.select(section: .allTracks)
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == bad.id }))
        model.select(section: .queue)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
    }
}
