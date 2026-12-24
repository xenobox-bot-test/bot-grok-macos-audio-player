import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRemoveAllFailedTracksEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("remove-all-failed-edge-\(UUID().uuidString)")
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

    func testRemoveAllFailedTracksDropsUnsupportedFailedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == notes.id }))
    }

    func testRemoveAllFailedTracksDropsMissingFailedTrack() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == gone.id }))
    }

    func testRemoveAllFailedTracksAfterClearingHistoryRemovesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.clearErrorHistory()
        XCTAssertEqual(model.removeAllFailedTracks(), 0)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testDismissingBannerStillAllowsRemoveAllFailedTracks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRemoveAllFailedTracksRemovesTrackLeftOnlyInLibrary() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRemoveAllFailedTracksKeepsRemainingPlayableOrder() throws {
        let bad = try broken("bad")
        let first = try goodWAV("first")
        let last = try goodWAV("last")
        let model = makeModel([bad, first, last])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertEqual(model.library.map(\.id), [first.id, last.id])
        XCTAssertEqual(model.queue.map(\.id), [first.id, last.id])
    }

    func testRemoveAllFailedTracksOnEmptyLibraryRemovesNothing() throws {
        let model = makeModel([])
        XCTAssertEqual(model.removeAllFailedTracks(), 0)
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertTrue(model.queue.isEmpty)
    }

    func testRemoveAllFailedTracksStillRemovesTrackHiddenBySearch() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.searchText = "good"
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
    }
}
