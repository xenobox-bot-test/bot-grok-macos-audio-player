import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRetryFailedTrackTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("retry-failed-track-\(UUID().uuidString)")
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

    func testRetryingRepairedFailedTrackSucceeds() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testRetryingStillBrokenTrackKeepsFailedMark() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        _ = model.retryFailedTrack(id: bad.id)
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testRetryingFailedTrackThatIsNotCurrent() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertEqual(model.currentTrack?.id, good.id)
        XCTAssertTrue(model.isFailedTrack(bad.id))
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertEqual(model.currentTrack?.id, bad.id)
        XCTAssertFalse(model.isFailedTrack(bad.id))
    }

    func testRetryingTrackThatNeverFailedDoesNothing() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertEqual(model.retryFailedTrack(id: good.id), .noError)
        XCTAssertFalse(model.isFailedTrack(good.id))
    }

    func testRetryingUnknownTrackDoesNothing() throws {
        let model = makeModel([try goodWAV("good")])
        XCTAssertEqual(model.retryFailedTrack(id: UUID()), .noError)
    }

    func testRetryingFailedTrackRemovedFromLibraryDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .noError)
    }

    func testRetryClearsTrackFromFailedSection() throws {
        let bad = try broken("repair")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testLibraryRendersRetryMenuForFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        render(LibraryTrackListView(model: model))
        model.select(section: .failed)
        render(LibraryTrackListView(model: model))
    }
}
