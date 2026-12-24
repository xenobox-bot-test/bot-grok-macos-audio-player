import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistorySaveAllTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-save-all-\(UUID().uuidString)")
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

    private func render<V: View>(_ view: V, width: CGFloat = 520, height: CGFloat = 360) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func failMixedTracks() throws -> PlayerViewModel {
        let list = [try broken("bad"), try broken("notes", ext: "txt"), missing("gone"), try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        return model
    }

    private func exportURL(_ name: String = "playback-errors.txt") -> URL {
        directory.appendingPathComponent(name)
    }

    func testEmptyHistoryCannotBeSavedAndDoesNotCreateFile() throws {
        let model = makeModel([try goodWAV("good")])
        let url = exportURL()
        XCTAssertTrue(model.errorHistoryLines.isEmpty)
        XCTAssertFalse(model.canSaveAllErrorHistory)
        XCTAssertFalse(model.saveAllErrorHistory(to: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testSaveAllWritesEveryRecordOnItsOwnLine() throws {
        let model = try failMixedTracks()
        let url = exportURL()
        XCTAssertEqual(model.errorHistoryLines.count, 3)
        XCTAssertTrue(model.canSaveAllErrorHistory)
        XCTAssertTrue(model.saveAllErrorHistory(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(saved, model.errorHistoryLines.joined(separator: "\n") + "\n")
        XCTAssertEqual(saved.split(separator: "\n").count, 3)
        XCTAssertTrue(saved.hasPrefix("bad is damaged or unreadable"))
        XCTAssertTrue(saved.hasSuffix("\n"))
    }

    func testSaveAllReplacesPreviousFileContents() throws {
        let model = try failMixedTracks()
        let url = exportURL()
        try "previous".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertTrue(model.saveAllErrorHistory(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(saved, model.errorHistoryLines.joined(separator: "\n") + "\n")
        XCTAssertNotEqual(saved, "previous")
    }

    func testSaveAllIgnoresReasonFilterResultFilterAndSearch() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        model.errorHistoryResultFilter = .skipped
        model.errorHistorySearchText = "gone"
        let url = exportURL()
        XCTAssertTrue(model.saveAllErrorHistory(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(saved, model.errorHistoryLines.joined(separator: "\n") + "\n")
        XCTAssertEqual(saved.split(separator: "\n").count, 3)
    }

    func testSaveAllStillSavesWhenFilterHidesEveryRecord() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .other
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertTrue(model.canSaveAllErrorHistory)
        let url = exportURL()
        XCTAssertTrue(model.saveAllErrorHistory(to: url))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), model.errorHistoryLines.joined(separator: "\n") + "\n")
    }

    func testSaveAllFailsWhenDestinationDirectoryIsMissing() throws {
        let model = try failMixedTracks()
        let url = directory.appendingPathComponent("missing-folder").appendingPathComponent("playback-errors.txt")
        XCTAssertFalse(model.saveAllErrorHistory(to: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testSaveAllAfterClearingHistoryIsDisabledAndLeavesExistingFile() throws {
        let model = try failMixedTracks()
        let url = exportURL()
        XCTAssertTrue(model.saveAllErrorHistory(to: url))
        let before = try String(contentsOf: url, encoding: .utf8)
        model.clearErrorHistory()
        XCTAssertFalse(model.canSaveAllErrorHistory)
        XCTAssertFalse(model.saveAllErrorHistory(to: url))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), before)
    }

    func testFailedSaveShowsFailureTextAndLaterSuccessClearsIt() throws {
        let model = try failMixedTracks()
        XCTAssertNil(model.errorHistorySaveFailureText)
        let missing = directory.appendingPathComponent("missing-folder").appendingPathComponent("playback-errors.txt")
        XCTAssertFalse(model.saveAllErrorHistory(to: missing))
        XCTAssertTrue(model.errorHistorySaveFailed)
        XCTAssertEqual(model.errorHistorySaveFailureText, "Could not save playback errors")
        let url = exportURL()
        XCTAssertTrue(model.saveAllErrorHistory(to: url))
        XCTAssertFalse(model.errorHistorySaveFailed)
        XCTAssertNil(model.errorHistorySaveFailureText)
    }

    func testEmptyHistorySaveDoesNotReportFailure() throws {
        let model = makeModel([try goodWAV("good")])
        let url = exportURL()
        XCTAssertFalse(model.saveAllErrorHistory(to: url))
        XCTAssertFalse(model.errorHistorySaveFailed)
        XCTAssertNil(model.errorHistorySaveFailureText)
    }

    func testClearingHistoryClearsSaveFailureText() throws {
        let model = try failMixedTracks()
        let missing = directory.appendingPathComponent("missing-folder").appendingPathComponent("playback-errors.txt")
        XCTAssertFalse(model.saveAllErrorHistory(to: missing))
        XCTAssertEqual(model.errorHistorySaveFailureText, "Could not save playback errors")
        model.clearErrorHistory()
        XCTAssertFalse(model.errorHistorySaveFailed)
        XCTAssertNil(model.errorHistorySaveFailureText)
    }

    func testErrorHistoryListWithSaveAllRendersEmptyFilteredAndPopulated() throws {
        render(PlaybackErrorHistoryList(model: makeModel([try goodWAV("good")])))
        let model = try failMixedTracks()
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistoryFilter = .other
        render(PlaybackErrorHistoryList(model: model))
    }
}
