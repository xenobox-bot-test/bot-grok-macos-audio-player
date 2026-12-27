import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewStudyDigestTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeState() -> ReviewReplayState {
        let trackA = UUID()
        let trackB = UUID()
        var clip1 = ReviewReplayClip(
            title: "Actor Reentrancy <Important>",
            source: PodcastGlossarySource(trackID: trackA, episodeTitle: "Concurrency Deep Dive", show: "Swift Talk", timestamp: 65),
            notes: "Always re-check state after await & avoid assumptions.",
            impact: 5,
            start: 65,
            end: 130
        )
        clip1.tags = ["swift", "concurrency"]

        var clip2 = ReviewReplayClip(
            title: "Cache Eviction",
            source: PodcastGlossarySource(trackID: trackB, episodeTitle: "Distributed Systems", show: "Systems Cast", timestamp: 12),
            notes: "Use LRU with bounded memory.",
            impact: 4,
            start: 12,
            end: 72
        )
        clip2.tags = nil

        let playlist = ReviewReplayPlaylist(title: "Engineering Notes", clips: [clip1, clip2], createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [playlist]
        state.selectedID = playlist.id
        var cues = ReviewMemoryCueState()
        cues.cues = [
            ReviewMemoryCue(key: ReviewRecallKey(clip1), text: "What happens across suspension points?", updatedAt: now)
        ]
        state.memoryCues = cues
        return state
    }

    func testProfileCRUDValidationPresetsAndCodable() throws {
        var state = makeState()
        XCTAssertEqual(try state.installBuiltInDigestProfiles(at: now), 3)
        XCTAssertEqual(try state.installBuiltInDigestProfiles(at: now), 0)

        let custom = ReviewDigestProfile(name: "Obsidian Daily", format: .markdown, grouping: .tag, createdAt: now)
        try state.saveDigestProfile(custom)
        XCTAssertEqual(state.savedDigestProfiles.count, 4)

        let duplicate = ReviewDigestProfile(name: "obsidian daily", format: .html, grouping: .flat, createdAt: now)
        XCTAssertThrowsError(try state.saveDigestProfile(duplicate))

        let emptyName = ReviewDigestProfile(name: "   ", format: .markdown, grouping: .episode, createdAt: now)
        XCTAssertThrowsError(try state.saveDigestProfile(emptyName))

        let encoded = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: encoded)
        XCTAssertEqual(decoded.savedDigestProfiles, state.savedDigestProfiles)
        XCTAssertNoThrow(try decoded.validate())

        try state.deleteDigestProfile(custom.id)
        XCTAssertEqual(state.savedDigestProfiles.count, 3)
        XCTAssertThrowsError(try state.deleteDigestProfile(UUID()))
    }

    func testGenerateMarkdownPlainTextAndEscapedHTMLAcrossGroupings() throws {
        let state = makeState()
        let entries = state.notesLibraryEntries()

        let mdProfile = ReviewDigestProfile(name: "MD", format: .markdown, grouping: .episode, createdAt: now)
        let md = try state.generateStudyDigest(title: "Weekly Study", entries: entries, profile: mdProfile, at: now)
        XCTAssertEqual(md.sections.count, 2)
        XCTAssertEqual(md.clipCount, 2)
        XCTAssertEqual(md.suggestedFilename, "weekly-study.md")
        XCTAssertTrue(md.content.contains("# Weekly Study"))
        XCTAssertTrue(md.content.contains("## Concurrency Deep Dive"))
        XCTAssertTrue(md.content.contains("> Memory Cue: What happens across suspension points?"))

        let htmlProfile = ReviewDigestProfile(name: "HTML", format: .html, grouping: .tag, createdAt: now)
        let html = try state.generateStudyDigest(title: "Tag Digest", entries: entries, profile: htmlProfile, at: now)
        XCTAssertEqual(html.sections.map(\.title), ["#concurrency", "#swift", "Untagged"])
        XCTAssertEqual(html.suggestedFilename, "tag-digest.html")
        XCTAssertTrue(html.content.contains("Actor Reentrancy &lt;Important&gt;"))
        XCTAssertTrue(html.content.contains("await &amp; avoid assumptions."))

        let txtProfile = ReviewDigestProfile(name: "TXT", format: .plainText, grouping: .flat, includeTableOfContents: false, createdAt: now)
        let txt = try state.generateStudyDigest(title: "Quick Print", entries: entries, profile: txtProfile, at: now)
        XCTAssertEqual(txt.sections.count, 1)
        XCTAssertEqual(txt.suggestedFilename, "quick-print.txt")
        XCTAssertTrue(txt.content.contains("ALL CLIPS"))

        XCTAssertThrowsError(try state.generateStudyDigest(title: "Empty", entries: [], profile: mdProfile, at: now))
        XCTAssertThrowsError(try state.generateStudyDigest(title: "   ", entries: entries, profile: mdProfile, at: now))
    }

    func testDigestSeparatesDifferentEpisodesAndPlaylistsWithTheSameTitle() throws {
        var state = makeState()
        let first = state.playlists[0].clips[0]
        state.playlists[0].clips[1].source.episodeTitle = first.source.episodeTitle
        let repeated = ReviewReplayClip(
            title: "Another moment",
            source: first.source,
            notes: "",
            start: 140,
            end: 160
        )
        state.playlists[0].clips.append(repeated)
        let other = ReviewReplayClip(
            title: "Other playlist clip",
            source: first.source,
            notes: "",
            start: 170,
            end: 180
        )
        state.playlists.append(ReviewReplayPlaylist(title: state.playlists[0].title, clips: [other], createdAt: now))

        let episodes = try state.generateStudyDigest(
            title: "Digest",
            entries: state.notesLibraryEntries(),
            profile: ReviewDigestProfile(name: "Episodes", grouping: .episode, createdAt: now),
            at: now
        )
        XCTAssertEqual(episodes.sections.map(\.clipCount), [3, 1])
        XCTAssertEqual(episodes.sections.map(\.title), ["Concurrency Deep Dive", "Concurrency Deep Dive (2)"])

        let playlists = try state.generateStudyDigest(
            title: "Digest",
            entries: state.notesLibraryEntries(),
            profile: ReviewDigestProfile(name: "Playlists", grouping: .playlist, createdAt: now),
            at: now
        )
        XCTAssertEqual(playlists.sections.map(\.clipCount), [3, 1])
        XCTAssertEqual(Set(playlists.sections.map(\.title)).count, 2)
    }

    func testHTMLDigestEscapesCharactersFollowedByCombiningMarks() throws {
        var state = makeState()
        state.playlists[0].clips[0].notes = "<\u{0301}script> & \u{1F3A7}"
        let document = try state.generateStudyDigest(
            title: "Digest",
            entries: state.notesLibraryEntries(),
            profile: ReviewDigestProfile(name: "HTML", format: .html, createdAt: now),
            at: now
        )
        XCTAssertTrue(document.content.contains("&lt;\u{0301}script&gt; &amp; \u{1F3A7}"))
        XCTAssertFalse(document.content.contains("<\u{0301}script"))
    }
}
