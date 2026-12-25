import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class EpisodeNoteStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }

}

@MainActor
final class PlayerViewModelEpisodeNoteTests: XCTestCase {
    private var engine: EpisodeNoteStubEngine!
    private var store: InMemoryLibraryStore!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var songThree: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = EpisodeNoteStubEngine()
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode One", album: "Daily Show", duration: 600, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode Two", album: "Daily Show", duration: 300, kind: .podcast)
        songThree = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Song Three", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: allTracks)
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [episodeOne, episodeTwo, songThree]
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: allTracks), engine: engine)
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store)
    }

    func testSavingNoteFromEditorShowsBadgeAndPersistsIt() {
        XCTAssertTrue(model.presentEpisodeNoteEditor(for: episodeOne.id))
        XCTAssertEqual(model.episodeNoteEditorTitle, "Note for Episode One")
        model.episodeNoteDraft = "Great point about sleep\nsecond line"
        XCTAssertTrue(model.commitEpisodeNoteDraft())
        XCTAssertTrue(model.hasEpisodeNote(for: episodeOne.id))
        XCTAssertFalse(model.hasEpisodeNote(for: episodeTwo.id))
        XCTAssertEqual(model.episodeNoteBadgeHelp(for: episodeOne.id), "Note: Great point about sleep")
        XCTAssertEqual(store.loadEpisodeNotes().map(\.trackID), [episodeOne.id])
        XCTAssertEqual(model.episodeNoteTrackCount, 1)
        XCTAssertEqual(model.episodeNotesFilterTitle, "With Notes (1)")
    }

    func testDismissingEditorSavesDraftAndClearsEditorState() {
        model.presentEpisodeNoteEditor(for: episodeTwo.id)
        model.episodeNoteDraft = "saved on close"
        model.dismissEpisodeNoteEditor()
        XCTAssertNil(model.episodeNoteEditorTrackID)
        XCTAssertEqual(model.episodeNoteText(for: episodeTwo.id), "saved on close")

        model.presentEpisodeNoteEditor(for: episodeTwo.id)
        XCTAssertEqual(model.episodeNoteDraft, "saved on close")
    }

    func testOpeningEditorForUnknownTrackIsRejected() {
        XCTAssertFalse(model.presentEpisodeNoteEditor(for: UUID()))
        XCTAssertNil(model.episodeNoteEditorTrackID)
        XCTAssertFalse(model.setEpisodeNote("ghost", for: UUID()))
    }

    func testBlankDraftRemovesStoredNote() {
        model.setEpisodeNote("temporary", for: songThree.id)
        model.presentEpisodeNoteEditor(for: songThree.id)
        model.episodeNoteDraft = "   \n "
        model.dismissEpisodeNoteEditor()
        XCTAssertFalse(model.hasEpisodeNote(for: songThree.id))
        XCTAssertEqual(store.loadEpisodeNotes(), [])
    }

    func testInsertTimestampUsesCurrentPlaybackTimeOfTheEditedTrack() {
        XCTAssertTrue(model.playFromLibrary(trackID: episodeOne.id))
        engine.currentTime = 754
        model.presentEpisodeNoteEditor(for: episodeOne.id)
        model.episodeNoteDraft = "quote"
        XCTAssertEqual(model.episodeNoteTimestampButtonTitle, "Insert Timestamp 12:34")
        XCTAssertTrue(model.insertTimestampIntoEpisodeNoteDraft())
        XCTAssertEqual(model.episodeNoteDraft, "quote [12:34] ")
        XCTAssertEqual(store.loadEpisodeNotes().first?.text, "quote [12:34]")
    }

    func testInsertTimestampForTrackThatIsNotPlayingUsesZeroWithoutResumePosition() {
        XCTAssertTrue(model.playFromLibrary(trackID: episodeOne.id))
        engine.currentTime = 100
        model.presentEpisodeNoteEditor(for: episodeTwo.id)
        XCTAssertEqual(model.episodeNoteTimestampSource, 0)
        model.insertTimestampIntoEpisodeNoteDraft()
        XCTAssertEqual(model.episodeNoteDraft, "[0:00] ")
    }

    func testTimestampButtonsListStampsInDraft() {
        model.presentEpisodeNoteEditor(for: episodeOne.id)
        model.episodeNoteDraft = "[0:30] intro [2:00] guest [0:30]"
        XCTAssertEqual(model.episodeNoteDraftTimestamps, [30, 120])
        XCTAssertEqual(model.episodeNoteTimestampLabel(120), "2:00")
    }

    func testPlayingTimestampLoadsTheNotedTrackAndSeeksThere() {
        model.presentEpisodeNoteEditor(for: episodeTwo.id)
        model.episodeNoteDraft = "see [1:30]"
        XCTAssertTrue(model.playEpisodeNoteTimestamp(90))
        XCTAssertEqual(model.currentTrack?.id, episodeTwo.id)
        XCTAssertEqual(engine.currentTime, 90, accuracy: 0.001)
        XCTAssertTrue(engine.isPlaying)
        XCTAssertEqual(model.episodeNoteText(for: episodeTwo.id), "see [1:30]")
    }

    func testPlayingTimestampBeyondDurationStopsAtTrackEnd() {
        model.presentEpisodeNoteEditor(for: songThree.id)
        XCTAssertTrue(model.playEpisodeNoteTimestamp(5000))
        XCTAssertEqual(engine.currentTime, 600, accuracy: 0.001)
    }

    func testCopyNotePutsTitleAndNoteOnPasteboard() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("episode-note-copy-\(UUID().uuidString)"))
        model.presentEpisodeNoteEditor(for: episodeOne.id)
        XCTAssertFalse(model.canCopyEpisodeNoteDraft)
        XCTAssertFalse(model.copyEpisodeNoteDraft(to: pasteboard))
        model.episodeNoteDraft = "line one\nline two"
        XCTAssertTrue(model.copyEpisodeNoteDraft(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "Episode One\nline one\nline two")
        XCTAssertEqual(model.episodeNoteCopyStatus, "Copied note")
    }

    func testDeleteNoteClearsDraftStoredNoteAndBadge() {
        model.setEpisodeNote("delete me", for: episodeOne.id)
        model.presentEpisodeNoteEditor(for: episodeOne.id)
        XCTAssertTrue(model.canDeleteEpisodeNoteDraft)
        XCTAssertTrue(model.deleteEpisodeNoteDraft())
        XCTAssertEqual(model.episodeNoteDraft, "")
        XCTAssertFalse(model.hasEpisodeNote(for: episodeOne.id))
        XCTAssertFalse(model.canDeleteEpisodeNoteDraft)
        XCTAssertEqual(store.loadEpisodeNotes(), [])
    }

    func testDeleteNoteFromTrackMenuRemovesOnlyThatNote() {
        model.setEpisodeNote("one", for: episodeOne.id)
        model.setEpisodeNote("two", for: episodeTwo.id)
        XCTAssertTrue(model.deleteEpisodeNote(for: episodeOne.id))
        XCTAssertFalse(model.deleteEpisodeNote(for: episodeOne.id))
        XCTAssertEqual(model.episodeNotes.map(\.trackID), [episodeTwo.id])
        XCTAssertEqual(store.loadEpisodeNotes().map(\.trackID), [episodeTwo.id])
    }

    func testSearchFindsTracksByNoteTextAsWellAsTitle() {
        model.setEpisodeNote("Interview with the astronomer", for: songThree.id)
        model.searchText = "astronomer"
        XCTAssertEqual(model.visibleTracks.map(\.id), [songThree.id])
        model.searchText = "Episode"
        XCTAssertEqual(model.visibleTracks.map(\.id), [episodeOne.id, episodeTwo.id])
        model.searchText = "nothing here"
        XCTAssertEqual(model.visibleTracks, [])
    }

    func testWithNotesFilterShowsOnlyNotedTracksAndCombinesWithSearch() {
        model.setEpisodeNote("alpha", for: episodeOne.id)
        model.setEpisodeNote("beta", for: songThree.id)
        model.showsOnlyTracksWithNotes = true
        XCTAssertEqual(model.visibleTracks.map(\.id), [episodeOne.id, songThree.id])
        model.searchText = "beta"
        XCTAssertEqual(model.visibleTracks.map(\.id), [songThree.id])
        model.searchText = ""
        model.deleteEpisodeNote(for: episodeOne.id)
        model.deleteEpisodeNote(for: songThree.id)
        XCTAssertEqual(model.visibleTracks, [])
        XCTAssertEqual(model.emptyTrackListText, "No tracks with notes")
    }

    func testNotesAreRestoredWhenTheModelIsCreatedFromTheStore() {
        model.setEpisodeNote("persisted", for: episodeTwo.id)
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.episodeNoteText(for: episodeTwo.id), "persisted")
    }

    func testRemovingTrackFromLibraryDropsItsNote() {
        model.setEpisodeNote("gone soon", for: songThree.id)
        model.setEpisodeNote("stays", for: episodeOne.id)
        XCTAssertTrue(model.removeFromLibrary(trackID: songThree.id))
        XCTAssertTrue(model.hasEpisodeNote(for: songThree.id))
        XCTAssertTrue(model.removeFromQueue(trackID: songThree.id))
        XCTAssertFalse(model.hasEpisodeNote(for: songThree.id))
        XCTAssertEqual(store.loadEpisodeNotes().map(\.trackID), [episodeOne.id])
    }

    func testCharacterCountTextUsesSingularForOneCharacter() {
        model.presentEpisodeNoteEditor(for: episodeOne.id)
        XCTAssertEqual(model.episodeNoteDraftCharacterCountText, "0 characters")
        model.episodeNoteDraft = "a"
        XCTAssertEqual(model.episodeNoteDraftCharacterCountText, "1 character")
    }

    func testCurrentTrackToolbarActionOpensEditorForCurrentTrack() {
        XCTAssertFalse(model.canOpenEpisodeNoteForCurrentTrack)
        XCTAssertFalse(model.presentEpisodeNoteEditorForCurrentTrack())
        XCTAssertTrue(model.playFromLibrary(trackID: episodeTwo.id))
        XCTAssertTrue(model.canOpenEpisodeNoteForCurrentTrack)
        XCTAssertTrue(model.presentEpisodeNoteEditorForCurrentTrack())
        XCTAssertEqual(model.episodeNoteEditorTrackID, episodeTwo.id)
    }
}
