import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryClearOrderTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-clear-order-\(UUID().uuidString)")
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

    private func failMixedTracks() throws -> PlayerViewModel {
        let list = [try broken("bad"), try broken("notes", ext: "txt"), missing("gone"), try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        return model
    }

    func testClearingHistoryReturnsOrderToOldestFirst() throws {
        let model = try failMixedTracks()
        XCTAssertEqual(model.errorHistory.count, 3)
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        XCTAssertTrue(model.showsNewestErrorHistoryFirst)
        model.clearErrorHistory()
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertFalse(model.showsNewestErrorHistoryFirst)
        XCTAssertEqual(model.errorHistoryOrderButtonTitle, "Newest First")
    }

    func testHistoryRecordedAfterClearStartsOldestFirst() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        model.clearErrorHistory()
        let bad = try XCTUnwrap(model.library.first { $0.title == "bad" })
        let notes = try XCTUnwrap(model.library.first { $0.title == "notes" })
        XCTAssertTrue(model.playFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.playFromLibrary(trackID: notes.id))
        XCTAssertGreaterThan(model.errorHistory.count, 1)
        XCTAssertFalse(model.showsNewestErrorHistoryFirst)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle).first, model.errorHistory.first?.trackTitle)
        XCTAssertEqual(model.errorHistoryOrderButtonTitle, "Newest First")
    }

    func testClearingHistoryFromFailedSectionReturnsOrderToOldestFirst() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        model.selectedSection = .failed
        XCTAssertTrue(model.clearErrorHistoryFromFailedSection())
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertFalse(model.showsNewestErrorHistoryFirst)
    }
}
