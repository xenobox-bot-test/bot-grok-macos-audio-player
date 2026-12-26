import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerEpisodeReviewTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var other: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode 1", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        other = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Episode 2", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, other], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track, other], controller: controller)
    }

    func testReviewStartsWithReviewBadgeForTheCurrentEpisode() {
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertEqual(model.miniPlayerReviewBadgeText, "Review")
        XCTAssertFalse(model.miniPlayerReviewIsHighlighted)
        XCTAssertEqual(model.miniPlayerReviewTitle, "Notes, Tags and Rating for Episode 1")
        XCTAssertEqual(model.miniPlayerReviewRatingText, "Not rated")
        XCTAssertEqual(model.miniPlayerReviewTagCountText, "No tags")
        XCTAssertNil(model.miniPlayerReviewStatusText)
    }

    func testRatingStarsAndTappingTheSameStarClearsTheRating() {
        XCTAssertTrue(model.tapMiniPlayerReviewStar(4))
        XCTAssertEqual(model.trackRating(for: track.id), 4)
        XCTAssertEqual(model.miniPlayerReviewBadgeText, "★4")
        XCTAssertTrue(model.miniPlayerReviewIsHighlighted)
        XCTAssertEqual(model.miniPlayerReviewRatingText, "Rated 4 stars")
        XCTAssertTrue(model.isMiniPlayerReviewStarFilled(4))
        XCTAssertFalse(model.isMiniPlayerReviewStarFilled(5))
        XCTAssertEqual(model.miniPlayerReviewStarHelp(4), "Clear rating")
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Rated this episode 4 stars")
        XCTAssertTrue(model.tapMiniPlayerReviewStar(2))
        XCTAssertEqual(model.trackRating(for: track.id), 2)
        XCTAssertTrue(model.tapMiniPlayerReviewStar(2))
        XCTAssertNil(model.trackRating(for: track.id))
        XCTAssertEqual(model.miniPlayerReviewBadgeText, "Review")
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Cleared the rating for this episode")
        XCTAssertFalse(model.tapMiniPlayerReviewStar(7))
    }

    func testAddingACustomTagNormalizesItAndRejectsDuplicates() {
        model.miniPlayerReviewTagDraft = "   Commute   home "
        XCTAssertTrue(model.canAddMiniPlayerReviewTag)
        XCTAssertTrue(model.addMiniPlayerReviewTag())
        XCTAssertEqual(model.miniPlayerReviewTags, ["Commute home"])
        XCTAssertEqual(model.miniPlayerReviewTagDraft, "")
        XCTAssertEqual(model.miniPlayerReviewBadgeText, "#1")
        XCTAssertEqual(model.miniPlayerReviewTagCountText, "1 tag")
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Added the tag Commute home")
        model.miniPlayerReviewTagDraft = "commute HOME"
        XCTAssertFalse(model.canAddMiniPlayerReviewTag)
        XCTAssertEqual(model.miniPlayerReviewTagProblemText, "This episode already has commute HOME")
        XCTAssertFalse(model.addMiniPlayerReviewTag())
        XCTAssertEqual(model.miniPlayerReviewTags, ["Commute home"])
        model.miniPlayerReviewTagDraft = ""
        XCTAssertFalse(model.addMiniPlayerReviewTag())
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Enter a tag name")
    }

    func testSuggestionsComeFromLibraryTagsAndToggleOnAndOff() {
        XCTAssertTrue(model.addTrackTag("Interview", to: other.id))
        XCTAssertTrue(model.addTrackTag("Deep Dive", to: other.id))
        XCTAssertEqual(model.miniPlayerReviewTagSuggestions, ["Deep Dive", "Interview"])
        XCTAssertTrue(model.toggleMiniPlayerReviewTag("Interview"))
        XCTAssertEqual(model.miniPlayerReviewTags, ["Interview"])
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Added the tag Interview")
        XCTAssertEqual(model.miniPlayerReviewTagSuggestions, ["Deep Dive"])
        model.miniPlayerReviewTagDraft = "deep"
        XCTAssertEqual(model.miniPlayerReviewTagSuggestions, ["Deep Dive"])
        model.miniPlayerReviewTagDraft = "zzz"
        XCTAssertEqual(model.miniPlayerReviewTagSuggestions, [])
        XCTAssertTrue(model.toggleMiniPlayerReviewTag("Interview"))
        XCTAssertEqual(model.miniPlayerReviewTags, [])
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Removed the tag Interview")
        XCTAssertTrue(model.toggleMiniPlayerReviewTag("Deep Dive"))
        XCTAssertTrue(model.removeMiniPlayerReviewTag("Deep Dive"))
        XCTAssertEqual(model.miniPlayerReviewTags, [])
        XCTAssertFalse(model.removeMiniPlayerReviewTag("Deep Dive"))
    }

    func testSavingANoteShowsTheNoteBadgeAndSharesTheShowNotesDraft() {
        model.miniPlayerReviewNoteDraft = "Loved the guest"
        XCTAssertTrue(model.miniPlayerReviewHasUnsavedNote)
        XCTAssertTrue(model.canSaveMiniPlayerReviewNote)
        XCTAssertEqual(model.miniPlayerReviewBadgeText, "Note")
        XCTAssertTrue(model.saveMiniPlayerReviewNote())
        XCTAssertEqual(model.episodeNoteText(for: track.id), "Loved the guest")
        XCTAssertEqual(model.miniPlayerShowNotesDraft, "Loved the guest")
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Saved your note for this episode")
        XCTAssertFalse(model.canSaveMiniPlayerReviewNote)
        XCTAssertFalse(model.saveMiniPlayerReviewNote())
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Your note is already saved")
    }

    func testInsertingTheCurrentTimeAddsAStampAndClearingRemovesTheNote() {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 150))
        XCTAssertEqual(model.miniPlayerReviewInsertTimestampTitle, "Insert [2:30]")
        model.miniPlayerReviewNoteDraft = "Intro"
        XCTAssertTrue(model.insertCurrentTimeIntoMiniPlayerReviewNote())
        XCTAssertEqual(model.miniPlayerReviewNoteDraft, "Intro [2:30] ")
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Inserted the current time into your note")
        XCTAssertTrue(model.canClearMiniPlayerReviewNote)
        XCTAssertTrue(model.clearMiniPlayerReviewNote())
        XCTAssertEqual(model.miniPlayerReviewNoteDraft, "")
        XCTAssertFalse(model.hasEpisodeNote(for: track.id))
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Cleared your note for this episode")
        XCTAssertFalse(model.clearMiniPlayerReviewNote())
        XCTAssertEqual(model.miniPlayerReviewStatusText, "There is no note to clear")
    }

    func testClosingThePopoverSavesAnUnsavedNote() {
        model.miniPlayerReviewNoteDraft = "Draft note"
        model.commitMiniPlayerReviewNoteIfNeeded()
        XCTAssertEqual(model.episodeNoteText(for: track.id), "Draft note")
    }

    func testCopyingTheSummaryWritesShowEpisodeRatingTagsAndNote() {
        XCTAssertTrue(model.tapMiniPlayerReviewStar(5))
        XCTAssertTrue(model.addTrackTag("Commute", to: track.id))
        model.miniPlayerReviewNoteDraft = "Saved bit"
        XCTAssertTrue(model.saveMiniPlayerReviewNote())
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("miniPlayerReviewTest"))
        XCTAssertTrue(model.copyMiniPlayerReviewSummary(to: pasteboard))
        XCTAssertEqual(
            pasteboard.string(forType: .string),
            "Show: Daily Show\nEpisode: Episode 1\nRating: 5 stars\nTags: Commute\nNote:\nSaved bit"
        )
        XCTAssertEqual(model.miniPlayerReviewStatusText, "Copied the episode summary")
        XCTAssertEqual(model.miniPlayerReviewButtonHelp, "Notes, Tags and Rating, 5 stars, 1 tag, note")
    }

    func testStatusClearsWhenSwitchingTracksOrWhenTheRatingChangesElsewhere() {
        XCTAssertTrue(model.tapMiniPlayerReviewStar(3))
        XCTAssertNotNil(model.miniPlayerReviewStatusText)
        XCTAssertTrue(model.setTrackRating(1, for: track.id))
        XCTAssertNil(model.miniPlayerReviewStatusText)
        XCTAssertTrue(model.tapMiniPlayerReviewStar(4))
        XCTAssertNotNil(model.miniPlayerReviewStatusText)
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        _ = model.next()
        XCTAssertEqual(model.currentTrack?.id, other.id)
        XCTAssertNil(model.miniPlayerReviewStatusText)
        XCTAssertEqual(model.miniPlayerReviewBadgeText, "Review")
        XCTAssertEqual(model.miniPlayerReviewTagDraft, "")
    }

    func testTagDraftDoesNotFollowToTheNextEpisode() {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        model.miniPlayerReviewTagDraft = "Later"
        _ = model.next()
        XCTAssertEqual(model.currentTrack?.id, other.id)
        XCTAssertEqual(model.miniPlayerReviewTagDraft, "")
    }

    func testDismissingTheStatusHidesIt() {
        XCTAssertTrue(model.tapMiniPlayerReviewStar(3))
        model.dismissMiniPlayerReviewStatus()
        XCTAssertNil(model.miniPlayerReviewStatusText)
    }

    func testWithoutACurrentEpisodeTheReviewCannotBeEdited() {
        let empty = PlayerViewModel(library: [], controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()))
        XCTAssertNil(empty.currentTrack)
        XCTAssertFalse(empty.canEditMiniPlayerReview)
        XCTAssertEqual(empty.miniPlayerReviewBadgeText, "Review")
        XCTAssertFalse(empty.tapMiniPlayerReviewStar(3))
        XCTAssertEqual(empty.miniPlayerReviewStatusText, "Play an episode to rate it, tag it or write a note")
        XCTAssertFalse(empty.canCopyMiniPlayerReviewSummary)
    }
}
