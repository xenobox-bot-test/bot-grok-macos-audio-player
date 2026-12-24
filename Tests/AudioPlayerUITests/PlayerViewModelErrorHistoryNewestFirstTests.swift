import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryNewestFirstTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-newest-first-\(UUID().uuidString)")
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

    func testNewestFirstReversesVisibleHistoryAndExports() throws {
        let model = try failMixedTracks()
        let chronological = model.visibleErrorHistory.map(\.trackTitle)
        XCTAssertEqual(chronological.count, 3)
        XCTAssertEqual(chronological.first, "bad")
        XCTAssertFalse(model.showsNewestErrorHistoryFirst)
        XCTAssertEqual(model.errorHistoryOrderButtonTitle, "Newest First")
        XCTAssertTrue(model.canToggleErrorHistoryOrder)
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        XCTAssertTrue(model.showsNewestErrorHistoryFirst)
        XCTAssertEqual(model.errorHistoryOrderButtonTitle, "Oldest First")
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), Array(chronological.reversed()))
        XCTAssertEqual(model.errorHistoryLines.map { String($0.split(separator: " ").first ?? "") }, Array(chronological.reversed()))
        XCTAssertTrue(model.errorHistoryCSVText.hasPrefix("title,reason,result\n\(chronological.last!)"))
        XCTAssertTrue(model.visibleErrorHistoryCSVText.hasPrefix("title,reason,result\n\(chronological.last!)"))
        render(AudioPlayerRootView(model: model))
    }

    func testNewestFirstKeepsReasonFilterAndSearch() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .damaged
        let damaged = model.visibleErrorHistory.map(\.trackTitle)
        XCTAssertFalse(damaged.isEmpty)
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), Array(damaged.reversed()))
        XCTAssertTrue(model.visibleErrorHistory.allSatisfy { model.errorHistoryFilter.matches($0.kind) })
    }

    func testOrderToggleStaysOffWhenHistoryHasFewerThanTwoRecords() throws {
        let model = makeModel([missing("gone"), try goodWAV("good")])
        model.playWithRecovery()
        XCTAssertEqual(model.errorHistory.count, 1)
        XCTAssertFalse(model.canToggleErrorHistoryOrder)
        XCTAssertFalse(model.toggleErrorHistoryOrder())
        XCTAssertFalse(model.showsNewestErrorHistoryFirst)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), ["gone"])
    }

    func testShowAllHistoryRestoresOldestFirstOrder() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        XCTAssertTrue(model.canResetErrorHistoryView)
        XCTAssertTrue(model.resetErrorHistoryView())
        XCTAssertFalse(model.showsNewestErrorHistoryFirst)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle).first, "bad")
        XCTAssertEqual(model.errorHistoryOrderButtonTitle, "Newest First")
    }

    func testSecondToggleReturnsToOldestFirst() throws {
        let model = try failMixedTracks()
        let chronological = model.visibleErrorHistory.map(\.trackTitle)
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        XCTAssertTrue(model.toggleErrorHistoryOrder())
        XCTAssertFalse(model.showsNewestErrorHistoryFirst)
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), chronological)
    }
}
