import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewNotesCoverageModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewNotesCoverageModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-coverage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        engine = StubAudioEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)

        XCTAssertTrue(replay.createPlaylist(title: "Morning Review"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Recall", start: "0:10", end: "0:30", notes: "Practice recall"))
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Stars", start: "1:00", end: "1:30", notes: ""))
        library = ReviewNotesLibraryModel(replay: replay)
        let recall = try XCTUnwrap(replay.saved.notesLibraryEntries().first { $0.clip.title == "Recall" })
        XCTAssertTrue(library.addTags("study", to: recall.id))
        model = ReviewNotesCoverageModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testFilteringAndUnfinishedPlaylistCreationWithUndo() throws {
        let report = model.report
        XCTAssertEqual(report.overall.totalClips, 2)
        XCTAssertEqual(report.overall.withNotesCount, 1)
        XCTAssertEqual(report.overall.needsAttentionCount, 2)
        XCTAssertEqual(model.percentageText(report.overall.notesRate), "50%")

        model.filterLibrary(byEpisode: first.id)
        XCTAssertEqual(library.query.trackID, first.id)
        XCTAssertEqual(library.results.map(\.clip.title), ["Recall"])

        model.filterLibrary(byTag: "study")
        XCTAssertEqual(library.query.tags, ["study"])
        XCTAssertEqual(library.results.map(\.clip.title), ["Recall"])

        model.filterLibraryUntagged()
        XCTAssertTrue(library.query.untaggedOnly)
        XCTAssertEqual(library.results.map(\.clip.title), ["Stars"])

        let playlistID = try XCTUnwrap(model.createNeedsAttentionPlaylist(scope: .episode(second.id), play: false))
        let created = try XCTUnwrap(replay.saved.playlists.first { $0.id == playlistID })
        XCTAssertEqual(created.clips.map(\.title), ["Stars"])
        XCTAssertEqual(try store().load(), replay.saved)

        XCTAssertTrue(replay.undo())
        XCTAssertNil(replay.saved.playlists.first { $0.id == playlistID })

        let view = ReviewNotesCoverageView(replay: replay, library: library, onClose: {})
        _ = view.body
    }
}
