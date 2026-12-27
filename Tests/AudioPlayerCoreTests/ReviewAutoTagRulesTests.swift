import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewAutoTagRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeState() -> ReviewReplayState {
        let trackID = UUID()
        var clip1 = ReviewReplayClip(
            title: "Swift Actor Isolation",
            source: PodcastGlossarySource(trackID: trackID, episodeTitle: "Concurrency Episode", show: "Swift Cast", timestamp: 20),
            notes: "Remember to check actor reentrancy and try this in production.",
            impact: 5,
            start: 20,
            end: 80
        )
        clip1.tags = ["swift"]

        var clip2 = ReviewReplayClip(
            title: "Reading List",
            source: PodcastGlossarySource(trackID: trackID, episodeTitle: "Designing Data-Intensive Apps", show: "Tech Books", timestamp: 100),
            notes: "Great book chapter on replication.",
            impact: 3,
            start: 100,
            end: 160
        )
        clip2.tags = nil

        let playlist = ReviewReplayPlaylist(title: "Study", clips: [clip1, clip2], createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [playlist]
        state.selectedID = playlist.id
        var cues = ReviewMemoryCueState()
        cues.cues = [
            ReviewMemoryCue(key: ReviewRecallKey(clip1), text: "Explain actor isolation boundary", updatedAt: now)
        ]
        state.memoryCues = cues
        return state
    }

    func testRuleCRUDValidationOrderingPresetsAndCodable() throws {
        var state = makeState()
        XCTAssertEqual(try state.installBuiltInAutoTagRules(at: now), 3)
        XCTAssertEqual(try state.installBuiltInAutoTagRules(at: now), 0)

        let custom = ReviewAutoTagRule(
            name: "Swift Concurrency",
            field: .memoryCue,
            matchMode: .containsAll,
            keywords: ["actor", "isolation"],
            minimumImpact: 4,
            tagsToApply: ["concurrency", "swift"],
            createdAt: now
        )
        try state.saveAutoTagRule(custom)
        XCTAssertEqual(state.savedAutoTagRules.count, 4)

        let duplicate = ReviewAutoTagRule(name: "swift concurrency", keywords: ["actor"], tagsToApply: ["swift"], createdAt: now)
        XCTAssertThrowsError(try state.saveAutoTagRule(duplicate))

        let badImpact = ReviewAutoTagRule(name: "Bad Impact", keywords: ["actor"], minimumImpact: 9, tagsToApply: ["swift"], createdAt: now)
        XCTAssertThrowsError(try state.saveAutoTagRule(badImpact))

        try state.moveAutoTagRule(custom.id, offset: -1)
        XCTAssertEqual(state.savedAutoTagRules[2].id, custom.id)

        try state.toggleAutoTagRule(custom.id, isEnabled: false, at: now)
        XCTAssertFalse(state.savedAutoTagRules[2].isEnabled)

        let encoded = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: encoded)
        XCTAssertEqual(decoded.savedAutoTagRules, state.savedAutoTagRules)
        XCTAssertNoThrow(try decoded.validate())

        try state.deleteAutoTagRule(custom.id)
        XCTAssertEqual(state.savedAutoTagRules.count, 3)
        XCTAssertThrowsError(try state.deleteAutoTagRule(UUID()))
    }

    func testPreviewAndApplyAcrossFieldsModesAndTagLimit() throws {
        var state = makeState()
        let cueRule = ReviewAutoTagRule(
            name: "Cue Rule",
            field: .memoryCue,
            matchMode: .exactPhrase,
            keywords: ["actor isolation"],
            minimumImpact: 4,
            tagsToApply: ["concurrency", "swift"],
            createdAt: now
        )
        let bookRule = ReviewAutoTagRule(
            name: "Book Rule",
            field: .clipNotes,
            matchMode: .containsAll,
            keywords: ["book", "replication"],
            minimumImpact: nil,
            tagsToApply: ["reading", "databases"],
            createdAt: now
        )
        let disabledRule = ReviewAutoTagRule(
            name: "Disabled Rule",
            isEnabled: false,
            field: .anyText,
            matchMode: .containsAny,
            keywords: ["actor", "book"],
            tagsToApply: ["ignored"],
            createdAt: now
        )
        try state.saveAutoTagRule(cueRule)
        try state.saveAutoTagRule(bookRule)
        try state.saveAutoTagRule(disabledRule)

        let entries = state.notesLibraryEntries()
        let preview = try state.previewAutoTagRules(entries: entries)
        XCTAssertEqual(preview.evaluatedRuleCount, 2)
        XCTAssertEqual(preview.matches.count, 2)
        XCTAssertEqual(preview.matches[0].tagsToAdd, ["concurrency"])
        XCTAssertEqual(preview.matches[1].tagsToAdd, ["reading", "databases"])

        let result = try state.applyAutoTagRules(entries: entries)
        XCTAssertEqual(result.updatedClips, 2)
        XCTAssertEqual(result.addedTags, 3)
        XCTAssertEqual(result.skippedDueToLimit, 0)
        XCTAssertEqual(state.playlists[0].clips[0].clipTags, ["swift", "concurrency"])
        XCTAssertEqual(state.playlists[0].clips[1].clipTags, ["reading", "databases"])

        XCTAssertThrowsError(try state.applyAutoTagRules(entries: state.notesLibraryEntries()))
    }

    func testAutoTaggingUsesCurrentClipsAndIgnoresDeletedAndRepeatedEntries() throws {
        var state = makeState()
        let rule = ReviewAutoTagRule(
            name: "Books",
            field: .clipNotes,
            matchMode: .containsAny,
            keywords: ["book"],
            tagsToApply: ["reading"],
            createdAt: now
        )
        try state.saveAutoTagRule(rule)
        let stale = state.notesLibraryEntries()

        state.playlists[0].clips[1].notes = "Rewritten as a lecture summary"
        state.playlists[0].clips[0].notes = "A useful book about concurrency"
        let preview = try state.previewAutoTagRules(entries: stale + stale)
        XCTAssertEqual(preview.scannedClipCount, 2)
        XCTAssertEqual(preview.matches.map(\.location), [stale[0].location])

        let result = try state.applyAutoTagRules(entries: stale + stale)
        XCTAssertEqual(result.updatedClips, 1)
        XCTAssertEqual(result.addedTags, 1)
        XCTAssertEqual(state.playlists[0].clips[0].clipTags, ["swift", "reading"])
        XCTAssertNil(state.playlists[0].clips[1].tags)

        state.playlists[0].clips.removeFirst()
        state.playlists[0].currentClipID = state.playlists[0].clips.first?.id
        let before = state
        XCTAssertEqual(try state.previewAutoTagRules(entries: stale).scannedClipCount, 1)
        XCTAssertThrowsError(try state.applyAutoTagRules(entries: stale))
        XCTAssertEqual(state, before)
    }
}
