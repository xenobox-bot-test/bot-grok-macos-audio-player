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
}
