import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewClipSegmentsModelTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewClipSegmentsModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-segments-\(UUID().uuidString)", isDirectory: true)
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
        library = ReviewNotesLibraryModel(replay: replay)
        model = ReviewClipSegmentsModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testPreviewApplyPersistenceUndoAndRedo() throws {
        model.parts = 3
        XCTAssertTrue(model.makePreview())
        XCTAssertEqual(model.preview?.resultingCount, 3)
        model.parts = 2
        XCTAssertNil(model.preview)
        XCTAssertFalse(model.apply())
        XCTAssertTrue(model.makePreview())
        XCTAssertTrue(model.apply())
        XCTAssertEqual(replay.saved.playlists[0].clips.count, 3)
        XCTAssertEqual(try store().load(), replay.saved)
        model.undo()
        XCTAssertEqual(replay.saved.playlists[0].clips.count, 2)
        model.redo()
        XCTAssertEqual(replay.saved.playlists[0].clips.count, 3)
        let view = ReviewClipSegmentsView(replay: replay, library: library, onClose: {})
        _ = view.body
    }

    func testSavedPresetsAndBatchEditing() throws {
        model.presetName = "Half Minute"
        model.mode = .maximumDuration
        model.maximumSeconds = 30
        model.expandBefore = 5
        XCTAssertTrue(model.savePreset())
        let id = try XCTUnwrap(model.selectedPresetID)
        XCTAssertEqual(try store().load()?.segmentPresets?.count, 1)
        model.mode = .single
        XCTAssertTrue(model.loadPreset(id))
        XCTAssertEqual(model.mode, .maximumDuration)
        XCTAssertEqual(model.startText, "0:05")
        model.batch = true
        XCTAssertTrue(model.makePreview())
        XCTAssertEqual(model.preview?.changes.count, 2)
        XCTAssertTrue(model.apply())
        XCTAssertEqual(replay.saved.playlists[0].clips.count, 6)
        model.presetName = "Renamed"
        XCTAssertTrue(model.savePreset(updateExisting: true))
        XCTAssertEqual(model.presets.first?.name, "Renamed")
        XCTAssertTrue(model.deletePreset(id))
        XCTAssertTrue(model.presets.isEmpty)
    }

    func testInvalidInputAndBlockedEditing() throws {
        let before = replay.saved
        model.endText = "invalid"
        XCTAssertFalse(model.makePreview())
        XCTAssertNotNil(model.errorText)
        model.endText = "30:00"
        XCTAssertFalse(model.makePreview())
        XCTAssertEqual(replay.saved, before)
        model.endText = "1:00"
        XCTAssertTrue(model.makePreview())
        replay.draft = replay.saved.playlists[0].clips[0]
        XCTAssertFalse(model.apply())
        XCTAssertEqual(replay.saved, before)
        replay.cancelDraft()
        XCTAssertTrue(model.apply())
    }

    func testSaveFailureKeepsPreviousClipsAndPreview() throws {
        let before = replay.saved
        XCTAssertTrue(model.makePreview())
        let file = directory.appendingPathComponent("replay.json")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertFalse(model.apply())
        XCTAssertNotNil(model.errorText)
        XCTAssertEqual(replay.saved, before)
        XCTAssertNotNil(model.preview)
    }
}
