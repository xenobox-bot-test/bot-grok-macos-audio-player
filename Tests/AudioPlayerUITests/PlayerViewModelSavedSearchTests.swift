import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSavedSearchTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var swiftTalk: AudioTrack!
    private var swiftSong: AudioTrack!
    private var longEpisode: AudioTrack!
    private var otherSong: AudioTrack!

    override func setUp() async throws {
        engine = StubAudioEngine()
        swiftTalk = AudioTrack(url: URL(fileURLWithPath: "/lib/swift-talk.mp3"), title: "Swift Talk", album: "Daily Build", duration: 600, kind: .podcast)
        swiftSong = AudioTrack(url: URL(fileURLWithPath: "/lib/swift-song.mp3"), title: "Swift Song", artist: "Band", duration: 200, kind: .music)
        longEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/long.mp3"), title: "Long Interview", album: "Daily Build", duration: 3600, kind: .podcast)
        otherSong = AudioTrack(url: URL(fileURLWithPath: "/lib/other.mp3"), title: "Other Song", artist: "Band", duration: 180, kind: .music)
        let tracks = [swiftTalk!, swiftSong!, longEpisode!, otherSong!]
        store = InMemoryLibraryStore(tracks: tracks)
        model = makeModel(tracks: tracks)
    }

    private func makeModel(tracks: [AudioTrack]) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: tracks, controller: controller, libraryStore: store)
    }

    func testSavingTheCurrentSearchStoresCriteriaAndSelectsIt() {
        XCTAssertTrue(model.savedLibrarySearches.isEmpty)
        XCTAssertFalse(model.canSaveCurrentLibrarySearch)
        XCTAssertNil(model.saveCurrentLibrarySearch(named: "Nothing"))
        XCTAssertEqual(model.savedLibrarySearchErrorText, "Type a search or choose a section or filter before saving")

        model.searchText = "swift"
        model.select(section: .podcasts)
        XCTAssertTrue(model.canSaveCurrentLibrarySearch)
        XCTAssertEqual(model.suggestedSavedLibrarySearchName, "swift")
        let id = model.saveCurrentLibrarySearch(named: "  Swift   Podcasts ")
        XCTAssertNotNil(id)
        XCTAssertEqual(model.savedLibrarySearches.map(\.name), ["Swift Podcasts"])
        XCTAssertEqual(store.loadSavedLibrarySearches().map(\.name), ["Swift Podcasts"])
        XCTAssertEqual(model.savedLibrarySearches.first?.criteria.searchText, "swift")
        XCTAssertEqual(model.savedLibrarySearches.first?.criteria.section, .podcasts)
        XCTAssertEqual(model.selectedSavedLibrarySearchID, id)
        XCTAssertEqual(model.savedLibrarySearchStatusText, "Saved search Swift Podcasts")
        XCTAssertNil(model.savedLibrarySearchErrorText)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Swift Talk"])
        XCTAssertEqual(model.trackListNavigationTitle, "Swift Podcasts")
    }

    func testSavingRejectsEmptyDuplicateAndLongNames() {
        model.searchText = "swift"
        XCTAssertNil(model.saveCurrentLibrarySearch(named: "   "))
        XCTAssertEqual(model.savedLibrarySearchErrorText, "Enter a name for this saved search")
        XCTAssertNotNil(model.saveCurrentLibrarySearch(named: "Swift"))
        XCTAssertNil(model.saveCurrentLibrarySearch(named: "SWIFT"))
        XCTAssertEqual(model.savedLibrarySearchErrorText, "A saved search named SWIFT already exists")
        XCTAssertEqual(model.savedLibrarySearchNameProblem(name: "swift"), "A saved search named swift already exists")
        XCTAssertNil(model.saveCurrentLibrarySearch(named: String(repeating: "a", count: 61)))
        XCTAssertEqual(model.savedLibrarySearchErrorText, "Saved search names can be up to 60 characters")
        XCTAssertEqual(model.savedLibrarySearches.count, 1)
        model.clearSavedLibrarySearchError()
        XCTAssertNil(model.savedLibrarySearchErrorText)
    }

    func testApplyingASavedSearchRestoresSectionSearchAndFilters() {
        model.searchText = "swift"
        model.select(section: .music)
        model.listeningStatusFilter = .unplayed
        let id = model.saveCurrentLibrarySearch(named: "Swift Music")!

        model.select(section: .allTracks)
        model.searchText = ""
        model.listeningStatusFilter = .all
        XCTAssertNil(model.selectedSavedLibrarySearchID)
        XCTAssertEqual(model.visibleTracks.count, 4)

        XCTAssertTrue(model.applySavedLibrarySearch(id: id))
        XCTAssertEqual(model.selectedSection, .music)
        XCTAssertEqual(model.searchText, "swift")
        XCTAssertEqual(model.listeningStatusFilter, .unplayed)
        XCTAssertEqual(model.selectedSavedLibrarySearchID, id)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Swift Song"])
        XCTAssertFalse(model.isSelectedSavedLibrarySearchModified)

        model.searchText = "song"
        XCTAssertTrue(model.isSelectedSavedLibrarySearchModified)
        XCTAssertEqual(model.savedLibrarySearchActionBarText, "Swift Music: Music, Search \u{201C}swift\u{201D}, Unplayed. The current search differs from what is saved")
        XCTAssertTrue(model.applySavedLibrarySearch(id: id))
        XCTAssertEqual(model.searchText, "swift")
        XCTAssertFalse(model.applySavedLibrarySearch(id: UUID()))
        XCTAssertEqual(model.savedLibrarySearchErrorText, "That saved search no longer exists")
    }

    func testSavedSearchCountsIncludeNotesTagsAndFilters() {
        model.setEpisodeNote("mentions queues", for: otherSong.id)
        model.addTrackTag("Focus", to: longEpisode.id)
        model.setTrackRating(5, for: swiftSong.id)

        let notes = SavedLibrarySearch(name: "Notes", criteria: SavedLibrarySearchCriteria(showsOnlyTracksWithNotes: true))
        let tags = SavedLibrarySearch(name: "Focus", criteria: SavedLibrarySearchCriteria(searchText: "focus"))
        let rated = SavedLibrarySearch(name: "Rated", criteria: SavedLibrarySearchCriteria(ratingFilter: .fiveStars))
        let long = SavedLibrarySearch(name: "Long", criteria: SavedLibrarySearchCriteria(section: .podcasts, durationFilter: .over45Minutes))
        let noteText = SavedLibrarySearch(name: "Queues", criteria: SavedLibrarySearchCriteria(searchText: "queues"))
        store.saveSavedLibrarySearches([notes, tags, rated, long, noteText])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertEqual(model.savedLibrarySearches.map(\.name), ["Notes", "Focus", "Rated", "Long", "Queues"])
        XCTAssertEqual(model.savedLibrarySearchTrackCount(notes), 1)
        XCTAssertEqual(model.savedLibrarySearchTracks(tags).map(\.title), ["Long Interview"])
        XCTAssertEqual(model.savedLibrarySearchTracks(rated).map(\.title), ["Swift Song"])
        XCTAssertEqual(model.savedLibrarySearchTracks(long).map(\.title), ["Long Interview"])
        XCTAssertEqual(model.savedLibrarySearchTracks(noteText).map(\.title), ["Other Song"])
        XCTAssertEqual(model.savedLibrarySearchSidebarTitle(long), "Long (1)")
    }

    func testUpdatingWithCurrentSearchReplacesCriteria() {
        model.searchText = "swift"
        let id = model.saveCurrentLibrarySearch(named: "Swift")!
        model.searchText = "song"
        model.setLibraryRatingFilter(.anyRating)
        XCTAssertTrue(model.updateSavedLibrarySearchWithCurrentCriteria(id: id))
        XCTAssertEqual(model.savedLibrarySearch(id: id)?.criteria.searchText, "song")
        XCTAssertEqual(store.loadSavedLibrarySearches().first?.criteria.searchText, "song")
        XCTAssertFalse(model.isSelectedSavedLibrarySearchModified)
        XCTAssertEqual(model.savedLibrarySearchStatusText, "Updated Swift with the current search")

        model.searchText = ""
        XCTAssertFalse(model.updateSavedLibrarySearchWithCurrentCriteria(id: id))
        XCTAssertEqual(model.savedLibrarySearchErrorText, "Type a search or choose a section or filter before saving")
        XCTAssertEqual(model.savedLibrarySearch(id: id)?.criteria.searchText, "song")
        XCTAssertFalse(model.updateSavedLibrarySearchWithCurrentCriteria(id: UUID()))
    }

    func testRenameDuplicateMoveAndDeleteSavedSearches() {
        model.searchText = "swift"
        let first = model.saveCurrentLibrarySearch(named: "First")!
        model.searchText = "song"
        let second = model.saveCurrentLibrarySearch(named: "Second")!
        model.searchText = "long"
        let third = model.saveCurrentLibrarySearch(named: "Third")!

        XCTAssertFalse(model.renameSavedLibrarySearch(id: first, to: "second"))
        XCTAssertEqual(model.savedLibrarySearchErrorText, "A saved search named second already exists")
        XCTAssertTrue(model.renameSavedLibrarySearch(id: first, to: " Primary "))
        XCTAssertEqual(model.savedLibrarySearch(id: first)?.name, "Primary")
        XCTAssertFalse(model.renameSavedLibrarySearch(id: UUID(), to: "Anything"))

        let copy = model.duplicateSavedLibrarySearch(id: second)
        XCTAssertNotNil(copy)
        XCTAssertEqual(model.savedLibrarySearches.map(\.name), ["Primary", "Second", "Second Copy", "Third"])
        XCTAssertEqual(model.savedLibrarySearch(id: copy!)?.criteria.searchText, "song")

        XCTAssertFalse(model.canMoveSavedLibrarySearch(id: first, .up))
        XCTAssertTrue(model.moveSavedLibrarySearch(id: third, .up))
        XCTAssertEqual(model.savedLibrarySearches.map(\.name), ["Primary", "Second", "Third", "Second Copy"])
        XCTAssertFalse(model.canMoveSavedLibrarySearch(id: copy!, .down))
        XCTAssertFalse(model.moveSavedLibrarySearch(id: first, .up))

        model.applySavedLibrarySearch(id: third)
        XCTAssertTrue(model.deleteSavedLibrarySearch(id: third))
        XCTAssertNil(model.selectedSavedLibrarySearchID)
        XCTAssertEqual(model.savedLibrarySearchStatusText, "Deleted saved search Third")
        XCTAssertFalse(model.deleteSavedLibrarySearch(id: third))
        XCTAssertEqual(store.loadSavedLibrarySearches().count, 3)
        XCTAssertEqual(model.deleteAllSavedLibrarySearches(), 3)
        XCTAssertTrue(model.savedLibrarySearches.isEmpty)
        XCTAssertEqual(model.deleteAllSavedLibrarySearches(), 0)
    }

    func testPlayingAndQueueingSavedSearchMatches() {
        model.searchText = "swift"
        let id = model.saveCurrentLibrarySearch(named: "Swift")!
        model.select(section: .allTracks)
        model.searchText = ""
        XCTAssertEqual(model.addSavedLibrarySearchToQueue(id: id), 2)
        XCTAssertEqual(model.controller.queue.map(\.title), ["Swift Talk", "Swift Song"])
        XCTAssertEqual(model.savedLibrarySearchStatusText, "Added 2 tracks from Swift to Up Next")

        XCTAssertTrue(model.playSavedLibrarySearch(id: id))
        XCTAssertEqual(model.currentTrack?.title, "Swift Talk")
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.selectedSavedLibrarySearchID, id)

        model.searchText = "nothing matches this"
        let empty = model.saveCurrentLibrarySearch(named: "Empty")!
        XCTAssertFalse(model.playSavedLibrarySearch(id: empty))
        XCTAssertEqual(model.savedLibrarySearchStatusText, "No tracks match Empty")
        XCTAssertEqual(model.addSavedLibrarySearchToQueue(id: empty), 0)
    }

    func testOtherSidebarSelectionsClearTheSavedSearchSelection() {
        model.searchText = "swift"
        let id = model.saveCurrentLibrarySearch(named: "Swift")!
        model.select(section: .favorites)
        XCTAssertNil(model.selectedSavedLibrarySearchID)

        model.applySavedLibrarySearch(id: id)
        let playlistID = model.createUserPlaylist(named: "List")!
        model.selectUserPlaylist(id: playlistID)
        XCTAssertNil(model.selectedSavedLibrarySearchID)

        model.applySavedLibrarySearch(id: id)
        model.addTrackTag("Focus", to: swiftTalk.id)
        XCTAssertTrue(model.selectTrackTag("focus"))
        XCTAssertNil(model.selectedSavedLibrarySearchID)

        model.applySavedLibrarySearch(id: id)
        XCTAssertTrue(model.selectPodcastInbox() || model.podcastFeedSelection == .inbox)
        XCTAssertNil(model.selectedSavedLibrarySearchID)
    }

    func testSavedSearchesSurviveReloadAndDropWhenRemovedFromStore() {
        model.searchText = "swift"
        let id = model.saveCurrentLibrarySearch(named: "Swift")!
        let reloaded = makeModel(tracks: [swiftTalk, swiftSong, longEpisode, otherSong])
        XCTAssertEqual(reloaded.savedLibrarySearches.map(\.name), ["Swift"])
        XCTAssertNil(reloaded.selectedSavedLibrarySearchID)

        store.saveSavedLibrarySearches([])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertTrue(model.savedLibrarySearches.isEmpty)
        XCTAssertNil(model.selectedSavedLibrarySearchID)
        XCTAssertNil(model.savedLibrarySearch(id: id))
    }
}
