import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryCopyVisibleTests: XCTestCase {
    private var directory: URL!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-copy-visible-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("error-history-copy-visible-\(UUID().uuidString)"))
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
        XCTAssertFalse(model.canCopyVisibleErrorHistory)
        XCTAssertEqual(model.visibleErrorHistoryExportText, "")
        XCTAssertFalse(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }

    func testCopyWritesEveryVisibleRecordOnItsOwnLine() throws {
        let model = try failMixedTracks()
        XCTAssertEqual(model.visibleErrorHistory.count, 3)
        XCTAssertTrue(model.canCopyVisibleErrorHistory)
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertEqual(copied, model.errorHistoryLines.joined(separator: "\n"))
        XCTAssertEqual(copied.split(separator: "\n").count, 3)
        XCTAssertTrue(copied.hasPrefix("bad is damaged or unreadable"))
    }

    func testCopyRespectsReasonFilter() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "gone is missing, skipped to the next track")
    }

    func testCopyRespectsSearchText() throws {
        let model = try failMixedTracks()
        model.errorHistorySearchText = "notes"
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "notes is an unsupported format, skipped to the next track")
    }

    func testFilterWithNoMatchesCannotBeCopied() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .other
        pasteboard.clearContents()
        pasteboard.setString("kept", forType: .string)
        XCTAssertFalse(model.canCopyVisibleErrorHistory)
        XCTAssertFalse(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }

    func testCopyReplacesPreviousPasteboardText() throws {
        let model = try failMixedTracks()
        pasteboard.clearContents()
        pasteboard.setString("old", forType: .string)
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertNotEqual(pasteboard.string(forType: .string), "old")
        XCTAssertEqual(pasteboard.string(forType: .string), model.visibleErrorHistoryExportText)
    }

    func testCopyAfterClearingHistoryIsDisabledAndListRenders() throws {
        let model = try failMixedTracks()
        model.clearErrorHistory()
        XCTAssertFalse(model.canCopyVisibleErrorHistory)
        XCTAssertFalse(model.copyVisibleErrorHistory(to: pasteboard))
        render(PlaybackErrorHistoryList(model: model))
        render(PlaybackErrorHistoryList(model: try failMixedTracks()))
    }

    func testCopyRespectsSkippedResultFilter() throws {
        let model = try failMixedTracks()
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), [
            "bad is damaged or unreadable, skipped to the next track",
            "notes is an unsupported format, skipped to the next track",
            "gone is missing, skipped to the next track"
        ].joined(separator: "\n"))
    }

    func testCopyRespectsRetriedResultFilterAfterSuccessfulRetry() throws {
        let bad = try broken("bad")
        let list = [bad, try broken("notes", ext: "txt"), missing("gone"), try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistoryResultFilter = .retried
        XCTAssertTrue(model.canCopyVisibleErrorHistory)
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "bad is damaged or unreadable, retried successfully")
        model.errorHistoryResultFilter = .skipped
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), [
            "notes is an unsupported format, skipped to the next track",
            "gone is missing, skipped to the next track"
        ].joined(separator: "\n"))
    }

    func testCopyRespectsStoppedResultFilterWhenNoTrackIsPlayable() throws {
        let model = makeModel([try broken("first"), try broken("second")])
        model.playWithRecovery()
        model.errorHistoryResultFilter = .stopped
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), [
            "first is damaged or unreadable, no playable track remains",
            "second is damaged or unreadable, no playable track remains"
        ].joined(separator: "\n"))
    }

    func testRetriedResultFilterWithoutRetriesCannotBeCopied() throws {
        let model = try failMixedTracks()
        model.errorHistoryResultFilter = .retried
        pasteboard.clearContents()
        pasteboard.setString("kept", forType: .string)
        XCTAssertFalse(model.canCopyVisibleErrorHistory)
        XCTAssertEqual(model.visibleErrorHistoryExportText, "")
        XCTAssertFalse(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }

    func testCopyRespectsReasonFilterAndSearchTogether() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .unsupported
        model.errorHistorySearchText = "NOTES"
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "notes is an unsupported format, skipped to the next track")
    }

    func testCopyRespectsReasonFilterResultFilterAndSearchTogether() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        model.errorHistoryResultFilter = .skipped
        model.errorHistorySearchText = "gone"
        XCTAssertTrue(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "gone is missing, skipped to the next track")
    }

    func testReasonFilterAndSearchWithNoSharedMatchCannotBeCopied() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        model.errorHistorySearchText = "notes"
        pasteboard.clearContents()
        pasteboard.setString("kept", forType: .string)
        XCTAssertFalse(model.canCopyVisibleErrorHistory)
        XCTAssertFalse(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }

    func testReasonFilterAndResultFilterWithNoSharedMatchCannotBeCopied() throws {
        let bad = try broken("bad")
        let list = [bad, try broken("notes", ext: "txt"), missing("gone"), try goodWAV("good")]
        let model = makeModel(list)
        model.playWithRecovery()
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryFailedTrack(id: bad.id), .retrySucceeded(trackID: bad.id))
        model.errorHistoryFilter = .missing
        model.errorHistoryResultFilter = .retried
        pasteboard.clearContents()
        pasteboard.setString("kept", forType: .string)
        XCTAssertFalse(model.canCopyVisibleErrorHistory)
        XCTAssertFalse(model.copyVisibleErrorHistory(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "kept")
    }
}
