import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewNotesCoverageTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func clip(
        _ title: String,
        trackID: UUID,
        episode: String,
        show: String = "Daily Podcast",
        notes: String = "",
        tags: [String]? = nil
    ) -> ReviewReplayClip {
        var value = ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: trackID, episodeTitle: episode, show: show, timestamp: 10),
            notes: notes,
            start: 10,
            end: 40
        )
        value.tags = tags
        return value
    }

    private func fixture() throws -> (ReviewReplayState, UUID, UUID) {
        let trackA = UUID()
        let trackB = UUID()
        var state = ReviewReplayState()
        let playlist = ReviewReplayPlaylist(title: "Morning", clips: [
            clip("Complete", trackID: trackA, episode: "Episode A", notes: "Full note", tags: ["study"]),
            clip("Missing Cue", trackID: trackA, episode: "Episode A", notes: "Has note only", tags: ["study", "focus"]),
            clip("Missing Both", trackID: trackB, episode: "Episode B", notes: "", tags: nil)
        ], createdAt: now)
        state.playlists = [playlist]
        state.selectedID = playlist.id
        state.playlists[0].clips[1].start = 50
        state.playlists[0].clips[1].end = 80
        state.playlists[0].clips[1].position = 50

        let firstEntry = try XCTUnwrap(state.notesLibraryEntries().first { $0.clip.title == "Complete" })
        var cueState = ReviewMemoryCueState()
        cueState.cues = [ReviewMemoryCue(key: firstEntry.key, text: "Remember key point", updatedAt: now)]
        state.memoryCues = cueState
        return (state, trackA, trackB)
    }

    func testCoverageReportAggregatesOverallEpisodesAndTagsWithSorting() throws {
        let (state, trackA, trackB) = try fixture()
        let report = state.notesCoverageReport(at: now, sort: .needsAttention)

        XCTAssertEqual(report.overall.totalClips, 3)
        XCTAssertEqual(report.overall.withNotesCount, 2)
        XCTAssertEqual(report.overall.withCueCount, 1)
        XCTAssertEqual(report.overall.taggedCount, 2)
        XCTAssertEqual(report.overall.untaggedCount, 1)
        XCTAssertEqual(report.overall.needsAttentionCount, 2)

        XCTAssertEqual(report.episodes.count, 2)
        let epA = try XCTUnwrap(report.episodes.first { $0.trackID == trackA })
        let epB = try XCTUnwrap(report.episodes.first { $0.trackID == trackB })
        XCTAssertEqual(epA.summary.totalClips, 2)
        XCTAssertEqual(epA.summary.needsAttentionCount, 1)
        XCTAssertEqual(epA.summary.completionRate, 0.5, accuracy: 0.001)
        XCTAssertEqual(epB.summary.totalClips, 1)
        XCTAssertEqual(epB.summary.needsAttentionCount, 1)
        XCTAssertEqual(epB.summary.completionRate, 0, accuracy: 0.001)

        let byClips = state.notesCoverageReport(at: now, sort: .mostClips)
        XCTAssertEqual(byClips.episodes.map(\.trackID), [trackA, trackB])
        XCTAssertEqual(byClips.tags.map(\.tag), ["study", "focus"])
    }

    func testCreateNeedsAttentionPlaylistAndErrorCases() throws {
        var (state, trackA, _) = try fixture()

        let tagPlaylistID = try state.createNeedsAttentionPlaylist(scope: .tag("study"), at: now)
        let tagPlaylist = try XCTUnwrap(state.playlists.first { $0.id == tagPlaylistID })
        XCTAssertEqual(tagPlaylist.title, "Unfinished Notes - #study")
        XCTAssertEqual(tagPlaylist.clips.map(\.title), ["Missing Cue"])

        let untaggedID = try state.createNeedsAttentionPlaylist(scope: .untagged, at: now)
        let untaggedPlaylist = try XCTUnwrap(state.playlists.first { $0.id == untaggedID })
        XCTAssertEqual(untaggedPlaylist.clips.map(\.title), ["Missing Both"])

        let secondEntry = state.notesLibraryEntries().first { $0.clip.title == "Missing Cue" }
        var updatedCues = state.memoryCues ?? ReviewMemoryCueState()
        updatedCues.cues.append(ReviewMemoryCue(key: try XCTUnwrap(secondEntry).key, text: "Added cue", updatedAt: now))
        state.memoryCues = updatedCues
        XCTAssertThrowsError(try state.createNeedsAttentionPlaylist(scope: .episode(trackA), at: now))
        XCTAssertThrowsError(try state.createNeedsAttentionPlaylist(scope: .episode(UUID()), at: now))
        XCTAssertThrowsError(try state.createNeedsAttentionPlaylist(scope: .tag("missing"), at: now))
        XCTAssertNoThrow(try state.validate())
    }
}
