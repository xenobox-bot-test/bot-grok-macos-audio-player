import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerListeningJournalTests: XCTestCase {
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

    func testJournalBadgeStartsEmptyAndCountsCurrentEpisodeEntries() {
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertEqual(model.miniPlayerListeningJournalBadgeText, "Journal")
        XCTAssertFalse(model.miniPlayerListeningJournalIsHighlighted)
        XCTAssertEqual(model.miniPlayerListeningJournalScope, .currentEpisode)
        XCTAssertEqual(model.miniPlayerListeningJournalEmptyText, MiniPlayerListeningJournalText.noEntries)
        model.miniPlayerListeningJournalDraft = "Opening thought"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        XCTAssertEqual(model.miniPlayerListeningJournalBadgeText, "Journal (1)")
        XCTAssertTrue(model.miniPlayerListeningJournalIsHighlighted)
    }

    func testAddingAnEntryTiesItToTheCurrentEpisodeAndMoment() {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 95))
        model.miniPlayerListeningJournalDraft = "  Key argument  "
        XCTAssertEqual(model.miniPlayerListeningJournalAddTitle, "Add at 1:35")
        XCTAssertTrue(model.canAddMiniPlayerListeningJournalEntry)
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        XCTAssertEqual(model.listeningJournal.count, 1)
        XCTAssertEqual(model.listeningJournal.first?.text, "Key argument")
        XCTAssertEqual(model.listeningJournal.first?.trackID, track.id)
        XCTAssertEqual(model.listeningJournal.first?.position, 95)
        XCTAssertEqual(model.miniPlayerListeningJournalDraft, "")
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Saved a journal entry for Episode 1 at 1:35")
        let row = model.miniPlayerListeningJournalRows.first
        XCTAssertEqual(row?.positionText, "1:35")
        XCTAssertEqual(row?.jumpTitle, "Jump to 1:35")
    }

    func testAddingAnEmptyEntryIsRejectedWithFeedback() {
        model.miniPlayerListeningJournalDraft = "   "
        XCTAssertFalse(model.canAddMiniPlayerListeningJournalEntry)
        XCTAssertFalse(model.addMiniPlayerListeningJournalEntry())
        XCTAssertTrue(model.listeningJournal.isEmpty)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, ListeningJournalError.emptyText.message)
    }

    func testScopeAndSearchFilterTheRows() {
        model.miniPlayerListeningJournalDraft = "First episode note"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Second episode note", day: model.currentDate(), trackID: other.id, position: 40))
        XCTAssertEqual(model.miniPlayerListeningJournalRows.map(\.text), ["First episode note"])
        model.miniPlayerListeningJournalScope = .allEpisodes
        XCTAssertEqual(Set(model.miniPlayerListeningJournalRows.map(\.text)), ["First episode note", "Second episode note"])
        XCTAssertEqual(model.miniPlayerListeningJournalCountText, "2 entries")
        model.miniPlayerListeningJournalSearchText = "Episode 2"
        XCTAssertEqual(model.miniPlayerListeningJournalRows.map(\.text), ["Second episode note"])
        XCTAssertEqual(model.miniPlayerListeningJournalRows.first?.episodeText, "Episode 2")
        model.miniPlayerListeningJournalSearchText = "zzz"
        XCTAssertEqual(model.miniPlayerListeningJournalEmptyText, MiniPlayerListeningJournalText.noSearchMatches)
    }

    func testJumpingMovesThePlayheadAndOpensAnotherEpisodeAtItsMoment() {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 120))
        model.miniPlayerListeningJournalDraft = "Come back here"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let mine = model.listeningJournal[0].id
        let theirs = model.addListeningJournalEntry(text: "Other moment", day: model.currentDate(), trackID: other.id, position: 40)!
        XCTAssertTrue(model.seek(to: 10))
        XCTAssertTrue(model.jumpToMiniPlayerListeningJournalEntry(id: mine))
        XCTAssertEqual(model.currentTime, 120)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Jumped to 2:00 in Episode 1")
        XCTAssertTrue(model.jumpToMiniPlayerListeningJournalEntry(id: theirs))
        XCTAssertEqual(model.currentTrack?.id, other.id)
        XCTAssertEqual(model.currentTime, 40)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Opened Episode 2 at 0:40")
    }

    func testJumpingToAMissingEntryReportsIt() {
        XCTAssertFalse(model.jumpToMiniPlayerListeningJournalEntry(id: UUID()))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.missingEntry)
        let plain = model.addListeningJournalEntry(text: "No moment", day: model.currentDate(), trackID: track.id)!
        XCTAssertFalse(model.jumpToMiniPlayerListeningJournalEntry(id: plain))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.noMoment)
    }

    func testEditingAnEntryKeepsItsMomentAndDay() {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 60))
        model.miniPlayerListeningJournalDraft = "Frist note"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let saved = model.listeningJournal[0]
        model.beginEditingMiniPlayerListeningJournalEntry(id: saved.id)
        XCTAssertTrue(model.isEditingMiniPlayerListeningJournalEntry(saved.id))
        XCTAssertEqual(model.miniPlayerListeningJournalEditDraft, "Frist note")
        model.miniPlayerListeningJournalEditDraft = "First note"
        XCTAssertTrue(model.saveMiniPlayerListeningJournalEdit())
        XCTAssertNil(model.miniPlayerListeningJournalEditingID)
        XCTAssertEqual(model.listeningJournal.first?.text, "First note")
        XCTAssertEqual(model.listeningJournal.first?.position, 60)
        XCTAssertEqual(model.listeningJournal.first?.dayKey, saved.dayKey)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Updated the journal entry")
    }

    func testCancellingAnEditAndSavingUnchangedTextLeaveTheEntryAlone() {
        model.miniPlayerListeningJournalDraft = "Keep me"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let id = model.listeningJournal[0].id
        model.beginEditingMiniPlayerListeningJournalEntry(id: id)
        model.miniPlayerListeningJournalEditDraft = "Changed"
        model.cancelEditingMiniPlayerListeningJournalEntry()
        XCTAssertNil(model.miniPlayerListeningJournalEditingID)
        XCTAssertEqual(model.listeningJournal.first?.text, "Keep me")
        model.beginEditingMiniPlayerListeningJournalEntry(id: id)
        XCTAssertTrue(model.saveMiniPlayerListeningJournalEdit())
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.editUnchanged)
    }

    func testDeletingAnEntryRemovesItAndClearsItsEdit() {
        model.miniPlayerListeningJournalDraft = "Remove me"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let id = model.listeningJournal[0].id
        model.beginEditingMiniPlayerListeningJournalEntry(id: id)
        XCTAssertTrue(model.deleteMiniPlayerListeningJournalEntry(id: id))
        XCTAssertTrue(model.listeningJournal.isEmpty)
        XCTAssertNil(model.miniPlayerListeningJournalEditingID)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Deleted the journal entry")
        XCTAssertFalse(model.deleteMiniPlayerListeningJournalEntry(id: id))
        model.dismissMiniPlayerListeningJournalStatus()
        XCTAssertNil(model.miniPlayerListeningJournalStatusText)
    }
}
