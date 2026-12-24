import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryCopyStatusClearFailureTests: XCTestCase {
    private var directory: URL!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-copy-status-clear-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("error-history-copy-status-clear-\(UUID().uuidString)"))
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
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

    func testClearingOneFailedMarkRemovesCopiedStatus() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(model.errorHistoryCopyStatusText, "Copied 3 playback errors")
        let failedID = try XCTUnwrap(model.errorHistory.first?.trackID)
        XCTAssertTrue(model.clearFailedMark(id: failedID))
        XCTAssertNil(model.errorHistoryCopyStatusText)
    }

    func testClearingAllFailedMarksRemovesCopiedStatus() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.copyVisibleErrorHistoryCSV(to: pasteboard))
        XCTAssertEqual(model.errorHistoryCopyStatusText, "Copied 3 visible playback errors as CSV")
        XCTAssertGreaterThan(model.clearAllFailedMarks(), 0)
        XCTAssertNil(model.errorHistoryCopyStatusText)
    }

    func testClearingOneFailedMarkCanLeaveNoPlaybackErrorsWhileStatusIsGone() throws {
        let model = makeModel([try broken("only-bad"), try goodWAV("good")])
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistory.count, 1)
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(model.errorHistoryCopyStatusText, "Copied 1 playback error")
        let failedID = try XCTUnwrap(model.errorHistory.first?.trackID)
        XCTAssertTrue(model.clearFailedMark(id: failedID))
        XCTAssertTrue(model.errorHistory.isEmpty)
        XCTAssertNil(model.errorHistoryCopyStatusText)
    }

    func testFailedClearThatChangesNothingKeepsCopiedStatus() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertFalse(model.clearFailedMark(id: UUID()))
        XCTAssertEqual(model.errorHistoryCopyStatusText, "Copied 3 playback errors")
    }
}
