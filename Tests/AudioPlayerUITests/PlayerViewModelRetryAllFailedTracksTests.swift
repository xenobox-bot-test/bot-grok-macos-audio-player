import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRetryAllFailedTracksTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("retry-all-failed-\(UUID().uuidString)")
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

    private func broken(_ name: String) throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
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

    func testRetryAllFailedTracksRetriesRepairedTrack() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracks(), 1)
        XCTAssertFalse(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRetryAllFailedTracksLeavesStillBrokenTrackFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRetryAllFailedTracksWithNoFailuresRetriesNothing() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
        XCTAssertEqual(model.library.map(\.id), [good.id])
    }

    func testRetryAllFailedTracksRetriesEveryRepairedTrack() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertEqual(model.failedTrackCount, 2)
        try repair(first)
        try repair(second)
        XCTAssertEqual(model.retryAllFailedTracks(), 2)
        XCTAssertFalse(model.isFailedTrack(first.id))
        XCTAssertFalse(model.isFailedTrack(second.id))
    }

    func testRetryAllFailedTracksRetriesOnlyTheRepairedTrack() throws {
        let repaired = try broken("repaired")
        let stillBroken = try broken("still-broken")
        let good = try goodWAV("good")
        let model = makeModel([repaired, stillBroken, good])
        model.playWithRecovery()
        XCTAssertEqual(model.failedTrackCount, 2)
        try repair(repaired)
        XCTAssertEqual(model.retryAllFailedTracks(), 1)
        XCTAssertFalse(model.isFailedTrack(repaired.id))
        XCTAssertTrue(model.isFailedTrack(stillBroken.id))
    }

    func testRetryAllFailedTracksTwiceSucceedsNothingTheSecondTime() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracks(), 1)
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
    }

    func testRetryAllFailedTracksSkipsTrackRemovedFromLibraryAndQueue() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        try repair(bad)
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testErrorHistoryRendersRetryAllFailedButton() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
        XCTAssertEqual(model.retryAllFailedTracks(), 0)
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
    }
}
