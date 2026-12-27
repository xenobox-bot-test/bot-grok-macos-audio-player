import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewStudySessionPlannerModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewStudySessionPlannerModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-study-planner-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Design Systems", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Audio Craft", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        engine = StubAudioEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)

        XCTAssertTrue(replay.createPlaylist(title: "Source"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Grid", start: "0:00", end: "1:00", notes: "Keep consistent"))
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Mix", start: "0:00", end: "0:40", notes: ""))

        library = ReviewNotesLibraryModel(replay: replay)
        model = ReviewStudySessionPlannerModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testPlanSavePreferencesCreatePlaylistAndUndo() throws {
        model.preferences.budgetMinutes = 5
        model.preferences.strategy = .needsAnnotations
        model.preferences.playbackSpeed = 1.5
        model.savePreferences()
        XCTAssertEqual(replay.saved.studySessionPreferences?.budgetMinutes, 5)
        XCTAssertEqual(try store().load()?.studySessionPreferences?.playbackSpeed, 1.5)

        let planned = try XCTUnwrap(model.plan)
        XCTAssertEqual(planned.selected.map(\.clip.title), ["Mix", "Grid"])

        model.customTitle = "Quick Walk"
        let playlistID = try XCTUnwrap(model.createSessionPlaylist(play: false))
        let created = try XCTUnwrap(replay.saved.playlists.first { $0.id == playlistID })
        XCTAssertEqual(created.title, "Quick Walk")
        XCTAssertEqual(created.speed, 1.5)
        XCTAssertEqual(try store().load(), replay.saved)

        XCTAssertTrue(replay.undo())
        XCTAssertNil(replay.saved.playlists.first { $0.id == playlistID })

        let view = ReviewStudySessionPlannerView(replay: replay, library: library, onClose: {})
        _ = view.body
    }

    func testPreferenceSaveFailureIsReportedAndCanBeRetried() throws {
        model.preferences.budgetMinutes = 5
        model.savePreferences()
        XCTAssertNil(model.errorText)
        let before = replay.saved
        let undoCount = replay.undoStack.count

        let file = directory.appendingPathComponent("replay.json")
        let data = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)

        model.preferences.budgetMinutes = 10
        model.savePreferences()
        XCTAssertNotNil(model.errorText)
        XCTAssertNil(model.statusText)
        XCTAssertEqual(replay.saved, before)

        try FileManager.default.removeItem(at: file)
        try data.write(to: file)
        model.savePreferences()
        XCTAssertNil(model.errorText)
        XCTAssertEqual(model.statusText, "Saved study session preferences")
        XCTAssertEqual(try store().load()?.studySessionPreferences?.budgetMinutes, 10)
        XCTAssertEqual(replay.undoStack.count, undoCount)

        model.preferences.budgetMinutes = 0
        model.savePreferences()
        XCTAssertNotNil(model.errorText)
        XCTAssertNil(model.statusText)
        XCTAssertEqual(replay.saved.studySessionPreferences?.budgetMinutes, 10)
    }

    func testCreatingStudySessionStopsPreviousPlaylistAndCanStartNewOne() throws {
        let sourceID = try XCTUnwrap(replay.saved.selectedID)
        XCTAssertTrue(replay.play())
        XCTAssertTrue(replay.isPlaying)
        let created = try XCTUnwrap(model.createSessionPlaylist(play: false))
        XCTAssertFalse(replay.isPlaying)
        XCTAssertEqual(replay.saved.selectedID, created)

        XCTAssertTrue(replay.select(sourceID))
        XCTAssertTrue(replay.play())
        model.preferences.budgetMinutes = 0
        let before = replay.saved
        XCTAssertNil(model.createSessionPlaylist(play: false))
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.saved.selectedID, before.selectedID)

        model.preferences.budgetMinutes = 5
        let playing = try XCTUnwrap(model.createSessionPlaylist(play: true))
        XCTAssertEqual(replay.saved.selectedID, playing)
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(try store().load()?.selectedID, playing)
    }
}
