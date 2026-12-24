import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRemoveFailedTrackEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("remove-failed-track-edge-\(UUID().uuidString)")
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

    func testRemovingUnsupportedFailedTrackDropsItFromLibrary() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.removeFailedTrack(id: notes.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == notes.id }))
    }

    func testRemovingMissingFailedTrackDropsItFromLibrary() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertTrue(model.removeFailedTrack(id: gone.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == gone.id }))
    }

    func testRemovingFailedTrackAlreadyRemovedFromQueueStillDropsItFromLibrary() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRemovingFailedTrackAlreadyRemovedFromLibraryStillDropsItFromQueue() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testRemovingTrackAfterSuccessfulRetryDoesNothing() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.removeFailedTrack(id: bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRemovingFailedTrackAfterClearingHistoryDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.clearErrorHistory()
        XCTAssertFalse(model.removeFailedTrack(id: bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testDismissingBannerStillAllowsRemovingFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRemovingFailedTrackHiddenBySearchStillRemovesIt() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.searchText = "good"
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        render(LibraryTrackListView(model: model))
    }
}
