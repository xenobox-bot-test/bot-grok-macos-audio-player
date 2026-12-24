import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryVisibleCountTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-visible-count-\(UUID().uuidString)")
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

    private func failMixedTracks() throws -> (PlayerViewModel, AudioTrack, AudioTrack, AudioTrack) {
        let bad = try broken("bad")
        let notes = try broken("notes", ext: "txt")
        let gone = missing("gone")
        let good = try goodWAV("good")
        let model = makeModel([bad, notes, gone, good])
        model.playWithRecovery()
        return (model, bad, notes, gone)
    }

    func testEmptyHistoryShowsZeroRecords() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertEqual(model.errorHistoryVisibleCountText, "0 records")
        XCTAssertEqual(model.visibleErrorHistoryCount, 0)
    }

    func testUnfilteredHistoryShowsTotalRecordCount() throws {
        let (model, _, _, _) = try failMixedTracks()
        XCTAssertEqual(model.visibleErrorHistoryCount, 3)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "3 records")
    }

    func testSingleRecordUsesSingularLabel() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistory.count, 1)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "1 record")
    }

    func testReasonFilterShowsShownOfTotal() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        XCTAssertEqual(model.visibleErrorHistoryCount, 1)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "1 of 3 records")
    }

    func testResultFilterShowsShownOfTotal() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryResultFilter = .skipped
        XCTAssertEqual(model.visibleErrorHistoryCount, 3)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "3 records")
        model.errorHistoryResultFilter = .retried
        XCTAssertEqual(model.visibleErrorHistoryCount, 0)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "0 of 3 records")
    }

    func testSearchShowsShownOfTotal() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "bad"
        XCTAssertEqual(model.visibleErrorHistoryCount, 1)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "1 of 3 records")
    }

    func testNoMatchesShowsZeroOfTotal() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistorySearchText = "zzzz"
        XCTAssertTrue(model.visibleErrorHistory.isEmpty)
        XCTAssertEqual(model.errorHistoryVisibleCountText, "0 of 3 records")
    }

    func testResetViewRestoresTotalCountAndHistoryRenders() throws {
        let (model, _, _, _) = try failMixedTracks()
        model.errorHistoryFilter = .missing
        model.errorHistorySearchText = "gone"
        XCTAssertEqual(model.errorHistoryVisibleCountText, "1 of 3 records")
        XCTAssertTrue(model.resetErrorHistoryView())
        XCTAssertEqual(model.errorHistoryVisibleCountText, "3 records")
        render(PlaybackErrorHistoryList(model: model))
    }
}
