import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewSmartCollectionSnapshotsModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var currentTime = Date(timeIntervalSince1970: 1_800_000_000)

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-sc-snap-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { [weak self] in self?.currentTime ?? Date(timeIntervalSince1970: 1_800_000_000) }
        engine = StubAudioEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)

        XCTAssertTrue(replay.createPlaylist(title: "Morning Review"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Recall", start: "0:10", end: "0:30", notes: "Practice recall"))
        library = ReviewNotesLibraryModel(replay: replay)
    }

    override func tearDown() async throws {
        replay.pause()
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testBaselineTrackingNewOnlyFilterPlaylistCreationAndUndo() throws {
        let collectionID = try XCTUnwrap(library.saveSmartCollection(name: "All Clips"))
        XCTAssertFalse(library.toggleShowNewOnlyForActiveCollection())
        XCTAssertNotNil(library.errorText)

        XCTAssertTrue(library.markSmartCollectionChecked(collectionID))
        XCTAssertEqual(try store().load()?.smartCollectionSnapshot(collectionID)?.clipIDs.count, 1)
        XCTAssertEqual(library.activeSmartCollectionDiff?.addedCount, 0)
        XCTAssertEqual(library.smartCollectionDiffSummary(try XCTUnwrap(library.activeSmartCollectionDiff)), "Up to date since last check")

        currentTime = currentTime.addingTimeInterval(120)
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Stars", start: "1:00", end: "1:30", notes: "Look at the sky"))
        let diff = try XCTUnwrap(library.activeSmartCollectionDiff)
        XCTAssertEqual(diff.added.map(\.clip.title), ["Stars"])
        XCTAssertEqual(library.smartCollectionDiffSummary(diff), "1 new since last check")

        XCTAssertTrue(library.toggleShowNewOnlyForActiveCollection())
        XCTAssertTrue(library.showingNewOnlyForSmartCollection)
        XCTAssertEqual(library.results.map(\.clip.title), ["Stars"])

        let newPlaylistID = try XCTUnwrap(library.createPlaylistFromNewSmartCollectionClips(collectionID, play: false))
        let created = try XCTUnwrap(replay.saved.playlists.first { $0.id == newPlaylistID })
        XCTAssertEqual(created.title, "All Clips (New)")
        XCTAssertEqual(created.clips.map(\.title), ["Stars"])

        XCTAssertTrue(library.clearSmartCollectionSnapshot(collectionID))
        XCTAssertFalse(library.showingNewOnlyForSmartCollection)
        XCTAssertNil(library.activeSmartCollectionDiff)

        XCTAssertTrue(replay.undo())
        XCTAssertNotNil(library.activeSmartCollectionDiff)
        XCTAssertEqual(try store().load(), replay.saved)

        let bar = ReviewSmartCollectionBaselineBar(
            library: library,
            collection: try XCTUnwrap(replay.saved.smartCollection(collectionID))
        )
        _ = bar.body
    }
}
