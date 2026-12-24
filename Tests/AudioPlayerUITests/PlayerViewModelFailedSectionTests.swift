import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailedSectionTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failed-section-\(UUID().uuidString)")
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

    func testFailedSectionTitleAndSymbol() {
        XCTAssertEqual(LibrarySection.failed.title, "Failed")
        XCTAssertEqual(LibrarySection.failed.systemImage, "exclamationmark.triangle")
        XCTAssertTrue(LibrarySection.allCases.contains(.failed))
    }

    func testFailedSectionIsEmptyBeforeAnyFailure() throws {
        let model = makeModel([try goodWAV("good")])
        model.select(section: .failed)
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testFailedSectionListsOnlyFailedTracks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
    }

    func testFailedSectionIncludesUnsupportedAndMissingTracks() throws {
        let notes = try broken("notes", ext: "txt")
        let gone = AudioTrack(url: directory.appendingPathComponent("gone").appendingPathExtension("mp3"))
        let good = try goodWAV("good")
        let model = makeModel([notes, gone, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), Set([notes.id, gone.id]))
    }

    func testSuccessfulRetryRemovesTrackFromFailedSection() throws {
        let bad = try broken("repair")
        let model = makeModel([bad])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
        try SilentWAV.data(duration: 1).write(to: bad.url)
        XCTAssertEqual(model.retryCurrentTrack(), .retrySucceeded(trackID: bad.id))
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testClearingHistoryEmptiesFailedSection() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        XCTAssertEqual(model.visibleTracks.count, 1)
        model.clearErrorHistory()
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testSearchNarrowsFailedSection() throws {
        let bad = try broken("broken-song")
        let other = try broken("other-song", ext: "txt")
        let good = try goodWAV("good")
        let model = makeModel([bad, other, good])
        model.playWithRecovery()
        model.select(section: .failed)
        model.searchText = "broken"
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id])
    }

    func testOtherSectionsStillShowFailedTracks() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .allTracks)
        XCTAssertEqual(model.visibleTracks.map(\.id), [bad.id, good.id])
    }

    func testFailedSectionRendersInSidebarAndList() throws {
        let bad = try broken("bad")
        let good = try goodWAV("good")
        let model = makeModel([bad, good])
        model.playWithRecovery()
        model.select(section: .failed)
        render(LibrarySidebarView(model: model), width: 240, height: 480)
        render(LibraryTrackListView(model: model))
        render(AudioPlayerRootView(model: model))
    }
}
