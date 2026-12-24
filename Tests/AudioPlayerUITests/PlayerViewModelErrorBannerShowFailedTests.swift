import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerShowFailedTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-show-failed-\(UUID().uuidString)")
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

    func testBannerCannotShowFailedBeforeAnyFailure() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.canShowFailedTracksFromBanner)
        XCTAssertFalse(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.selectedSection, .allTracks)
    }

    func testBannerShowFailedSelectsFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canShowFailedTracksFromBanner)
        XCTAssertTrue(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isShowingErrorBanner)
    }

    func testBannerShowFailedClearsSearch() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.searchText = "no-such-track"
        XCTAssertTrue(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.searchText, "")
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
    }

    func testAutomaticSkipHidesBannerSoShowFailedDoesNothing() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canShowFailedTracksFromBanner)
        XCTAssertFalse(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.selectedSection, .allTracks)
    }

    func testBannerShowFailedWorksWhenNoPlayableTrackRemains() throws {
        let bad = try broken("bad")
        let model = makeModel([bad])
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
    }

    func testDismissingBannerPreventsShowFailed() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertFalse(model.isShowingErrorBanner)
        XCTAssertFalse(model.canShowFailedTracksFromBanner)
        XCTAssertFalse(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.selectedSection, .allTracks)
        XCTAssertTrue(model.isFailedTrack(bad.id))
    }

    func testBannerShowFailedIncludesQueueOnlyFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeFromLibrary(trackID: bad.id))
        XCTAssertTrue(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.showFailedTracksFromBanner())
        XCTAssertEqual(model.selectedSection, .failed)
        XCTAssertTrue(model.visibleTracks.contains(where: { $0.id == bad.id }))
    }

    func testErrorBannerRendersShowFailedAction() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 820, height: 80)
    }
}
