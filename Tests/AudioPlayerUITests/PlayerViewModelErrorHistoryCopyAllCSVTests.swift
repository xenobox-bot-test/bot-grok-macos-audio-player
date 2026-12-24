import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryCopyAllCSVTests: XCTestCase {
    private var directory: URL!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-copy-all-csv-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("error-history-copy-all-csv-\(UUID().uuidString)"))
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

    func testEmptyHistoryCannotCopyAllCSVAndLeavesPasteboardUntouched() throws {
        let model = makeModel([try goodWAV("good")])
        pasteboard.clearContents()
        pasteboard.setString("kept", forType: .string)
        XCTAssertFalse(model.canCopyAllErrorHistoryCSV)
        XCTAssertFalse(model.copyAllErrorHistoryCSV(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }

    func testCopyAllCSVWritesHeaderAndEveryRecord() throws {
        let model = try failMixedTracks()
        XCTAssertEqual(model.errorHistory.count, 3)
        XCTAssertTrue(model.canCopyAllErrorHistoryCSV)
        XCTAssertTrue(model.copyAllErrorHistoryCSV(to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertEqual(copied, model.errorHistoryCSVText)
        XCTAssertTrue(copied.hasPrefix("title,reason,result\n"))
        XCTAssertTrue(copied.contains("bad"))
        XCTAssertTrue(copied.contains("notes"))
        XCTAssertTrue(copied.contains("gone"))
    }

    func testCopyAllCSVIgnoresReasonFilterThatHidesVisibleRows() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), ["gone"])
        XCTAssertTrue(model.copyAllErrorHistoryCSV(to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertEqual(copied, model.errorHistoryCSVText)
        XCTAssertNotEqual(copied, model.visibleErrorHistoryCSVText)
        XCTAssertTrue(copied.contains("bad"))
        XCTAssertTrue(copied.contains("gone"))
    }

    func testCopyAllCSVStillWorksWhenSearchHidesEveryVisibleRecord() throws {
        let model = try failMixedTracks()
        model.errorHistorySearchText = "no-such-track"
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertFalse(model.canCopyVisibleErrorHistoryCSV)
        XCTAssertTrue(model.canCopyAllErrorHistoryCSV)
        XCTAssertTrue(model.copyAllErrorHistoryCSV(to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertEqual(copied, model.errorHistoryCSVText)
        XCTAssertTrue(copied.contains("bad"))
    }

    func testCopyAllCSVFollowsNewestFirstOrder() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        XCTAssertTrue(model.copyAllErrorHistoryCSV(to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        let newest = try XCTUnwrap(model.orderedErrorHistory.first?.trackTitle)
        XCTAssertTrue(copied.hasPrefix("title,reason,result\n\(newest)"))
        XCTAssertEqual(copied, model.errorHistoryCSVText)
    }
}
