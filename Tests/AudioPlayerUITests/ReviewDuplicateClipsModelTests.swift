import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewDuplicateClipsModelTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewDuplicateClipsModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-duplicates-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        track = AudioTrack(url: directory.appendingPathComponent("episode.mp3"), title: "Habit Science", duration: 1_200, kind: .podcast)
        player = PlayerViewModel(
            library: [track],
            controller: PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        engine = StubAudioEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)

        XCTAssertTrue(replay.createPlaylist(title: "Playlist A"))
        XCTAssertTrue(replay.addClip(trackID: track.id, title: "Intro", start: "0:10", end: "0:40", notes: "Note A"))
        XCTAssertTrue(replay.createPlaylist(title: "Playlist B"))
        XCTAssertTrue(replay.addClip(trackID: track.id, title: "Intro Overlap", start: "0:25", end: "0:55", notes: "Note B"))

        library = ReviewNotesLibraryModel(replay: replay)
        model = ReviewDuplicateClipsModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testMergeDismissRestoreAndUndoPersistCorrectly() throws {
        XCTAssertEqual(model.visibleClusters.count, 1)
        let cluster = try XCTUnwrap(model.visibleClusters.first)

        model.dismissCluster(cluster)
        XCTAssertTrue(model.visibleClusters.isEmpty)
        XCTAssertEqual(model.dismissedCount, 1)

        model.restoreDismissed()
        XCTAssertEqual(model.visibleClusters.count, 1)

        let preview = try XCTUnwrap(model.previewMerge(for: cluster))
        XCTAssertEqual(preview.mergedStart, 10)
        XCTAssertEqual(preview.mergedEnd, 55)

        XCTAssertTrue(model.applyMerge(for: cluster))
        XCTAssertTrue(model.visibleClusters.isEmpty)
        XCTAssertEqual(replay.saved.notesLibraryEntries().count, 1)
        XCTAssertEqual(try store().load(), replay.saved)

        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.saved.notesLibraryEntries().count, 2)
        XCTAssertEqual(model.visibleClusters.count, 1)

        let refreshed = try XCTUnwrap(model.visibleClusters.first)
        model.filterLibraryToEpisode(refreshed)
        XCTAssertEqual(library.query.trackID, track.id)

        XCTAssertTrue(model.keepPrimaryOnly(for: refreshed))
        XCTAssertEqual(replay.saved.notesLibraryEntries().count, 1)

        let view = ReviewDuplicateClipsView(replay: replay, library: library, onClose: {})
        _ = view.body
    }
}
