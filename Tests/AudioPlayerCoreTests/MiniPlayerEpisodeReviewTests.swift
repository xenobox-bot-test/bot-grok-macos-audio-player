import XCTest
@testable import AudioPlayerCore

final class MiniPlayerEpisodeReviewTests: XCTestCase {
    func testBadgePrefersRatingThenTagCountThenNote() {
        XCTAssertEqual(MiniPlayerEpisodeReview.badgeText(stars: 4, tagCount: 2, hasNote: true), "★4")
        XCTAssertEqual(MiniPlayerEpisodeReview.badgeText(stars: nil, tagCount: 2, hasNote: true), "#2")
        XCTAssertEqual(MiniPlayerEpisodeReview.badgeText(stars: nil, tagCount: 0, hasNote: true), "Note")
        XCTAssertEqual(MiniPlayerEpisodeReview.badgeText(stars: nil, tagCount: 0, hasNote: false), "Review")
        XCTAssertEqual(MiniPlayerEpisodeReview.badgeText(stars: 9, tagCount: 0, hasNote: false), "Review")
        XCTAssertFalse(MiniPlayerEpisodeReview.isHighlighted(stars: nil, tagCount: 0, hasNote: false))
        XCTAssertTrue(MiniPlayerEpisodeReview.isHighlighted(stars: nil, tagCount: 1, hasNote: false))
    }

    func testShowNameUsesAlbumThenArtist() {
        XCTAssertEqual(MiniPlayerEpisodeReview.showName(album: "Daily Show", artist: "Host"), "Daily Show")
        XCTAssertEqual(MiniPlayerEpisodeReview.showName(album: "  ", artist: "Host"), "Host")
        XCTAssertNil(MiniPlayerEpisodeReview.showName(album: nil, artist: nil))
    }

    func testTappingTheCurrentStarClearsTheRating() {
        XCTAssertTrue(MiniPlayerEpisodeReview.clearsRating(tapping: 3, current: 3))
        XCTAssertFalse(MiniPlayerEpisodeReview.clearsRating(tapping: 4, current: 3))
        XCTAssertFalse(MiniPlayerEpisodeReview.clearsRating(tapping: 3, current: nil))
        XCTAssertEqual(MiniPlayerEpisodeReview.ratingText(stars: 1), "Rated 1 star")
        XCTAssertEqual(MiniPlayerEpisodeReview.ratingText(stars: 5), "Rated 5 stars")
        XCTAssertEqual(MiniPlayerEpisodeReview.ratingText(stars: nil), "Not rated")
    }

    func testSuggestionsSkipCurrentTagsDeduplicateAndMatchTheQuery() {
        let library = ["Commute", "commute", "Interview", "Deep Dive", "Commute Home"]
        XCTAssertEqual(
            MiniPlayerEpisodeReview.suggestions(libraryTags: library, currentTags: ["interview"], query: ""),
            ["Commute", "Deep Dive", "Commute Home"]
        )
        XCTAssertEqual(
            MiniPlayerEpisodeReview.suggestions(libraryTags: library, currentTags: [], query: "  COMMUTE "),
            ["Commute", "Commute Home"]
        )
        XCTAssertEqual(
            MiniPlayerEpisodeReview.suggestions(libraryTags: library, currentTags: [], query: "", limit: 2),
            ["Commute", "Interview"]
        )
    }

