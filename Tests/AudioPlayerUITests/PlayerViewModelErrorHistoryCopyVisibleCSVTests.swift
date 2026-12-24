import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryCopyVisibleCSVTests: XCTestCase {
    private var directory: URL!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-copy-visible-csv-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("error-history-copy-visible-csv-\(UUID().uuidString)"))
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

    func testEmptyVisibleHistoryCannotCopyCSVAndLeavesPasteboardUntouched() throws {
        let model = makeModel([try goodWAV("good")])
        pasteboard.clearContents()
        pasteboard.setString("kept", forType: .string)
        XCTAssertFalse(model.canCopyVisibleErrorHistoryCSV)
        XCTAssertFalse(model.copyVisibleErrorHistoryCSV(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }

    func testCopyVisibleCSVWritesHeaderAndVisibleRows() throws {
        let model = try failMixedTracks()
        XCTAssertEqual(model.visibleErrorHistory.count, 3)
        XCTAssertTrue(model.canCopyVisibleErrorHistoryCSV)
        XCTAssertTrue(model.copyVisibleErrorHistoryCSV(to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertEqual(copied, model.visibleErrorHistoryCSVText)
        XCTAssertTrue(copied.hasPrefix("title,reason,result\n"))
        XCTAssertTrue(copied.hasSuffix("\n"))
    }

    func testCopyVisibleCSVFollowsReasonFilter() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), ["gone"])
        XCTAssertTrue(model.copyVisibleErrorHistoryCSV(to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertEqual(copied, model.visibleErrorHistoryCSVText)
        XCTAssertTrue(copied.contains("gone"))
        XCTAssertFalse(copied.contains("bad,"))
        XCTAssertNotEqual(copied, model.errorHistoryCSVText)
    }

    func testCopyVisibleCSVFollowsNewestFirstOrder() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        XCTAssertTrue(model.copyVisibleErrorHistoryCSV(to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        let newest = try XCTUnwrap(model.visibleErrorHistory.first?.trackTitle)
        XCTAssertTrue(copied.hasPrefix("title,reason,result\n\(newest)"))
    }

    func testCopyVisibleCSVDoesNothingWhenSearchHidesEveryRecord() throws {
        let model = try failMixedTracks()
        model.errorHistorySearchText = "no-such-track"
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        pasteboard.clearContents()
        pasteboard.setString("kept", forType: .string)
        XCTAssertFalse(model.canCopyVisibleErrorHistoryCSV)
        XCTAssertFalse(model.copyVisibleErrorHistoryCSV(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }
}
