import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistorySaveStatusTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-save-status-\(UUID().uuidString)")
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

    private func exportURL(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    private func missingFolderURL() -> URL {
        directory.appendingPathComponent("missing-folder").appendingPathComponent("playback-errors.txt")
    }

    func testSaveStatusStartsEmpty() throws {
        let model = try failMixedTracks()
        XCTAssertNil(model.errorHistorySaveStatusText)
    }

    func testSaveAllShowsHowManyPlaybackErrorsWereSaved() throws {
        let model = try failMixedTracks()
        XCTAssertEqual(model.errorHistory.count, 3)
        XCTAssertTrue(model.saveAllErrorHistory(to: exportURL("all.txt")))
        XCTAssertEqual(model.errorHistorySaveStatusText, "Saved 3 playback errors")
    }

    func testSaveVisibleShowsVisibleCountWhenFilterHidesRows() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
        XCTAssertTrue(model.saveVisibleErrorHistory(to: exportURL("visible.txt")))
        XCTAssertEqual(model.errorHistorySaveStatusText, "Saved 1 visible playback error")
    }

    func testSaveAllCSVNamesTheCSVFormat() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.saveAllErrorHistoryCSV(to: exportURL("all.csv")))
        XCTAssertEqual(model.errorHistorySaveStatusText, "Saved 3 playback errors as CSV")
    }

    func testSaveVisibleCSVNamesVisibleRowsAndCSVFormat() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertTrue(model.saveVisibleErrorHistoryCSV(to: exportURL("visible.csv")))
        XCTAssertEqual(model.errorHistorySaveStatusText, "Saved 1 visible playback error as CSV")
    }

    func testFailedSaveRemovesPreviousSaveStatus() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.saveAllErrorHistory(to: exportURL("all.txt")))
        XCTAssertFalse(model.saveAllErrorHistory(to: missingFolderURL()))
        XCTAssertNil(model.errorHistorySaveStatusText)
        XCTAssertEqual(model.errorHistorySaveFailureText, "Could not save playback errors")
    }

    func testClearingErrorHistoryRemovesSaveStatus() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.saveAllErrorHistoryCSV(to: exportURL("all.csv")))
        model.clearErrorHistory()
        XCTAssertNil(model.errorHistorySaveStatusText)
    }

    func testClearingFailedMarkRemovesSaveStatus() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.saveAllErrorHistory(to: exportURL("all.txt")))
        let failedID = try XCTUnwrap(model.errorHistory.first?.trackID)
        XCTAssertTrue(model.clearFailedMark(id: failedID))
        XCTAssertNil(model.errorHistorySaveStatusText)
    }
}
