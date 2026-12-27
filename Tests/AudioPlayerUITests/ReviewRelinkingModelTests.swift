import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewRelinkingModelTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewRelinkingModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-relink-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        player = PlayerViewModel(
            library: [first],
            controller: PlaybackController(playlist: Playlist(tracks: [first], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        replay.configureEngine(StubAudioEngine(), automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)
        XCTAssertTrue(replay.createPlaylist(title: "Morning Review"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Recall", start: "0:10", end: "1:10", notes: "Practice recall"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Second", start: "2:00", end: "3:00", notes: ""))
        try Data([0, 1, 2]).write(to: first.url)
        library = ReviewNotesLibraryModel(replay: replay)
        model = ReviewRelinkingModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testRelinkPersistenceAndPersistentRevert() throws {
        let source = try XCTUnwrap(model.source)
        model.selectTarget(source.id)
        model.offsetText = "5"
        model.policy = .trim
        XCTAssertTrue(model.savePreferences())
        XCTAssertTrue(model.makePreview())
        XCTAssertEqual(model.preview?.changes.count, 2)
        XCTAssertTrue(model.apply())
        XCTAssertEqual(replay.saved.playlists[0].clips.map(\.start), [15, 125])
        XCTAssertEqual(try store().load(), replay.saved)

        let reopened = ReviewRelinkingModel(replay: replay, library: library)
        XCTAssertEqual(reopened.policy, .trim)
        let record = try XCTUnwrap(reopened.history.first)
        XCTAssertTrue(reopened.revert(record.id))
        XCTAssertEqual(replay.saved.playlists[0].clips.map(\.start), [10, 120])
        XCTAssertTrue(reopened.history[0].reverted)
        reopened.undo()
        XCTAssertEqual(replay.saved.playlists[0].clips.map(\.start), [15, 125])
        reopened.redo()
        XCTAssertEqual(replay.saved.playlists[0].clips.map(\.start), [10, 120])
        XCTAssertTrue(reopened.clearHistory())
        XCTAssertTrue(reopened.history.isEmpty)
        let view = ReviewRelinkingView(replay: replay, library: library, onClose: {})
        _ = view.body
    }

    func testMissingFileInvalidOffsetAndChangedSettings() throws {
        let source = try XCTUnwrap(model.source)
        model.selectTarget(source.id)
        model.offsetText = "later"
        XCTAssertFalse(model.makePreview())
        XCTAssertNotNil(model.errorText)

        model.offsetText = "2"
        XCTAssertTrue(model.makePreview())
        model.includeArchived = false
        XCTAssertNil(model.preview)
        XCTAssertFalse(model.apply())

        XCTAssertTrue(model.makePreview())
        let before = replay.saved
        try FileManager.default.removeItem(at: directory.appendingPathComponent("first.mp3"))
        XCTAssertFalse(model.apply())
        XCTAssertNotNil(model.errorText)
        XCTAssertEqual(replay.saved, before)
        XCTAssertFalse(model.makePreview())
    }

    func testSaveFailureDoesNotChangeClips() throws {
        let source = try XCTUnwrap(model.source)
        model.selectTarget(source.id)
        model.offsetText = "3"
        XCTAssertTrue(model.makePreview())
        let before = replay.saved
        let file = directory.appendingPathComponent("replay.json")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertFalse(model.apply())
        XCTAssertEqual(replay.saved, before)
        XCTAssertNotNil(model.preview)
        XCTAssertNotNil(model.errorText)
    }
}
