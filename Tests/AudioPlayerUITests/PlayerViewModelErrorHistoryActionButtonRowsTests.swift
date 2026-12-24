import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorHistoryActionButtonRowsTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-history-action-rows-\(UUID().uuidString)")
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

    private func fittingWidth(of model: PlayerViewModel) -> CGFloat {
        let host = NSHostingView(rootView: PlaybackErrorHistoryList(model: model))
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.width
    }

    func testErrorHistoryActionsStayNarrowEnoughForCopyVisibleCSV() throws {
        let model = try failMixedTracks()
        XCTAssertTrue(model.canCopyVisibleErrorHistoryCSV)
        XCTAssertLessThanOrEqual(fittingWidth(of: model), 780)
    }

    func testFilteredErrorHistoryActionsStayNarrowEnoughForCopyVisibleCSV() throws {
        let model = try failMixedTracks()
        model.errorHistoryFilter = .missing
        XCTAssertEqual(model.visibleErrorHistory.map(\.trackTitle), ["gone"])
        XCTAssertTrue(model.canCopyVisibleErrorHistoryCSV)
        XCTAssertLessThanOrEqual(fittingWidth(of: model), 780)
    }

    func testEmptyErrorHistoryActionsStayNarrowEnough() throws {
        let model = makeModel([try goodWAV("good")])
        XCTAssertFalse(model.canCopyVisibleErrorHistoryCSV)
        XCTAssertLessThanOrEqual(fittingWidth(of: model), 780)
    }
}
