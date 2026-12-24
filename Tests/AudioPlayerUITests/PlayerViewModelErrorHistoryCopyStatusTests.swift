import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryCopyStatusTests: XCTestCase {
    private var directory: URL!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-copy-status-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("error-history-copy-status-\(UUID().uuidString)"))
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

    func testCopyStatusStartsEmpty() throws {
        let model = try failMixedTracks()
        XCTAssertNil(model.errorHistoryCopyStatusText)
    }

    func testCopyAllShowsHowManyPlaybackErrorsWereCopied() throws {
        let model = try failMixedTracks()
        XCTAssertEqual(model.errorHistory.count, 3)
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(model.errorHistoryCopyStatusText, "Copied 3 playback errors")
    }

    func testCopyVisibleShowsVisibleCountWhenFilterHidesRows() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(model.errorHistoryCopyStatusText, "Copied 1 visible playback error")
    }

    func testCopyAllCSVNamesTheCSVFormat() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.copyAllErrorHistoryCSV(to: pasteboard))
        XCTAssertEqual(model.errorHistoryCopyStatusText, "Copied 3 playback errors as CSV")
    }

    func testCopyVisibleCSVNamesVisibleRowsAndCSVFormat() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertTrue(model.copyVisibleErrorHistoryCSV(to: pasteboard))
        XCTAssertEqual(model.errorHistoryCopyStatusText, "Copied 1 visible playback error as CSV")
    }

    func testRefusedCopyLeavesPreviousStatusUnchanged() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        model.errorHistorySearchText = "no-such-track"
        XCTAssertFalse(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(model.errorHistoryCopyStatusText, "Copied 3 playback errors")
    }

    func testClearingErrorHistoryRemovesCopyStatus() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.copyAllErrorHistoryCSV(to: pasteboard))
        XCTAssertNotNil(model.errorHistoryCopyStatusText)
        model.clearErrorHistory()
        XCTAssertNil(model.errorHistoryCopyStatusText)
    }
}
