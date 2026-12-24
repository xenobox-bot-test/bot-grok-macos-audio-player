import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelErrorBannerRemoveTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("error-banner-remove-\(UUID().uuidString)")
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

    func testBannerCannotRemoveBeforeAnyFailure() throws {
        let good = try goodWAV("good")
        let model = makeModel([good])
        XCTAssertFalse(model.canRemoveBannerFailedTrack)
        XCTAssertFalse(model.removeBannerFailedTrack())
    }

    func testBannerRemoveDropsDamagedFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.isShowingErrorBanner)
        XCTAssertTrue(model.canRemoveBannerFailedTrack)
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertFalse(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == bad.id }))
        XCTAssertFalse(model.isShowingErrorBanner)
    }

    func testBannerRemoveDropsUnsupportedFailedTrack() throws {
        let notes = try broken("notes", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([notes, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.canRemoveBannerFailedTrack)
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertFalse(model.library.contains(where: { $0.id == notes.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == notes.id }))
    }

    func testBannerRemoveDropsMissingFailedTrack() throws {
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([gone, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.canRemoveBannerFailedTrack)
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertFalse(model.library.contains(where: { $0.id == gone.id }))
        XCTAssertFalse(model.queue.contains(where: { $0.id == gone.id }))
    }

    func testDismissingBannerDoesNotRemoveFailedTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        model.dismissErrorBanner()
        XCTAssertTrue(model.library.contains(where: { $0.id == bad.id }))
        XCTAssertTrue(model.isFailedTrack(bad.id))
        XCTAssertFalse(model.canRemoveBannerFailedTrack)
    }

    func testBannerRemoveTwiceDoesNothingTheSecondTime() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertFalse(model.removeBannerFailedTrack())
    }

    func testBannerRemoveKeepsPlayableTrack() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        XCTAssertTrue(model.removeBannerFailedTrack())
        XCTAssertTrue(model.library.contains(where: { $0.id == good.id }))
        XCTAssertTrue(model.queue.contains(where: { $0.id == good.id }))
    }

    func testErrorBannerRendersRemoveAction() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.setErrorRecoveryPolicy(.manual)
        model.playWithRecovery()
        let message = try XCTUnwrap(model.errorBannerMessage)
        render(PlaybackErrorBanner(model: model, message: message), width: 720, height: 80)
        render(AudioPlayerRootView(model: model))
    }
}
