import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRemoveAllFailedTracksTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("remove-all-failed-\(UUID().uuidString)")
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

    func testRemoveAllFailedTracksDropsEveryFailedTrack() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertEqual(model.failedTrackCount, 2)
        XCTAssertEqual(model.removeAllFailedTracks(), 2)
        XCTAssertFalse(model.library.contains(where: { $0.id == first.id }))
        XCTAssertFalse(model.library.contains(where: { $0.id == second.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == first.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == second.id }))
    }

    func testRemoveAllFailedTracksKeepsPlayableTracks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertEqual(model.library.map(\.id), [good.id])
        XCTAssertEqual(model.currentTrack?.id, good.id)
    }

    func testRemoveAllFailedTracksWithNoFailuresRemovesNothing() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertEqual(model.removeAllFailedTracks(), 0)
        XCTAssertEqual(model.library.map(\.id), [good.id])
    }

    func testRemoveAllFailedTracksClearsFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRemoveAllFailedTracksTwiceRemovesNothingTheSecondTime() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertEqual(model.removeAllFailedTracks(), 0)
    }

    func testRemoveAllFailedTracksAfterSuccessfulRetryKeepsRepairedTrack() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertEqual(model.removeAllFailedTracks(), 0)
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
    }

    func testRemoveAllFailedTracksRemovesTrackLeftOnlyInQueue() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
    }

    func testErrorHistoryRendersRemoveAllFailedButton() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
        XCTAssertEqual(model.removeAllFailedTracks(), 1)
        render(PlaybackErrorHistoryList(model: model), width: 360, height: 240)
    }
}