    func testTagProblemsExplainDuplicatesLengthAndLimits() {
        XCTAssertNil(MiniPlayerEpisodeReview.tagProblem(draft: "   ", currentTags: []))
        XCTAssertNil(MiniPlayerEpisodeReview.tagProblem(draft: "New", currentTags: ["Old"]))
        XCTAssertEqual(MiniPlayerEpisodeReview.tagProblem(draft: " commute ", currentTags: ["Commute"]), "This episode already has commute")
        XCTAssertEqual(
            MiniPlayerEpisodeReview.tagProblem(draft: String(repeating: "a", count: 33), currentTags: []),
            "Tag names can be up to 32 characters"
        )
        let full = (1...12).map { "Tag \($0)" }
        XCTAssertEqual(MiniPlayerEpisodeReview.tagProblem(draft: "Extra", currentTags: full), "An episode can have up to 12 tags")
        XCTAssertTrue(MiniPlayerEpisodeReview.canAdd(draft: "New", currentTags: []))
        XCTAssertFalse(MiniPlayerEpisodeReview.canAdd(draft: " ", currentTags: []))
        XCTAssertFalse(MiniPlayerEpisodeReview.canAdd(draft: "Old", currentTags: ["old"]))
        XCTAssertEqual(MiniPlayerEpisodeReview.tagCountText(0), "No tags")
        XCTAssertEqual(MiniPlayerEpisodeReview.tagCountText(1), "1 tag")
        XCTAssertEqual(MiniPlayerEpisodeReview.tagCountText(3), "3 tags")
    }

    func testSummaryListsShowEpisodeRatingTagsAndNote() {
        XCTAssertEqual(
            MiniPlayerEpisodeReview.summaryLines(show: "Daily Show", episode: "Episode 1", stars: 4, tags: ["Commute", "Interview"], note: "  [2:30] Great point\n"),
            ["Show: Daily Show", "Episode: Episode 1", "Rating: 4 stars", "Tags: Commute, Interview", "Note:", "[2:30] Great point"]
        )
        XCTAssertEqual(
            MiniPlayerEpisodeReview.summaryLines(show: nil, episode: "Episode 2", stars: nil, tags: [], note: ""),
            ["Show: Unknown", "Episode: Episode 2", "Rating: Not rated", "Tags: None", "Note: None"]
        )
    }

    func testSignatureChangesWithTrackRatingTagsAndNote() {
        let track = UUID()
        let base = MiniPlayerEpisodeReview.signature(trackID: track, stars: nil, tags: [], savedNote: "")
        XCTAssertNotEqual(base, MiniPlayerEpisodeReview.signature(trackID: UUID(), stars: nil, tags: [], savedNote: ""))
        XCTAssertNotEqual(base, MiniPlayerEpisodeReview.signature(trackID: track, stars: 2, tags: [], savedNote: ""))
        XCTAssertNotEqual(base, MiniPlayerEpisodeReview.signature(trackID: track, stars: nil, tags: ["A"], savedNote: ""))
        XCTAssertNotEqual(base, MiniPlayerEpisodeReview.signature(trackID: track, stars: nil, tags: [], savedNote: "Hi"))
        XCTAssertEqual(base, MiniPlayerEpisodeReview.signature(trackID: track, stars: nil, tags: [], savedNote: "  "))
        XCTAssertEqual(
            MiniPlayerEpisodeReview.signature(trackID: track, stars: nil, tags: ["Commute"], savedNote: ""),
            MiniPlayerEpisodeReview.signature(trackID: track, stars: nil, tags: ["commute"], savedNote: "")
        )
    }

    func testButtonHelpDescribesWhatIsSet() {
        XCTAssertEqual(MiniPlayerEpisodeReviewText.buttonHelp(stars: nil, tagCount: 0, hasNote: false), "Notes, Tags and Rating")
        XCTAssertEqual(MiniPlayerEpisodeReviewText.buttonHelp(stars: 4, tagCount: 1, hasNote: true), "Notes, Tags and Rating, 4 stars, 1 tag, note")
        XCTAssertEqual(MiniPlayerEpisodeReviewText.title(for: nil), "Notes, Tags and Rating")
        XCTAssertEqual(MiniPlayerEpisodeReviewText.title(for: "Episode 1"), "Notes, Tags and Rating for Episode 1")
        XCTAssertEqual(MiniPlayerEpisodeReviewText.insertTimestampTitle(at: 150), "Insert [2:30]")
    }
}
