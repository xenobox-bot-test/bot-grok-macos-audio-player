import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerShowNotesTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var other: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 3600, kind: .podcast)
        other = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Other", duration: 3600, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, other], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track, other], controller: controller)
    }

    private func play(at time: TimeInterval) {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: time))
    }

    func testShowNotesButtonStartsAsNotesWithoutATrack() {
        XCTAssertEqual(model.miniPlayerShowNotesBadgeText, "Notes")
        XCTAssertFalse(model.miniPlayerShowNotesIsHighlighted)
        XCTAssertNil(model.miniPlayerShowNotesStatusText)
        XCTAssertEqual(model.miniPlayerShowNotesEmptyText, "Play a track to read or write its show notes")
        XCTAssertFalse(model.canEditMiniPlayerShowNotes)
    }

    func testSavingShowNotesFromTheMiniPlayerStoresThemForTheEpisode() {
        play(at: 0)
        XCTAssertEqual(model.miniPlayerShowNotesEmptyText, "No show notes for this episode yet")
        model.miniPlayerShowNotesDraft = "00:30 Intro\n12:34 Guest intro"
        XCTAssertTrue(model.miniPlayerShowNotesHasUnsavedChanges)
        XCTAssertTrue(model.canSaveMiniPlayerShowNotes)
        XCTAssertTrue(model.saveMiniPlayerShowNotes())
        XCTAssertEqual(model.episodeNoteText(for: track.id), "00:30 Intro\n12:34 Guest intro")
        XCTAssertEqual(model.miniPlayerShowNotesStatusText, "Saved show notes for this episode")
        XCTAssertEqual(model.miniPlayerShowNotesBadgeText, "2")
        XCTAssertTrue(model.miniPlayerShowNotesIsHighlighted)
        XCTAssertFalse(model.canSaveMiniPlayerShowNotes)
    }

    func testSavedShowNotesWithoutTimestampsKeepTheNotesBadge() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "Great episode"
        XCTAssertTrue(model.saveMiniPlayerShowNotes())
        XCTAssertEqual(model.miniPlayerShowNotesBadgeText, "Notes")
        XCTAssertTrue(model.miniPlayerShowNotesIsHighlighted)
        XCTAssertEqual(model.miniPlayerShowNotesTimestampCountText, "No timestamps in these show notes")
    }

    func testSavingUnchangedShowNotesExplainsTheyAreAlreadySaved() {
        play(at: 0)
        XCTAssertFalse(model.saveMiniPlayerShowNotes())
        XCTAssertEqual(model.miniPlayerShowNotesStatusText, "Show notes are already saved")
    }

    func testShowNotesSavedInTheEpisodeNoteEditorAppearInTheMiniPlayer() {
        play(at: 0)
        XCTAssertTrue(model.setEpisodeNote("[05:00] Chapter talk", for: track.id))
        XCTAssertEqual(model.miniPlayerShowNotesDraft, "[05:00] Chapter talk")
        XCTAssertEqual(model.miniPlayerShowNotesBadgeText, "1")
    }

    func testSavingFromTheMiniPlayerUpdatesAnOpenEpisodeNoteEditor() {
        play(at: 0)
        XCTAssertTrue(model.presentEpisodeNoteEditor(for: track.id))
        model.miniPlayerShowNotesDraft = "From mini player"
        XCTAssertTrue(model.saveMiniPlayerShowNotes())
        XCTAssertEqual(model.episodeNoteDraft, "From mini player")
    }

    func testInsertingTheCurrentTimeAddsABracketedStampToTheDraft() {
        play(at: 754)
        model.miniPlayerShowNotesDraft = "Guest intro"
        XCTAssertEqual(model.miniPlayerShowNotesInsertTimestampTitle, "Insert 12:34")
        XCTAssertTrue(model.insertCurrentTimeIntoMiniPlayerShowNotes())
        XCTAssertEqual(model.miniPlayerShowNotesDraft, "Guest intro [12:34] ")
        XCTAssertEqual(model.miniPlayerShowNotesStatusText, "Added the current time to the show notes")
        XCTAssertTrue(model.miniPlayerShowNotesHasUnsavedChanges)
    }

    func testJumpingToAShowNoteTimestampSeeksAndStartsPlayback() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "00:30 Intro\n12:34 Guest intro"
        engine.isPlaying = false
        let guest = model.miniPlayerShowNotesTimestamps[1]
        XCTAssertTrue(model.jumpToMiniPlayerShowNoteTimestamp(guest))
        XCTAssertEqual(model.currentTime, 754, accuracy: 0.001)
        XCTAssertTrue(engine.isPlaying)
        XCTAssertEqual(model.miniPlayerShowNotesStatusText, "Jumped to 12:34 Guest intro")
    }

    func testJumpingPastTheEndStopsAtTheTrackDuration() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "2:00:00 Bonus"
        XCTAssertTrue(model.jumpToMiniPlayerShowNoteTimestamp(model.miniPlayerShowNotesTimestamps[0]))
        XCTAssertEqual(model.currentTime, 3600, accuracy: 0.001)
    }

    func testSectionsHighlightTheOnePlayingNow() {
        play(at: 800)
        model.miniPlayerShowNotesDraft = "About\n00:30 Intro\n12:34 Guest intro\n45:00 Wrap up"
        let sections = model.miniPlayerShowNotesSections
        XCTAssertEqual(sections.count, 4)
        XCTAssertEqual(sections.firstIndex(where: \.isCurrent), 2)
        model.miniPlayerShowNotesCurrentSectionOnly = true
        XCTAssertEqual(model.miniPlayerShowNotesSections.map(\.start), [754])
    }

    func testFilterNarrowsTheShownSections() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "00:30 Intro\n12:34 Guest intro"
        model.miniPlayerShowNotesFilter = "guest"
        XCTAssertEqual(model.miniPlayerShowNotesSections.map(\.start), [754])
        model.miniPlayerShowNotesFilter = "zzz"
        XCTAssertEqual(model.miniPlayerShowNotesEmptyText, "No show notes match this filter")
    }

    func testSectionJumpTargetIsTheTimestampThatStartsTheSection() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "About\n12:34 Guest intro"
        let sections = model.miniPlayerShowNotesAllSections
        XCTAssertNil(model.miniPlayerShowNoteSectionJumpTarget(sections[0]))
        XCTAssertEqual(model.miniPlayerShowNoteSectionJumpTarget(sections[1])?.time, 754)
    }

    func testClearingShowNotesRemovesTheSavedNote() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "Notes"
        XCTAssertTrue(model.saveMiniPlayerShowNotes())
        XCTAssertTrue(model.canClearMiniPlayerShowNotes)
        XCTAssertTrue(model.clearMiniPlayerShowNotes())
        XCTAssertFalse(model.hasEpisodeNote(for: track.id))
        XCTAssertEqual(model.miniPlayerShowNotesDraft, "")
        XCTAssertEqual(model.miniPlayerShowNotesStatusText, "Cleared show notes for this episode")
        XCTAssertFalse(model.clearMiniPlayerShowNotes())
        XCTAssertEqual(model.miniPlayerShowNotesStatusText, "There are no show notes to clear")
    }

    func testShowNotesStatusDisappearsAfterSwitchingToAnotherTrack() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "12:34 Guest intro"
        XCTAssertTrue(model.saveMiniPlayerShowNotes())
        XCTAssertNotNil(model.miniPlayerShowNotesStatusText)
        _ = model.next()
        XCTAssertEqual(model.currentTrack?.id, other.id)
        XCTAssertNil(model.miniPlayerShowNotesStatusText)
        XCTAssertEqual(model.miniPlayerShowNotesDraft, "")
        XCTAssertEqual(model.miniPlayerShowNotesBadgeText, "Notes")
    }

    func testUnsavedShowNotesAreSavedToTheirOwnTrackWhenSwitchingTracks() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "Draft for episode"
        _ = model.next()
        XCTAssertEqual(model.currentTrack?.id, other.id)
        model.miniPlayerShowNotesDraft = "Draft for other"
        XCTAssertEqual(model.episodeNoteText(for: track.id), "Draft for episode")
        XCTAssertTrue(model.saveMiniPlayerShowNotes())
        XCTAssertEqual(model.episodeNoteText(for: other.id), "Draft for other")
        XCTAssertEqual(model.episodeNoteText(for: track.id), "Draft for episode")
    }

    func testDismissingTheShowNotesStatusHidesIt() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "Notes"
        XCTAssertTrue(model.saveMiniPlayerShowNotes())
        model.dismissMiniPlayerShowNotesStatus()
        XCTAssertNil(model.miniPlayerShowNotesStatusText)
    }

    func testShowNotesStatusHidesWhenTheNoteChangesElsewhere() {
        play(at: 0)
        model.miniPlayerShowNotesDraft = "Notes"
        XCTAssertTrue(model.saveMiniPlayerShowNotes())
        XCTAssertTrue(model.setEpisodeNote("Changed elsewhere", for: track.id))
        XCTAssertNil(model.miniPlayerShowNotesStatusText)
    }
}
