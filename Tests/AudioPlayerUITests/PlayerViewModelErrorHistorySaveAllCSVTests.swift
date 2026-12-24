import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistorySaveAllCSVTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-save-all-csv-\(UUID().uuidString)")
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

    private func render<V: View>(_ view: V, width: CGFloat = 640, height: CGFloat = 360) {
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

    private func exportURL(_ name: String = "playback-errors.csv") -> URL {
        directory.appendingPathComponent(name)
    }

    func testEmptyHistoryCannotSaveAllCSVAndDoesNotCreateFile() throws {
        let model = makeModel([try goodWAV("good")])
        let url = exportURL()
        XCTAssertFalse(model.canSaveAllErrorHistoryCSV)
        XCTAssertFalse(model.saveAllErrorHistoryCSV(to: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(model.errorHistoryCSVText, "title,reason,result\n")
    }

    func testSaveAllCSVWritesHeaderAndEveryRecord() throws {
        let model = try failMixedTracks()
        let url = exportURL()
        XCTAssertEqual(model.errorHistory.count, 3)
        XCTAssertTrue(model.canSaveAllErrorHistoryCSV)
        XCTAssertTrue(model.saveAllErrorHistoryCSV(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(saved, model.errorHistoryCSVText)
        XCTAssertTrue(saved.hasPrefix("title,reason,result\n"))
        XCTAssertEqual(saved.split(separator: "\n").count, 4)
        XCTAssertTrue(saved.contains("bad,damaged or unreadable,"))
        XCTAssertTrue(saved.contains("gone,missing,"))
        XCTAssertTrue(saved.hasSuffix("\n"))
    }

    func testSaveAllCSVIgnoresReasonFilterAndSearch() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        model.errorHistorySearchText = "gone"
        let url = exportURL()
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
        XCTAssertEqual(model.errorHistory.count, 3)
        XCTAssertTrue(model.saveAllErrorHistoryCSV(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(saved.split(separator: "\n").count, 4)
        XCTAssertTrue(saved.contains("bad,damaged or unreadable,"))
        XCTAssertTrue(saved.contains("gone,missing,"))
        XCTAssertNotEqual(saved, model.visibleErrorHistoryCSVText)
    }

    func testSaveAllCSVStillWritesWhenFilterHidesEveryVisibleRecord() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .other
        let url = exportURL()
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertFalse(model.canSaveVisibleErrorHistoryCSV)
        XCTAssertTrue(model.canSaveAllErrorHistoryCSV)
        XCTAssertTrue(model.saveAllErrorHistoryCSV(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(saved.split(separator: "\n").count, 4)
        XCTAssertTrue(saved.contains("gone,missing,"))
    }

    func testSaveAllCSVQuotesTitleThatContainsComma() throws {
        let list = [try broken("bad,clip"), try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        let url = exportURL()
        XCTAssertTrue(model.saveAllErrorHistoryCSV(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(saved.contains("\"bad,clip\",damaged or unreadable,"))
    }

    func testSaveAllCSVFailsWhenDestinationDirectoryIsMissing() throws {
        let model = try failMixedTracks()
        let url = directory.appendingPathComponent("missing-folder").appendingPathComponent("playback-errors.csv")
        XCTAssertFalse(model.saveAllErrorHistoryCSV(to: url))
        XCTAssertTrue(model.errorHistorySaveFailed)
        XCTAssertEqual(model.errorHistorySaveFailureText, "Could not save playback errors")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testSuccessfulSaveAllCSVClearsEarlierSaveFailure() throws {
        let model = try failMixedTracks()
        let missing = directory.appendingPathComponent("missing-folder").appendingPathComponent("playback-errors.csv")
        XCTAssertFalse(model.saveAllErrorHistoryCSV(to: missing))
        XCTAssertTrue(model.errorHistorySaveFailed)
        XCTAssertTrue(model.saveAllErrorHistoryCSV(to: exportURL()))
        XCTAssertFalse(model.errorHistorySaveFailed)
        XCTAssertNil(model.errorHistorySaveFailureText)
    }

    func testErrorHistoryListWithSaveAllCSVRendersEmptyFilteredAndPopulated() throws {
        render(PlaybackErrorHistoryList(model: makeModel([try goodWAV("good")])))
        let model = try failMixedTracks()
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistoryFilter = .other
        render(PlaybackErrorHistoryList(model: model))
    }
}
