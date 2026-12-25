import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTrackTagTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var song: AudioTrack!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode One", album: "Daily Show", duration: 600, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode Two", album: "Daily Show", duration: 300, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Song Three", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: [episodeOne, episodeTwo, song])
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [episodeOne, episodeTwo, song]
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store)
    }

    func testTracksStartWithoutTags() {
        XCTAssertTrue(model.trackTags(for: episodeOne.id).isEmpty)
        XCTAssertNil(model.trackTagBadgeText(for: episodeOne.id))
        XCTAssertFalse(model.hasAnyTrackTags)
        XCTAssertNil(model.selectedTrackTagKey)
        XCTAssertEqual(model.trackListNavigationTitle, "All Tracks")
    }

    func testAddingATagShowsABadgeAndSavesIt() {
        XCTAssertTrue(model.addTrackTag("  Commute ", to: episodeOne.id))
        XCTAssertEqual(model.trackTags(for: episodeOne.id), ["Commute"])
        XCTAssertEqual(model.trackTagBadgeText(for: episodeOne.id), "#Commute")
        XCTAssertEqual(model.trackTagHelp(for: episodeOne.id), "Tags: Commute")
        XCTAssertTrue(model.isTrackTagged("commute", trackID: episodeOne.id))
        XCTAssertEqual(model.trackTagToggleTitle("Commute", trackID: episodeOne.id), "Remove Commute")
        XCTAssertEqual(model.trackTagToggleTitle("Commute", trackID: song.id), "Add Commute")
        XCTAssertEqual(store.loadTrackTags(), [TrackTagAssignment(trackID: episodeOne.id, name: "Commute")])
        XCTAssertEqual(model.trackTagSummaries.map(\.sidebarTitle), ["Commute (1)"])
    }

    func testInvalidDuplicateAndUnknownTrackTagsReportErrors() {
        XCTAssertFalse(model.addTrackTag("   ", to: episodeOne.id))
        XCTAssertEqual(model.trackTagErrorText, "Enter a tag name")
        XCTAssertFalse(model.addTrackTag(String(repeating: "x", count: 33), to: episodeOne.id))
        XCTAssertEqual(model.trackTagErrorText, "Tag names can be up to 32 characters")
        XCTAssertFalse(model.addTrackTag("Commute", to: UUID()))
        XCTAssertEqual(model.trackTagErrorText, "That track is no longer in the library")
        XCTAssertTrue(model.addTrackTag("Commute", to: episodeOne.id))
        XCTAssertNil(model.trackTagErrorText)
        XCTAssertFalse(model.addTrackTag("COMMUTE", to: episodeOne.id))
        XCTAssertEqual(model.trackTagErrorText, "This track already has COMMUTE")
        XCTAssertEqual(store.loadTrackTags().count, 1)
    }

    func testATrackCannotHaveMoreThanTwelveTags() {
        for index in 1...TrackTagLog.maximumTagsPerTrack {
            XCTAssertTrue(model.addTrackTag("Tag \(index)", to: song.id))
        }
        XCTAssertFalse(model.addTrackTag("Overflow", to: song.id))
        XCTAssertEqual(model.trackTagErrorText, "A track can have up to 12 tags")
        XCTAssertEqual(model.trackTags(for: song.id).count, TrackTagLog.maximumTagsPerTrack)
    }

    func testTogglingAndRemovingTags() {
        XCTAssertTrue(model.toggleTrackTag("Interview", for: episodeTwo.id))
        XCTAssertTrue(model.isTrackTagged("Interview", trackID: episodeTwo.id))
        XCTAssertTrue(model.toggleTrackTag("interview", for: episodeTwo.id))
        XCTAssertFalse(model.isTrackTagged("Interview", trackID: episodeTwo.id))
        XCTAssertFalse(model.removeTrackTag("Interview", from: episodeTwo.id))
        model.addTrackTag("A", to: song.id)
        model.addTrackTag("B", to: song.id)
        XCTAssertTrue(model.canRemoveAllTrackTags(from: song.id))
        XCTAssertTrue(model.removeAllTrackTags(from: song.id))
        XCTAssertFalse(model.removeAllTrackTags(from: song.id))
        XCTAssertTrue(store.loadTrackTags().isEmpty)
    }

    func testTagEditorAddsDraftsAndListsOtherTagsAsSuggestions() {
        model.addTrackTag("Commute", to: episodeTwo.id)
        XCTAssertFalse(model.presentTrackTagEditor(for: UUID()))
        XCTAssertTrue(model.presentTrackTagEditor(for: episodeOne.id))
        XCTAssertEqual(model.trackTagEditorTitle, "Tags for Episode One")
        XCTAssertTrue(model.trackTagEditorTags.isEmpty)
        XCTAssertEqual(model.trackTagEditorSuggestions.map(\.name), ["Commute"])
        model.trackTagDraft = "commute"
        XCTAssertTrue(model.canAddTrackTagDraft)
        XCTAssertNil(model.trackTagDraftProblemText)
        model.trackTagDraft = "Travel"
        XCTAssertTrue(model.canAddTrackTagDraft)
        XCTAssertTrue(model.addTrackTagDraft())
        XCTAssertEqual(model.trackTagDraft, "")
        XCTAssertEqual(model.trackTagEditorTags, ["Travel"])
        model.trackTagDraft = "travel"
        XCTAssertEqual(model.trackTagDraftProblemText, "This track already has travel")
        model.trackTagDraft = String(repeating: "y", count: 40)
        XCTAssertEqual(model.trackTagDraftProblemText, "Tag names can be up to 32 characters")
        XCTAssertTrue(model.canRemoveAllTagsFromEditedTrack)
        model.dismissTrackTagEditor()
        XCTAssertNil(model.trackTagEditorTrackID)
        XCTAssertEqual(model.trackTagDraft, "")
    }

    func testSelectingATagInTheSidebarShowsOnlyTaggedTracks() {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.addTrackTag("Commute", to: song.id)
        model.addTrackTag("Interview", to: episodeTwo.id)
        XCTAssertTrue(model.selectTrackTag("commute"))
        XCTAssertFalse(model.selectTrackTag("missing"))
        XCTAssertEqual(model.selectedTrackTagName, "Commute")
        XCTAssertEqual(model.trackListNavigationTitle, "Commute")
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), [episodeOne.id, song.id])
        model.searchText = "song"
        XCTAssertEqual(model.visibleTracks.map(\.id), [song.id])
        model.searchText = ""
        model.select(section: .allTracks)
        XCTAssertNil(model.selectedTrackTagKey)
        XCTAssertEqual(model.visibleTracks.count, 3)
    }

    func testSelectingAPlaylistLeavesTheTagSelection() {
        model.addTrackTag("Commute", to: episodeOne.id)
        guard let playlistID = model.createUserPlaylist(named: "Evening", adding: song.id) else {
            return XCTFail("playlist was not created")
        }
        XCTAssertTrue(model.selectTrackTag("commute"))
        XCTAssertTrue(model.selectUserPlaylist(id: playlistID))
        XCTAssertNil(model.selectedTrackTagKey)
        XCTAssertEqual(model.visibleTracks.map(\.id), [song.id])
        XCTAssertTrue(model.selectTrackTag("commute"))
        XCTAssertNil(model.selectedPlaylistID)
        XCTAssertEqual(model.visibleTracks.map(\.id), [episodeOne.id])
    }

    func testSearchFindsTracksByTheirTags() {
        model.addTrackTag("Morning Commute", to: episodeTwo.id)
        model.searchText = "commute"
        XCTAssertEqual(model.visibleTracks.map(\.id), [episodeTwo.id])
    }

    func testEmptyTagSelectionShowsAnExplanation() {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.selectTrackTag("commute")
        model.searchText = "nothing matches this"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "No matches")
    }

    func testRenamingATagUpdatesBadgesSelectionAndSavedTags() {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.addTrackTag("Commute", to: song.id)
        model.selectTrackTag("commute")
        XCTAssertFalse(model.canRenameTrackTag("Commute", to: "Commute"))
        XCTAssertTrue(model.canRenameTrackTag("Commute", to: "COMMUTE"))
        XCTAssertFalse(model.canRenameTrackTag("Missing", to: "Other"))
        XCTAssertTrue(model.renameTrackTag("commute", to: "Morning"))
        XCTAssertEqual(model.trackTags(for: song.id), ["Morning"])
        XCTAssertEqual(model.selectedTrackTagName, "Morning")
        XCTAssertEqual(model.visibleTracks.count, 2)
        XCTAssertEqual(Set(store.loadTrackTags().map(\.name)), ["Morning"])
        XCTAssertFalse(model.renameTrackTag("Commute", to: "Anything"))
        XCTAssertEqual(model.trackTagErrorText, "That tag no longer exists")
        XCTAssertFalse(model.renameTrackTag("Morning", to: ""))
        XCTAssertEqual(model.trackTagErrorText, "Enter a tag name")
    }

    func testRenamingOntoAnExistingTagMergesThem() {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.addTrackTag("Travel", to: song.id)
        XCTAssertEqual(model.trackTagRenameMergeText(from: "Commute", to: "travel"), "Merges into the existing tag Travel")
        XCTAssertNil(model.trackTagRenameMergeText(from: "Commute", to: "Other"))
        XCTAssertEqual(model.trackTagRenameProblemText(from: "Commute", to: String(repeating: "z", count: 33)), "Tag names can be up to 32 characters")
        model.selectTrackTag("commute")
        XCTAssertTrue(model.renameTrackTag("Commute", to: "Travel"))
        XCTAssertEqual(model.selectedTrackTagName, "Travel")
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), [episodeOne.id, song.id])
        XCTAssertEqual(model.trackTagSummaries.map(\.sidebarTitle), ["Travel (2)"])
    }

    func testDeletingATagRemovesItEverywhereAndClearsItsSelection() {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.addTrackTag("Commute", to: song.id)
        model.addTrackTag("Interview", to: song.id)
        model.selectTrackTag("commute")
        XCTAssertFalse(model.deleteTrackTag("Missing"))
        XCTAssertTrue(model.deleteTrackTag("COMMUTE"))
        XCTAssertNil(model.selectedTrackTagKey)
        XCTAssertNil(model.trackTagBadgeText(for: episodeOne.id))
        XCTAssertEqual(model.trackTags(for: song.id), ["Interview"])
        XCTAssertTrue(model.canDeleteAllTrackTags)
        XCTAssertTrue(model.deleteAllTrackTags())
        XCTAssertFalse(model.deleteAllTrackTags())
        XCTAssertTrue(store.loadTrackTags().isEmpty)
    }

    func testRemovingTheLastTrackWithATagClearsTheTagSelection() {
        model.addTrackTag("Solo", to: song.id)
        model.selectTrackTag("solo")
        XCTAssertTrue(model.removeFromLibrary(trackID: song.id))
        XCTAssertNil(model.selectedTrackTagKey)
        XCTAssertTrue(store.loadTrackTags().isEmpty)
        XCTAssertFalse(model.hasAnyTrackTags)
    }

    func testRemovingATrackFromTheLibraryDropsItsTags() {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.addTrackTag("Commute", to: song.id)
        XCTAssertTrue(model.removeFromLibrary(trackID: song.id))
        XCTAssertEqual(model.trackTagSummaries.map(\.sidebarTitle), ["Commute (1)"])
        XCTAssertEqual(store.loadTrackTags(), [TrackTagAssignment(trackID: episodeOne.id, name: "Commute")])
    }

    func testSavedTagsAreRestoredWhenTheModelIsCreatedAgain() {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.addTrackTag("Interview", to: episodeOne.id)
        let restored = makeModel()
        XCTAssertEqual(restored.trackTags(for: episodeOne.id), ["Commute", "Interview"])
        XCTAssertEqual(restored.trackTagBadgeText(for: episodeOne.id), "#Commute #Interview")
    }

    func testReloadingTheLibraryFromTheStoreLoadsTagsSavedElsewhere() {
        model.addTrackTag("Commute", to: episodeOne.id)
        store.saveTrackTags([TrackTagAssignment(trackID: song.id, name: "Travel")])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertTrue(model.trackTags(for: episodeOne.id).isEmpty)
        XCTAssertEqual(model.trackTags(for: song.id), ["Travel"])
    }

    func testReloadingDropsASelectedTagThatNoLongerExists() {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.selectTrackTag("commute")
        store.saveTrackTags([])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertNil(model.selectedTrackTagKey)
    }

    func testDuplicatingMergingAndImportingPlaylistsClearTheSelectedTag() throws {
        model.addTrackTag("Commute", to: episodeOne.id)
        let morning = try XCTUnwrap(model.createUserPlaylist(named: "Morning", adding: episodeOne.id))
        let evening = try XCTUnwrap(model.createUserPlaylist(named: "Evening", adding: episodeTwo.id))

        XCTAssertTrue(model.selectTrackTag("commute"))
        let copyID = try XCTUnwrap(model.duplicateUserPlaylist(morning))
        XCTAssertNil(model.selectedTrackTagKey)
        XCTAssertEqual(model.selectedPlaylistID, copyID)

        XCTAssertTrue(model.selectTrackTag("commute"))
        XCTAssertEqual(model.mergeUserPlaylist(evening, into: morning), 1)
        XCTAssertNil(model.selectedTrackTagKey)
        XCTAssertEqual(model.selectedPlaylistID, morning)

        XCTAssertTrue(model.selectTrackTag("commute"))
        let importedID = try XCTUnwrap(model.importUserPlaylist(m3uText: "/lib/three.mp3", fallbackName: "Imported", relativeTo: nil))
        XCTAssertNil(model.selectedTrackTagKey)
        XCTAssertEqual(model.selectedPlaylistID, importedID)
    }

    func testRenamingATagUpdatesSmartPlaylistRulesThatUseIt() throws {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.addTrackTag("News", to: episodeTwo.id)
        let tagged = try XCTUnwrap(model.createSmartPlaylist(named: "Tagged", matchMode: .all, rules: [SmartPlaylistRuleDraft(rule: .tag("Commute"))]))
        let untagged = try XCTUnwrap(model.createSmartPlaylist(named: "No Commute", matchMode: .all, rules: [SmartPlaylistRuleDraft(rule: .withoutTag("commute"))]))
        XCTAssertEqual(model.smartPlaylistTracks(try XCTUnwrap(model.smartPlaylist(id: tagged))).map(\.id), [episodeOne.id])

        XCTAssertTrue(model.renameTrackTag("Commute", to: "Travel"))
        XCTAssertEqual(model.smartPlaylist(id: tagged)?.rules, [.tag("Travel")])
        XCTAssertEqual(model.smartPlaylist(id: untagged)?.rules, [.withoutTag("Travel")])
        XCTAssertEqual(model.smartPlaylistTracks(try XCTUnwrap(model.smartPlaylist(id: tagged))).map(\.id), [episodeOne.id])
        XCTAssertEqual(store.loadSmartPlaylists().first { $0.id == tagged }?.rules, [.tag("Travel")])

        XCTAssertTrue(model.renameTrackTag("Travel", to: "News"))
        XCTAssertEqual(model.smartPlaylist(id: tagged)?.rules, [.tag("News")])
        XCTAssertEqual(Set(model.smartPlaylistTracks(try XCTUnwrap(model.smartPlaylist(id: tagged))).map(\.id)), [episodeOne.id, episodeTwo.id])
    }

    func testReloadingTheLibraryDropsTagsOfTracksThatAreGone() {
        model.addTrackTag("Commute", to: episodeOne.id)
        model.addTrackTag("Travel", to: song.id)
        store.saveLibrary([episodeOne, episodeTwo])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertTrue(model.trackTags(for: song.id).isEmpty)
        XCTAssertEqual(model.trackTags(for: episodeOne.id), ["Commute"])
        XCTAssertEqual(store.loadTrackTags().map(\.trackID), [episodeOne.id])
    }
}
