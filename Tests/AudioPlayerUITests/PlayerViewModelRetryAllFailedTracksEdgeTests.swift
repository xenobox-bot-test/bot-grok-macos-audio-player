import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRetryAllFailedTracksEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("retry-all-failed-edge-\(UUID().uuidString)")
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

    private func repair(_ track: AudioTrack) throws {
        try SilentWAV.data(duration: 1).write(to: track.url)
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

    func testRetryAllFailedTracksLeavesUnsupportedTrackFailed() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == notes.id }))
    }

    func testRetryAllFailedTracksLeavesMissingTrackFailed() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
        XCTAssertTrue(model.isFailedTrack(gone.id))
    }

    func testRetryAllFailedTracksAfterClearingHistoryRetriesNothing() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.clearErrorHistory()
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testDismissingBannerStillAllowsRetryAllFailedTracks() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.dismissErrorBanner()
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testRetryAllFailedTracksRetriesRepairedTrackLeftOnlyInQueue() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testRetryAllFailedTracksRetriesRepairedTrackLeftOnlyInLibrary() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testRetryAllFailedTracksOnEmptyLibraryRetriesNothing() throws {
        let model = makeModel([])
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertTrue(model.queue.isEmpty)
    }

    func testRetryAllFailedTracksStillRetriesRepairedTrackHiddenBySearch() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.searchText = "good"
        XCTAssertFalse(model.visibleTracks.contains(where: { $0.id == bad.id }))
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
    }
}
