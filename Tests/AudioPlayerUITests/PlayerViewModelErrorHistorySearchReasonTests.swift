import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistorySearchReasonTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-search-reason-\(UUID().uuidString)")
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

    func testSearchFindsRecordsByReasonText() throws {
        let model = try failMixedTracks()
        XCTAssertEqual(model.errorHistory.count, 3)
        model.errorHistorySearchText = "missing"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), ["gone"])
        model.errorHistorySearchText = "unsupported"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), ["notes"])
        model.errorHistorySearchText = "damaged"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), ["bad"])
    }

    func testSearchFindsRecordsByResultText() throws {
        let model = try failMixedTracks()
        model.errorHistorySearchText = "skipped"
        XCTAssertFalse(model.visibleErrorHistory.isEmpty)
        XCTAssertTrue(model.visibleErrorHistory.allSatisfy { $0.result.displayName.localizedCaseInsensitiveContains("skipped") })
        model.errorHistorySearchText = "no playable"
        XCTAssertTrue(model.visibleErrorHistory.allSatisfy { $0.result == .stoppedNoPlayableTrack })
    }

    func testSearchStillMatchesTrackTitle() throws {
        let model = try failMixedTracks()
        model.errorHistorySearchText = "GONE"
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), ["gone"])
    }

    func testReasonSearchCombinesWithReasonFilter() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        model.errorHistorySearchText = "missing"
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), ["gone"])
    }
}
