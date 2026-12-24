import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRemoveFailedTrackFromQueueTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("remove-failed-queue-\(UUID().uuidString)")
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

    func testQueueRemoveDropsFailedTrackFromQueueAndLibrary() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
    }

    func testQueueRemoveClearsFailedTrackFromFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testQueueRemoveOfTrackThatNeverFailedDoesNothing() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.removeFailedTrack(id: good.id))
        XCTAssertEqual(model.queue.map(\.id), [good.id])
    }

    func testQueueRemoveOfUnknownTrackDoesNothing() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.removeFailedTrack(id: UUID()))
        XCTAssertEqual(model.queue.count, 1)
    }

    func testQueueRemoveOfOneFailedTrackLeavesTheOtherInQueue() throws {
        let first = try broken("first")
        let second = try broken("second")
        let good = try goodWAV("good")
        let model = makeModel([first, second, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: first.id))
        XCTAssertFalse(model.queue.contains(where: { $0.id == first.id }))
        XCTAssertTrue(model.queue.contains(where: { $0.id == second.id }))
        XCTAssertTrue(model.isFailedTrack(second.id))
    }

    func testQueueRemoveKeepsPlayableTrackCurrent() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertEqual(model.queue.map(\.id), [good.id])
        XCTAssertEqual(model.currentTrack?.id, good.id)
    }

    func testQueueRemoveTwiceDoesNothingTheSecondTime() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        XCTAssertFalse(model.removeFailedTrack(id: bad.id))
    }

    func testQueueRendersRemoveMenuForFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        render(PlaybackQueueView(model: model))
        XCTAssertTrue(model.removeFailedTrack(id: bad.id))
        render(PlaybackQueueView(model: model))
    }
}
