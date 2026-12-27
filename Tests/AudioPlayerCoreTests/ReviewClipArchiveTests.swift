import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewClipArchiveTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func fixture() -> ReviewReplayState {
        let source = PodcastGlossarySource(trackID: UUID(), episodeTitle: "Episode", show: "Show", timestamp: 0)
        var clips: [ReviewReplayClip] = []
        for index in 0..<3 {
            var clip = ReviewReplayClip(title: "Clip \(index + 1)", source: source, notes: "Note \(index + 1)", start: Double(index * 30), end: Double(index * 30 + 20))
            clip.tags = ["topic\(index + 1)"]
            clips.append(clip)
        }
        clips[1].position = 40
        clips[1].status = .inProgress
        clips[1].playCount = 2
        let playlist = ReviewReplayPlaylist(title: "Review", clips: clips, createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [playlist]
        state.selectedID = playlist.id
        var cues = ReviewMemoryCueState()
        cues.cues = [ReviewMemoryCue(key: ReviewRecallKey(clips[1]), text: "Remember this", updatedAt: now)]
        state.memoryCues = cues
        state.recallRecords = [ReviewRecallRecord(key: ReviewRecallKey(clips[1]), schedule: ReviewRecallSchedule())]
        return state
    }

    private func locations(_ state: ReviewReplayState, _ indices: [Int]) -> Set<ReviewAnnotationLocation> {
        let playlist = state.playlists[0]
        return Set(indices.map { ReviewAnnotationLocation(playlistID: playlist.id, clipID: playlist.clips[$0].id) })
    }

    func testArchiveAndRestoreOriginalOrderProgressAndRecall() throws {
        var state = fixture()
        let original = state.playlists[0]
        state.playlists[0].currentClipID = original.clips[1].id
        let ids = try state.archiveReviewClips(locations(state, [1, 2]), folder: "Later", reason: "Finished for now", at: now)
        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(state.playlists[0].clips.map(\.title), ["Clip 1"])
        XCTAssertEqual(state.playlists[0].currentClipID, original.clips[0].id)
        state.recallRecords = []
        state.memoryCues?.cues = []
        state = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        let result = try state.restoreArchivedClips(Set(ids), destination: .original, resetProgress: false, at: now)
        XCTAssertEqual(result.restored.count, 2)
        XCTAssertEqual(state.playlists[0].clips, original.clips)
        XCTAssertEqual(state.memoryCues?.cues.first?.text, "Remember this")
        XCTAssertEqual(state.recallRecords?.count, 1)
        XCTAssertTrue(state.clipArchive?.clips.isEmpty == true)
    }

    func testRestoreRecreatesDeletedPlaylistAndSupportsReset() throws {
        var state = fixture()
        let playlist = state.playlists[0]
        let ids = try state.archiveReviewClips(locations(state, [0, 1, 2]), folder: "", reason: "", at: now)
        XCTAssertNil(state.playlists[0].currentClipID)
        state.playlists = []
        state.selectedID = nil
        let result = try state.restoreArchivedClips(Set(ids), destination: .original, resetProgress: true, at: now)
        XCTAssertEqual(result.createdPlaylists, [playlist.id])
        XCTAssertEqual(state.selectedID, playlist.id)
        XCTAssertEqual(state.playlists[0].clips.map(\.id), playlist.clips.map(\.id))
        XCTAssertTrue(state.playlists[0].clips.allSatisfy { $0.status == .pending && $0.position == $0.start })
    }

    func testDuplicatesRemainArchivedAndMissingSelectionsAreAtomic() throws {
        var state = fixture()
        let ids = try state.archiveReviewClips(locations(state, [0, 1]), folder: "", reason: "", at: now)
        let archived = try XCTUnwrap(state.clipArchive?.clips.first)
        state.playlists[0].clips.append(archived.clip)
        let result = try state.restoreArchivedClips(Set(ids), destination: .original, resetProgress: false, at: now)
        XCTAssertEqual(result.restored.count, 1)
        XCTAssertEqual(result.skipped, [archived.id])
        let before = state
        XCTAssertThrowsError(try state.restoreArchivedClips([archived.id], destination: .original, resetProgress: false, at: now))
        XCTAssertThrowsError(try state.restoreArchivedClips([archived.id], destination: .playlist(UUID()), resetProgress: false, at: now))
        XCTAssertThrowsError(try state.archiveReviewClips(
            [ReviewAnnotationLocation(playlistID: state.playlists[0].id, clipID: UUID())],
            folder: "", reason: "", at: now
        ))
        XCTAssertEqual(state, before)
        let moved = try state.restoreArchivedClips([archived.id], destination: .newPlaylist("Recovered"), resetProgress: false, at: now)
        XCTAssertEqual(moved.createdPlaylists.count, 1)
        XCTAssertEqual(state.playlists.last?.title, "Recovered")
    }

    func testFoldersSearchPreferencesAndDeletion() throws {
        var state = fixture()
        let ids = try state.archiveReviewClips(locations(state, [0, 1]), folder: "Science", reason: "Revisit", at: now)
        try state.setClipArchivePreferences(defaultFolder: "Science", resetProgressOnRestore: true)
        try state.updateArchivedClip(ids[1], folder: "science", reason: "Check experiment")
        XCTAssertEqual(state.clipArchive?.folders, ["Science"])
        XCTAssertEqual(state.clipArchive?.search("experiment").map(\.id), [ids[1]])
        try state.renameArchiveFolder("Science", to: "Research")
        XCTAssertEqual(state.clipArchive?.defaultFolder, "Research")
        XCTAssertEqual(state.clipArchive?.search("", folder: "Research").count, 2)
        XCTAssertThrowsError(try state.updateArchivedClip(ids[0], folder: String(repeating: "a", count: 81), reason: ""))
        try state.deleteArchivedClips([ids[0]])
        XCTAssertEqual(state.clipArchive?.clips.map(\.id), [ids[1]])
        XCTAssertThrowsError(try state.deleteArchivedClips([ids[0]]))
        let legacy = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(fixture()))
        XCTAssertNil(legacy.clipArchive)
        XCTAssertNoThrow(try legacy.validate())
    }

    func testInvalidArchivedMetadataFailsValidation() throws {
        var state = fixture()
        try state.archiveReviewClips(locations(state, [0]), folder: "", reason: "", at: now)
        state.clipArchive?.clips[0].clip.end = -1
        XCTAssertThrowsError(try state.validate())
    }
}
