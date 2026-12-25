import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelCustomTrackNameTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var song: AudioTrack!
    private var clock = Date(timeIntervalSince1970: 100)

    override func setUp() async throws {
        engine = StubAudioEngine()
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Build", duration: 300, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Build", duration: 300, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: [episodeOne!, episodeTwo!, song!])
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: [episodeOne, episodeTwo, song], controller: controller, libraryStore: store)
        model.currentDate = { [unowned self] in self.clock }
        return model
    }

    func testRenamingATrackChangesTheShownTitleAndArtistAndSaves() {
        XCTAssertFalse(model.presentCustomTrackNameEditor(for: UUID()))
        XCTAssertEqual(model.customTrackNameErrorText, "That track is no longer in the library")
        XCTAssertTrue(model.presentCustomTrackNameEditor(for: song.id))
        XCTAssertEqual(model.customTrackNameTitleDraft, "Song")
        XCTAssertEqual(model.customTrackNameArtistDraft, "Band")
        XCTAssertEqual(model.customTrackNameEditorOriginalText, "Original: Song, Band")
        XCTAssertEqual(model.customTrackNameMenuTitle(for: song.id), "Rename…")

        model.customTrackNameTitleDraft = "  My   Song "
        model.customTrackNameArtistDraft = "Me"
        XCTAssertTrue(model.saveCustomTrackNameDraft())
        XCTAssertNil(model.customTrackNameEditorTrackID)
        XCTAssertEqual(model.displayTitle(for: song), "My Song")
        XCTAssertEqual(model.displayArtist(for: song), "Me")
        XCTAssertEqual(model.displayTitle(forTrackID: song.id), "My Song")
        XCTAssertEqual(song.title, "Song")
        XCTAssertEqual(store.loadCustomTrackNames().first?.renamedAt, clock)
        XCTAssertEqual(model.customTrackNameStatusText, "Renamed Song to My Song")
        XCTAssertEqual(model.customTrackNameMenuTitle(for: song.id), "Edit Custom Name…")
        XCTAssertEqual(model.customTrackNameBadgeText(for: song.id), "Renamed")
        XCTAssertNil(model.customTrackNameBadgeText(for: episodeOne.id))
        XCTAssertEqual(model.customTrackNameHelp(for: song.id), "Renamed, original title Song, original artist Band")
        XCTAssertEqual(model.renamedTracksSidebarTitle, "Renamed Tracks (1)")

        XCTAssertFalse(model.saveCustomTrackName(for: song.id, title: "My Song", artist: "Me"))
        XCTAssertEqual(model.customTrackNameErrorText, "The custom name is already set to that")
        XCTAssertFalse(model.saveCustomTrackName(for: UUID(), title: "X", artist: ""))
        XCTAssertEqual(model.customTrackNameErrorText, "That track is no longer in the library")
    }

    func testValidationRejectsLongNamesAndUnchangedOriginals() {
        XCTAssertFalse(model.saveCustomTrackName(for: episodeOne.id, title: "Episode One", artist: ""))
        XCTAssertEqual(model.customTrackNameErrorText, "The custom name is already set to that")
        XCTAssertTrue(model.customTrackNames.isEmpty)
        XCTAssertFalse(model.saveCustomTrackName(for: episodeOne.id, title: String(repeating: "x", count: 201), artist: ""))
        XCTAssertEqual(model.customTrackNameErrorText, "Custom titles can be up to 200 characters")
        model.presentCustomTrackNameEditor(for: episodeOne.id)
        model.customTrackNameArtistDraft = String(repeating: "y", count: 121)
        XCTAssertEqual(model.customTrackNameDraftProblem, "Custom artists can be up to 120 characters")
        XCTAssertFalse(model.saveCustomTrackNameDraft())
        XCTAssertEqual(model.customTrackNameEditorTrackID, episodeOne.id)
        model.dismissCustomTrackNameEditor()
        XCTAssertNil(model.customTrackNameEditorTrackID)
        XCTAssertNil(model.customTrackNameDraftProblem)
    }

    func testRestoringOriginalNames() {
        XCTAssertFalse(model.resetCustomTrackName(for: song.id))
        XCTAssertEqual(model.customTrackNameErrorText, "That track uses its original name")
        model.saveCustomTrackName(for: song.id, title: "Tune", artist: "")
        model.saveCustomTrackName(for: episodeOne.id, title: "", artist: "Host")
        XCTAssertEqual(model.displayTitle(for: song), "Tune")
        XCTAssertEqual(model.displayArtist(for: episodeOne), "Host")
        XCTAssertEqual(model.displayTitle(for: episodeOne), "Episode One")
        XCTAssertTrue(model.canResetCustomTrackName(for: song.id))
        XCTAssertTrue(model.resetCustomTrackName(for: song.id))
        XCTAssertEqual(model.displayTitle(for: song), "Song")
        XCTAssertEqual(model.customTrackNameStatusText, "Restored the original name of Song")

        model.saveCustomTrackName(for: song.id, title: "Tune", artist: "")
        XCTAssertTrue(model.saveCustomTrackName(for: song.id, title: "Song", artist: "Band"))
        XCTAssertFalse(model.hasCustomTrackName(for: song.id))
        XCTAssertEqual(model.customTrackNameStatusText, "Restored the original name of Song")

        model.selectRenamedTracks()
        XCTAssertEqual(model.resetVisibleCustomTrackNames(), 1)
        XCTAssertEqual(model.customTrackNameStatusText, "Restored 1 original name")
        model.saveCustomTrackName(for: song.id, title: "Tune", artist: "")
        model.saveCustomTrackName(for: episodeTwo.id, title: "Second", artist: "")
        XCTAssertTrue(model.canResetAllCustomTrackNames)
        XCTAssertEqual(model.resetAllCustomTrackNames(), 2)
        XCTAssertEqual(model.customTrackNameStatusText, "Restored 2 original names")
        XCTAssertEqual(model.resetAllCustomTrackNames(), 0)
        XCTAssertTrue(store.loadCustomTrackNames().isEmpty)
        model.clearCustomTrackNameStatus()
        XCTAssertNil(model.customTrackNameStatusText)
    }

    func testSearchAndTitleSortUseCustomNames() {
        model.saveCustomTrackName(for: song.id, title: "Alpha Tune", artist: "")
        model.searchText = "alpha"
        XCTAssertEqual(model.visibleTracks.map(\.id), [song.id])
        model.searchText = ""
        model.setLibrarySortOrder(.titleAscending)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Alpha Tune", "Episode One", "Episode Two"].map { $0 == "Alpha Tune" ? "Song" : $0 })
        model.setLibrarySortOrder(.titleDescending)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode Two", "Episode One", "Song"])

        model.addToListenLater(song.id)
        model.selectListenLater()
        model.searchText = "alpha"
        XCTAssertEqual(model.visibleTracks.map(\.id), [song.id])
    }

    func testRenamedTracksListSortsAndFilters() {
        model.saveCustomTrackName(for: song.id, title: "Zeta", artist: "")
        clock = Date(timeIntervalSince1970: 200)
        model.saveCustomTrackName(for: episodeTwo.id, title: "Alpha", artist: "")
        model.selectRenamedTracks()
        XCTAssertTrue(model.isRenamedTracksSelected)
        XCTAssertEqual(model.trackListNavigationTitle, "Renamed Tracks")
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode Two", "Song"])
        XCTAssertEqual(model.renamedTracksSummaryText, "2 renamed tracks")
        model.setCustomTrackNameSortOrder(.customTitle)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode Two", "Song"])
        model.setCustomTrackNameSortOrder(.originalTitle)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode Two", "Song"])
        model.searchText = "zeta"
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song"])
        XCTAssertEqual(model.renamedTracksSummaryText, "1 of 2 renamed tracks")
        XCTAssertEqual(model.customTrackNameDetailText(for: song.id), "was Song")
        XCTAssertNil(model.customTrackNameDetailText(for: episodeOne.id))
        model.searchText = "nothing"
        XCTAssertEqual(model.emptyTrackListText, "No renamed tracks match the current search or filters")
        model.searchText = ""
        model.resetAllCustomTrackNames()
        XCTAssertEqual(model.emptyTrackListText, "No renamed tracks. Use Rename in a track menu to give a track your own title or artist")
    }

    func testPlayerBarShowsCustomNames() {
        XCTAssertEqual(model.currentTrackDisplayTitle, "Nothing playing")
        model.playFromLibrary(trackID: song.id)
        XCTAssertEqual(model.currentTrackDisplayTitle, "Song")
        XCTAssertEqual(model.currentTrackDisplayArtist, "Band")
        model.saveCustomTrackName(for: song.id, title: "Tune", artist: "Me")
        XCTAssertEqual(model.currentTrackDisplayTitle, "Tune")
        XCTAssertEqual(model.currentTrackDisplayArtist, "Me")
    }

    func testRenamedSelectionIsClearedByOtherSidebarSelections() {
        model.selectRenamedTracks()
        model.selectListenLater()
        XCTAssertFalse(model.isRenamedTracksSelected)
        model.selectRenamedTracks()
        model.selectHiddenTracks()
        XCTAssertFalse(model.isRenamedTracksSelected)
        model.selectRenamedTracks()
        model.selectAudioClipLibrary()
        XCTAssertFalse(model.isRenamedTracksSelected)
        model.selectRenamedTracks()
        XCTAssertTrue(model.selectPodcastInbox())
        XCTAssertFalse(model.isRenamedTracksSelected)
        model.selectRenamedTracks()
        model.select(section: .allTracks)
        XCTAssertFalse(model.isRenamedTracksSelected)
        model.selectListenLater()
        model.selectRenamedTracks()
        XCTAssertFalse(model.isListenLaterSelected)
    }

    func testCustomNamesReloadAndDropWhenTrackLeavesTheLibrary() {
        model.saveCustomTrackName(for: song.id, title: "Tune", artist: "")
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.displayTitle(for: song), "Tune")
        model.presentCustomTrackNameEditor(for: song.id)
        XCTAssertTrue(model.removeFromLibrary(trackID: song.id))
        XCTAssertTrue(model.customTrackNames.isEmpty)
        XCTAssertTrue(store.loadCustomTrackNames().isEmpty)
        XCTAssertNil(model.customTrackNameEditorTrackID)
    }
}
