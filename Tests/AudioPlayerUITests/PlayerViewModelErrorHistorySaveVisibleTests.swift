import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistorySaveVisibleTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-save-visible-\(UUID().uuidString)")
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

    private func exportURL(_ name: String = "playback-errors-visible.txt") -> URL {
        directory.appendingPathComponent(name)
    }

    private func visibleText(_ model: PlayerViewModel) -> String {
        model.visibleErrorHistory.map(model.errorHistoryLine(for:)).joined(separator: "\n") + "\n"
    }

    func testEmptyHistoryCannotSaveVisibleAndDoesNotCreateFile() throws {
        let model = makeModel([try goodWAV("good")])
        let url = exportURL()
        XCTAssertFalse(model.canSaveVisibleErrorHistory)
        XCTAssertFalse(model.saveVisibleErrorHistory(to: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(model.errorHistorySaveFailed)
    }

    func testSaveVisibleWritesEveryRecordWhenNothingIsFiltered() throws {
        let model = try failMixedTracks()
        let url = exportURL()
        XCTAssertEqual(model.visibleErrorHistory.count, 3)
        XCTAssertTrue(model.canSaveVisibleErrorHistory)
        XCTAssertTrue(model.saveVisibleErrorHistory(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(saved, visibleText(model))
        XCTAssertEqual(saved.split(separator: "\n").count, 3)
        XCTAssertTrue(saved.hasSuffix("\n"))
    }

    func testSaveVisibleWritesOnlyRecordsLeftByReasonFilter() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        let url = exportURL()
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
        XCTAssertTrue(model.saveVisibleErrorHistory(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(saved, visibleText(model))
        XCTAssertEqual(saved.split(separator: "\n").count, 1)
        XCTAssertTrue(saved.contains("gone"))
        XCTAssertFalse(saved.contains("bad is damaged"))
    }

    func testSaveVisibleWritesOnlyRecordsLeftBySearch() throws {
        let model = try failMixedTracks()
        model.errorHistorySearchText = "notes"
        let url = exportURL()
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
        XCTAssertTrue(model.saveVisibleErrorHistory(to: url))
        let saved = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(saved, visibleText(model))
        XCTAssertTrue(saved.contains("notes"))
        XCTAssertFalse(saved.contains("gone"))
    }

    func testSaveVisibleDoesNotWriteWhenFilterHidesEveryRecord() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .other
        let url = exportURL()
        try "previous".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertFalse(model.canSaveVisibleErrorHistory)
        XCTAssertTrue(model.canSaveAllErrorHistory)
        XCTAssertFalse(model.saveVisibleErrorHistory(to: url))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "previous")
        XCTAssertFalse(model.errorHistorySaveFailed)
    }

    func testSaveVisibleFailsWhenDestinationDirectoryIsMissing() throws {
        let model = try failMixedTracks()
        let url = directory.appendingPathComponent("missing-folder").appendingPathComponent("playback-errors-visible.txt")
        XCTAssertFalse(model.saveVisibleErrorHistory(to: url))
        XCTAssertTrue(model.errorHistorySaveFailed)
        XCTAssertEqual(model.errorHistorySaveFailureText, "Could not save playback errors")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testSuccessfulSaveVisibleClearsEarlierSaveFailure() throws {
        let model = try failMixedTracks()
        let missing = directory.appendingPathComponent("missing-folder").appendingPathComponent("playback-errors-visible.txt")
        XCTAssertFalse(model.saveVisibleErrorHistory(to: missing))
        XCTAssertTrue(model.errorHistorySaveFailed)
        XCTAssertTrue(model.saveVisibleErrorHistory(to: exportURL()))
        XCTAssertFalse(model.errorHistorySaveFailed)
        XCTAssertNil(model.errorHistorySaveFailureText)
    }

    func testErrorHistoryListWithSaveVisibleRendersEmptyFilteredAndPopulated() throws {
        render(PlaybackErrorHistoryList(model: makeModel([try goodWAV("good")])))
        let model = try failMixedTracks()
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistoryFilter = .missing
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistoryFilter = .other
        render(PlaybackErrorHistoryList(model: model))
    }
}
