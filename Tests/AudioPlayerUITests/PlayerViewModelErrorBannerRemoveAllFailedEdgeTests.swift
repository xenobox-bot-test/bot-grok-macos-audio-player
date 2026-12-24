import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerRemoveAllFailedEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-remove-all-failed-edge-\(UUID().uuidString)")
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

    private func makeModel(_ list: [AudioTrack]) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list.first?.id),
            engine: AVFoundationAudioEngine()
        )
        return PlayerViewModel(library: list, controller: controller)
    }

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    func testBannerRemoveAllFailedDropsMissingTrack() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.isFailedTrack(gone.id))
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == gone.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == gone.id }))
        XCTAssertEqual(model.library.map(\.id), [good.id])
    }

    func testBannerRemoveAllFailedDropsUnsupportedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.isFailedTrack(notes.id))
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == notes.id }))
        XCTAssertEqual(model.library.map(\.id), [good.id])
    }

    func testBannerRemoveAllFailedRemovesLibraryOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromQueue(trackID: bad.id))
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertEqual(model.library.map(\.id), [good.id])
    }

    func testBannerRemoveAllFailedIgnoresSearchFilter() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.select(section: .failed)
        model.searchText = "no-such-track"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.library.contains(where: { $0.id == good.id }))
    }

    func testBannerRemoveAllFailedKeepsRemainingPlayableOrder() throws {
        let bad = try broken("bad")
        let first = try goodWAV("first")
        let last = try goodWAV("last")
        let model = makeModel([bad, first, last])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertEqual(model.library.map(\.id), [first.id, last.id])
        XCTAssertEqual(model.queue.map(\.id), [first.id, last.id])
    }

    func testBannerRemoveAllFailedClearsFailedSection() throws {
        let first = try broken("first")
        let second = try broken("second")
        let model = makeModel([first, second])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        _ = model.skipFailedTrack()
        model.select(section: .failed)
        XCTAssertFalse(model.visibleTracks.isEmpty)
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 2)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.failedSectionTitle, "Failed")
        XCTAssertEqual(model.presentFailedTrackCount, 0)
    }

    func testBannerRemoveAllFailedTwiceRemovesNothingTheSecondTime() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertFalse(model.canRemoveAllFailedTracksFromBanner)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 0)
        XCTAssertEqual(model.library.map(\.id), [good.id])
    }

    func testBannerRendersRemoveAllFailedWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRemoveAllFailedTracksFromBanner)
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 1200, height: 80)
        XCTAssertEqual(model.removeAllFailedTracksFromBanner(), 1)
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertTrue(model.queue.isEmpty)
        model.select(section: .failed)
        render(LibraryTrackListView(model: model))
        render(PlaybackErrorHistoryList(model: model), width: 420, height: 280)
    }
}
