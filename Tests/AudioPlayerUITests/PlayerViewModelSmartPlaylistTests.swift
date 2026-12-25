import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSmartPlaylistTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var commute: AudioTrack!
    private var interview: AudioTrack!
    private var song: AudioTrack!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        commute = AudioTrack(url: URL(fileURLWithPath: "/lib/commute.m4a"), title: "Morning Commute", album: "Daily Show", duration: 1200, kind: .podcast)
        interview = AudioTrack(url: URL(fileURLWithPath: "/lib/interview.m4a"), title: "Long Interview", album: "Daily Show", duration: 4200, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song Three", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: [commute, interview, song])
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [commute, interview, song]
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store)
    }

    private func draft(_ rule: SmartPlaylistRule) -> SmartPlaylistRuleDraft {
        SmartPlaylistRuleDraft(rule: rule)
    }

    func testLibraryStartsWithoutSmartPlaylists() {
        XCTAssertTrue(model.smartPlaylists.isEmpty)
        XCTAssertNil(model.selectedSmartPlaylist)
        XCTAssertFalse(model.isSmartPlaylistSelectionActive)
        XCTAssertFalse(model.selectSmartPlaylist(id: UUID()))
        XCTAssertEqual(model.trackListNavigationTitle, "All Tracks")
    }

    func testCreatingASmartPlaylistSavesItAndShowsLiveMatches() {
        let id = model.createSmartPlaylist(named: "  Commute   Mix ", matchMode: .all, rules: [draft(.kind(.podcast)), draft(.listeningStatus(.unplayed))])
        XCTAssertNotNil(id)
        XCTAssertEqual(model.smartPlaylists.map(\.name), ["Commute Mix"])
        XCTAssertEqual(store.loadSmartPlaylists().map(\.name), ["Commute Mix"])
        XCTAssertNil(model.smartPlaylistErrorText)
        let playlist = model.smartPlaylists[0]
        XCTAssertEqual(model.smartPlaylistSidebarTitle(playlist), "Commute Mix (2)")
        XCTAssertTrue(model.selectSmartPlaylist(id: playlist.id))
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Morning Commute", "Long Interview"])
        XCTAssertEqual(model.trackListNavigationTitle, "Commute Mix")
        XCTAssertEqual(model.selectedSmartPlaylistRulesText, "Podcasts and Listening status is Unplayed")
        XCTAssertTrue(model.markPlayed(trackID: interview.id))
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Morning Commute"])
        XCTAssertEqual(model.smartPlaylistSidebarTitle(playlist), "Commute Mix (1)")
    }

    func testInvalidSmartPlaylistsReportErrorsAndAreNotSaved() {
        XCTAssertNil(model.createSmartPlaylist(named: " ", matchMode: .all, rules: [draft(.unrated)]))
        XCTAssertEqual(model.smartPlaylistErrorText, "Enter a smart playlist name")
        XCTAssertNil(model.createSmartPlaylist(named: "Empty", matchMode: .all, rules: []))
        XCTAssertEqual(model.smartPlaylistErrorText, "Add at least one rule")
        XCTAssertNil(model.createSmartPlaylist(named: "Bad Tag", matchMode: .all, rules: [draft(.tag(""))]))
        XCTAssertEqual(model.smartPlaylistErrorText, "Rule 1 needs a value")
        var broken = draft(.durationMinutes(minimum: nil, maximum: 10))
        broken.minimumMinutesText = "abc"
        XCTAssertNil(model.createSmartPlaylist(named: "Bad Length", matchMode: .all, rules: [broken]))
        XCTAssertEqual(model.smartPlaylistErrorText, "Rule 1 needs a length in minutes, with the shortest no longer than the longest")
        XCTAssertNotNil(model.createSmartPlaylist(named: "Mix", matchMode: .all, rules: [draft(.unrated)]))
        XCTAssertNil(model.createSmartPlaylist(named: "MIX", matchMode: .any, rules: [draft(.unrated)]))
        XCTAssertEqual(model.smartPlaylistErrorText, "A smart playlist named MIX already exists")
        XCTAssertEqual(model.smartPlaylists.count, 1)
        XCTAssertEqual(store.loadSmartPlaylists().count, 1)
        model.clearSmartPlaylistError()
        XCTAssertNil(model.smartPlaylistErrorText)
    }

    func testDraftValidationAndPreviewCount() {
        XCTAssertEqual(model.smartPlaylistDraftProblemText(name: "", rules: [draft(.unrated)], editing: nil), "Enter a smart playlist name")
        XCTAssertFalse(model.canSaveSmartPlaylistDraft(name: "Mix", rules: [draft(.show(.contains, "  "))], editing: nil))
        XCTAssertTrue(model.canSaveSmartPlaylistDraft(name: "Mix", rules: [draft(.show(.contains, "Daily"))], editing: nil))
        XCTAssertEqual(model.smartPlaylistDraftPreviewText(name: "Mix", matchMode: .all, rules: [draft(.kind(.podcast))]), "2 tracks match now")
        XCTAssertEqual(model.smartPlaylistDraftPreviewText(name: "", matchMode: .any, rules: [draft(.kind(.music))]), "1 track matches now")
        XCTAssertEqual(model.smartPlaylistDraftPreviewText(name: "Mix", matchMode: .all, rules: [draft(.tag(""))]), "Finish the rules to preview matching tracks")
        XCTAssertNil(model.smartPlaylistDraftPreviewCount(name: "Mix", matchMode: .all, rules: []))
    }

    func testRuleDraftsRoundTripEveryRule() {
        let rules: [SmartPlaylistRule] = [
            .tag("Commute"), .withoutTag("News"), .minimumRating(3), .unrated, .listeningStatus(.played),
            .durationMinutes(minimum: 5, maximum: nil), .durationMinutes(minimum: nil, maximum: 12.5), .durationMinutes(minimum: 1, maximum: 2),
            .show(.isExactly, "Daily Show"), .title(.doesNotContain, "Trailer"), .kind(.music), .favorite(false), .hasNote(true)
        ]
        for rule in rules {
            XCTAssertEqual(SmartPlaylistRuleDraft(rule: rule).rule, rule)
        }
        var comma = SmartPlaylistRuleDraft(field: .duration)
        comma.minimumMinutesText = "1,5"
        XCTAssertEqual(comma.rule, .durationMinutes(minimum: 1.5, maximum: nil))
        XCTAssertEqual(SmartPlaylistRuleField.allCases.count, 11)
        XCTAssertTrue(SmartPlaylistRuleField.show.usesComparison)
        XCTAssertFalse(SmartPlaylistRuleField.tag.usesComparison)
        XCTAssertTrue(SmartPlaylistRuleField.title.usesText)
        XCTAssertFalse(SmartPlaylistRuleField.kind.usesText)
    }

    func testEditingASmartPlaylistChangesItsRulesAndKeepsItsIdentity() {
        let id = model.createSmartPlaylist(named: "Mix", matchMode: .all, rules: [draft(.kind(.podcast))])!
        model.selectSmartPlaylist(id: id)
        let loaded = model.smartPlaylistEditorDrafts(for: .edit(id))
        XCTAssertEqual(loaded.name, "Mix")
        XCTAssertEqual(loaded.rules.compactMap(\.rule), [.kind(.podcast)])
        XCTAssertEqual(model.smartPlaylistEditorDrafts(for: .create).rules.count, 1)
        XCTAssertEqual(SmartPlaylistEditorTarget.edit(id).editedPlaylistID, id)
        XCTAssertNil(SmartPlaylistEditorTarget.create.editedPlaylistID)
        XCTAssertTrue(model.updateSmartPlaylist(id: id, name: "Music Mix", matchMode: .any, rules: [draft(.kind(.music)), draft(.favorite(true))]))
        XCTAssertEqual(model.smartPlaylists.first?.id, id)
        XCTAssertEqual(model.trackListNavigationTitle, "Music Mix")
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song Three"])
        XCTAssertEqual(store.loadSmartPlaylists().first?.matchMode, .any)
        XCTAssertFalse(model.updateSmartPlaylist(id: id, name: "Music Mix", matchMode: .all, rules: []))
        XCTAssertEqual(model.smartPlaylistErrorText, "Add at least one rule")
        XCTAssertFalse(model.updateSmartPlaylist(id: UUID(), name: "Gone", matchMode: .all, rules: [draft(.unrated)]))
        XCTAssertEqual(model.smartPlaylistErrorText, "That smart playlist no longer exists")
        XCTAssertEqual(model.smartPlaylists.first?.name, "Music Mix")
    }

    func testSelectingSmartPlaylistsClearsPlaylistAndTagSelections() {
        let playlistID = model.createUserPlaylist(named: "Manual")!
        model.addTrackTag("Commute", to: commute.id)
        let smartID = model.createSmartPlaylist(named: "Smart", matchMode: .all, rules: [draft(.unrated)])!
        model.selectUserPlaylist(id: playlistID)
        model.selectSmartPlaylist(id: smartID)
        XCTAssertNil(model.selectedPlaylistID)
        XCTAssertEqual(model.selectedSmartPlaylistID, smartID)
        model.selectUserPlaylist(id: playlistID)
        XCTAssertNil(model.selectedSmartPlaylistID)
        model.selectSmartPlaylist(id: smartID)
        model.selectTrackTag(TrackTagLog.key("Commute"))
        XCTAssertNil(model.selectedSmartPlaylistID)
        model.selectSmartPlaylist(id: smartID)
        model.select(section: .favorites)
        XCTAssertNil(model.selectedSmartPlaylistID)
        XCTAssertEqual(model.trackListNavigationTitle, model.selectedSection.title)
    }

    func testSearchAndStatusFiltersApplyInsideASmartPlaylist() {
        let id = model.createSmartPlaylist(named: "Podcasts", matchMode: .all, rules: [draft(.kind(.podcast))])!
        model.selectSmartPlaylist(id: id)
        model.searchText = "interview"
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Long Interview"])
        model.searchText = ""
        model.markPlayed(trackID: commute.id)
        model.listeningStatusFilter = .played
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Morning Commute"])
        model.listeningStatusFilter = .all
        model.searchText = "nothing here"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "No matches")
        model.searchText = ""
        model.listeningStatusFilter = .inProgress
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "No tracks match Podcasts")
    }

    func testDuplicateMoveAndDeleteSmartPlaylists() {
        let first = model.createSmartPlaylist(named: "First", matchMode: .all, rules: [draft(.unrated)])!
        let second = model.createSmartPlaylist(named: "Second", matchMode: .any, rules: [draft(.kind(.music))])!
        XCTAssertFalse(model.canMoveSmartPlaylist(id: first, .up))
        XCTAssertTrue(model.moveSmartPlaylist(id: second, .up))
        XCTAssertEqual(model.smartPlaylists.map(\.name), ["Second", "First"])
        XCTAssertFalse(model.moveSmartPlaylist(id: second, .up))
        let copy = model.duplicateSmartPlaylist(id: second)
        XCTAssertNotNil(copy)
        XCTAssertEqual(model.smartPlaylists.map(\.name), ["Second", "Second Copy", "First"])
        XCTAssertEqual(model.selectedSmartPlaylistID, copy)
        XCTAssertEqual(model.smartPlaylists[1].matchMode, .any)
        XCTAssertNil(model.duplicateSmartPlaylist(id: UUID()))
        XCTAssertEqual(model.smartPlaylistErrorText, "That smart playlist no longer exists")
        XCTAssertTrue(model.deleteSmartPlaylist(id: copy!))
        XCTAssertNil(model.selectedSmartPlaylistID)
        XCTAssertFalse(model.deleteSmartPlaylist(id: copy!))
        XCTAssertEqual(store.loadSmartPlaylists().map(\.name), ["Second", "First"])
        XCTAssertTrue(model.canDeleteAllSmartPlaylists)
        XCTAssertTrue(model.deleteAllSmartPlaylists())
        XCTAssertTrue(model.smartPlaylists.isEmpty)
        XCTAssertFalse(model.deleteAllSmartPlaylists())
        XCTAssertTrue(store.loadSmartPlaylists().isEmpty)
    }

    func testPlayingAndQueueingSmartPlaylistTracks() {
        let id = model.createSmartPlaylist(named: "Podcasts", matchMode: .all, rules: [draft(.kind(.podcast))])!
        XCTAssertEqual(model.addSmartPlaylistToQueue(id: id), 2)
        XCTAssertEqual(model.queue.map(\.title), ["Morning Commute", "Long Interview"])
        XCTAssertEqual(model.addSmartPlaylistToQueue(id: id), 0)
        XCTAssertTrue(model.playSmartPlaylist(id: id))
        XCTAssertEqual(model.currentTrack?.id, commute.id)
        XCTAssertTrue(model.isPlaying)
        let empty = model.createSmartPlaylist(named: "Tagged", matchMode: .all, rules: [draft(.tag("Missing"))])!
        XCTAssertFalse(model.playSmartPlaylist(id: empty))
        XCTAssertEqual(model.addSmartPlaylistToQueue(id: empty), 0)
        XCTAssertFalse(model.playSmartPlaylist(id: UUID()))
    }

    func testSavingMatchesAsAPlaylistKeepsTheCurrentOrder() {
        let id = model.createSmartPlaylist(named: "Podcasts", matchMode: .all, rules: [draft(.kind(.podcast))])!
        let saved = model.saveSmartPlaylistAsPlaylist(id: id)
        XCTAssertNotNil(saved)
        XCTAssertEqual(model.userPlaylist(id: saved!)?.name, "Podcasts")
        XCTAssertEqual(model.userPlaylist(id: saved!)?.trackIDs, [commute.id, interview.id])
        XCTAssertEqual(store.loadUserPlaylists().count, 1)
        let again = model.saveSmartPlaylistAsPlaylist(id: id)
        XCTAssertEqual(model.userPlaylist(id: again!)?.name, "Podcasts 2")
        let empty = model.createSmartPlaylist(named: "Nothing", matchMode: .all, rules: [draft(.tag("Missing"))])!
        XCTAssertNil(model.saveSmartPlaylistAsPlaylist(id: empty))
        XCTAssertNil(model.saveSmartPlaylistAsPlaylist(id: UUID()))
    }

    func testSmartPlaylistsReloadFromTheStoreAndDropMissingSelections() {
        let id = model.createSmartPlaylist(named: "Podcasts", matchMode: .all, rules: [draft(.kind(.podcast))])!
        model.selectSmartPlaylist(id: id)
        let reopened = makeModel()
        XCTAssertEqual(reopened.smartPlaylists.map(\.name), ["Podcasts"])
        store.saveSmartPlaylists([])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertTrue(model.smartPlaylists.isEmpty)
        XCTAssertNil(model.selectedSmartPlaylistID)
    }

    func testRemovedTracksLeaveSmartPlaylistResults() {
        let id = model.createSmartPlaylist(named: "Podcasts", matchMode: .all, rules: [draft(.kind(.podcast))])!
        model.selectSmartPlaylist(id: id)
        XCTAssertTrue(model.removeFromLibrary(trackID: interview.id))
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Morning Commute"])
        XCTAssertEqual(model.smartPlaylists.count, 1)
    }

    func testTagChoicesIncludeARuleTagThatNoLongerExists() {
        model.addTrackTag("Commute", to: commute.id)
        XCTAssertEqual(model.smartPlaylistTagChoices(including: ""), ["Commute"])
        XCTAssertEqual(model.smartPlaylistTagChoices(including: "commute"), ["Commute"])
        XCTAssertEqual(model.smartPlaylistTagChoices(including: " Old "), ["Commute", "Old"])
    }
}
