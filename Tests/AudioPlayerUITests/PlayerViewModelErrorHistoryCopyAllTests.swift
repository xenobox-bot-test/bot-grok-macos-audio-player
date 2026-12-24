import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryCopyAllTests: XCTestCase {
    private var directory: URL!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-copy-all-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("error-history-copy-all-\(UUID().uuidString)"))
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

    func testEmptyHistoryCannotBeCopiedAndLeavesPasteboardUntouched() throws {
        let model = makeModel([try goodWAV("good")])
        pasteboard.clearContents()
        pasteboard.setString("kept", forType: .string)
        XCTAssertTrue(model.errorHistoryLines.isEmpty)
        XCTAssertFalse(model.canCopyAllErrorHistory)
        XCTAssertEqual(model.errorHistoryExportText, "")
        XCTAssertFalse(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }

    func testCopyAllWritesEveryRecordOnItsOwnLine() throws {
        let model = try failMixedTracks()
        XCTAssertEqual(model.errorHistoryLines.count, 3)
        XCTAssertTrue(model.canCopyAllErrorHistory)
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertEqual(copied, model.errorHistoryLines.joined(separator: "\n"))
        XCTAssertEqual(copied.split(separator: "\n").count, 3)
        XCTAssertTrue(copied.hasPrefix("bad is damaged or unreadable"))
    }

    func testCopyAllReplacesPreviousPasteboardContents() throws {
        let model = try failMixedTracks()
        pasteboard.clearContents()
        pasteboard.setString("previous", forType: .string)
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.errorHistoryLines.joined(separator: "\n"))
        XCTAssertNotEqual(pasteboard.string(forType: .string), "previous")
    }

    func testCopyAllIgnoresReasonFilter() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.errorHistoryLines.joined(separator: "\n"))
    }

    func testCopyAllIgnoresResultFilter() throws {
        let model = try failMixedTracks()
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertFalse(model.canCopyVisibleErrorHistory)
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.errorHistoryLines.joined(separator: "\n"))
    }

    func testCopyAllIgnoresSearchText() throws {
        let model = try failMixedTracks()
        model.errorHistorySearchText = "notes"
        XCTAssertEqual(model.visibleErrorHistory.count, 1)
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.errorHistoryLines.joined(separator: "\n"))
    }

    func testCopyAllIgnoresReasonFilterResultFilterAndSearchTogether() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        model.errorHistoryResultFilter = .skipped
        model.errorHistorySearchText = "gone"
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.errorHistoryLines.joined(separator: "\n"))
        XCTAssertEqual(try XCTUnwrap(pasteboard.string(forType: .string)).split(separator: "\n").count, 3)
    }

    func testCopyAllStillCopiesWhenFilterHidesEveryRecord() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .other
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertFalse(model.canCopyVisibleErrorHistory)
        XCTAssertTrue(model.canCopyAllErrorHistory)
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.errorHistoryLines.joined(separator: "\n"))
    }

    func testCopyAllLeavesCopyVisibleBehaviorUnchanged() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "gone is missing, skipped to the next track")
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(try XCTUnwrap(pasteboard.string(forType: .string)).split(separator: "\n").count, 3)
    }

    func testCopyAllAfterClearingHistoryIsDisabledAndKeepsPasteboard() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.copyAllErrorHistory(to: pasteboard))
        model.clearErrorHistory()
        pasteboard.clearContents()
        pasteboard.setString("kept", forType: .string)
        XCTAssertFalse(model.canCopyAllErrorHistory)
        XCTAssertFalse(model.copyAllErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }

    func testErrorHistoryListWithCopyAllRendersEmptyFilteredAndPopulated() throws {
        render(PlaybackErrorHistoryList(model: makeModel([try goodWAV("good")])))
        let model = try failMixedTracks()
        render(PlaybackErrorHistoryList(model: model))
        model.errorHistoryFilter = .other
        render(PlaybackErrorHistoryList(model: model))
    }
}
