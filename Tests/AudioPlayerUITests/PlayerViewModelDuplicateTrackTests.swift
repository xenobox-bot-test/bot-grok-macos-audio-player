import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelDuplicateTrackTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var first: AudioTrack!
    private var copy: AudioTrack!
    private var secondCopy: AudioTrack!
    private var titled: AudioTrack!
    private var titledElsewhere: AudioTrack!
    private var unique: AudioTrack!

    override func setUp() async throws {
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-1.mp3"), title: "Daily 1", album: "Daily News", duration: 600, kind: .podcast)
        copy = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-1.mp3"), title: "Daily 1", album: "Daily News", duration: 600, kind: .podcast)
        secondCopy = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-1.mp3"), title: "Daily 1 again", album: "Daily News", duration: 600, kind: .podcast)
        titled = AudioTrack(url: URL(fileURLWithPath: "/one/talk.mp3"), title: "Talk", album: "Tech", duration: 300, kind: .podcast)
        titledElsewhere = AudioTrack(url: URL(fileURLWithPath: "/two/talk.m4a"), title: "talk", album: "Tech", duration: 300, kind: .podcast)
        unique = AudioTrack(url: URL(fileURLWithPath: "/lib/unique.mp3"), title: "Unique", album: "Tech", duration: 200, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [first, copy, secondCopy, titled, titledElsewhere, unique])
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: [first, copy, secondCopy, titled, titledElsewhere, unique],
            controller: controller,
            libraryStore: store
        )
    }

    func testGroupsAndHidingExtraCopiesKeepsTheFirstCopy() {
        let model = makeModel()
        XCTAssertEqual(model.visibleDuplicateTrackGroups.map(\.match), [.sameFile, .sameTitleAndLength])
        XCTAssertEqual(model.duplicateTracksButtonTitle, "Duplicates (2)")
        XCTAssertEqual(model.duplicateTracksSummaryText, "2 duplicate groups, 3 extra copies")
        let groupID = model.visibleDuplicateTrackGroups[0].id

        XCTAssertEqual(model.hideExtraDuplicateCopies(inGroup: groupID), 2)
        XCTAssertTrue(model.isTrackHidden(copy.id))
        XCTAssertTrue(model.isTrackHidden(secondCopy.id))
        XCTAssertFalse(model.isTrackHidden(first.id))
        XCTAssertEqual(model.duplicateTrackStatusText, "Hid 2 extra copies")
        XCTAssertEqual(model.hideExtraDuplicateCopies(inGroup: groupID), 0)
        XCTAssertEqual(model.duplicateTrackErrorText, DuplicateTrackError.nothingToHide.message)

        XCTAssertEqual(model.unhideDuplicateCopies(inGroup: groupID), 2)
        XCTAssertFalse(model.isTrackHidden(copy.id))
        XCTAssertEqual(model.unhideDuplicateCopies(inGroup: groupID), 0)
    }

    func testKeepingAnotherCopyHidesTheRestAndUnhidesTheChosenOne() {
        let model = makeModel()
        let groupID = model.visibleDuplicateTrackGroups[0].id
        XCTAssertTrue(model.hideDuplicateCopy(secondCopy.id, inGroup: groupID))
        XCTAssertTrue(model.keepDuplicateCopy(secondCopy.id, inGroup: groupID))
        XCTAssertFalse(model.isTrackHidden(secondCopy.id))
        XCTAssertTrue(model.isTrackHidden(first.id))
        XCTAssertTrue(model.isTrackHidden(copy.id))
        XCTAssertEqual(model.duplicateTrackStatusText, "Kept this copy and hid 2 others")

        XCTAssertFalse(model.hideDuplicateCopy(first.id, inGroup: groupID))
        XCTAssertEqual(model.duplicateTrackErrorText, DuplicateTrackError.keeperCannotBeHidden.message)
        XCTAssertFalse(model.hideDuplicateCopy(unique.id, inGroup: groupID))
        XCTAssertEqual(model.duplicateTrackErrorText, DuplicateTrackError.trackNotInGroup.message)
        XCTAssertFalse(model.keepDuplicateCopy(unique.id, inGroup: "missing"))
        XCTAssertEqual(model.duplicateTrackErrorText, DuplicateTrackError.groupMissing.message)
    }

    func testHideAllExtraCopiesSkipsIgnoredGroups() {
        let model = makeModel()
        let titleGroupID = model.visibleDuplicateTrackGroups[1].id
        XCTAssertTrue(model.ignoreDuplicateGroup(titleGroupID))
        XCTAssertFalse(model.ignoreDuplicateGroup(titleGroupID))
        XCTAssertEqual(store.loadIgnoredDuplicateGroupIDs(), [titleGroupID])
        XCTAssertEqual(model.visibleDuplicateTrackGroups.count, 1)
        XCTAssertEqual(model.ignoredDuplicateGroupCount, 1)

        XCTAssertEqual(model.hideAllExtraDuplicateCopies(), 2)
        XCTAssertFalse(model.isTrackHidden(titledElsewhere.id))
        XCTAssertEqual(model.hideAllExtraDuplicateCopies(), 0)
        XCTAssertEqual(model.duplicateTrackStatusText, "No extra copies to hide")

        model.showsIgnoredDuplicateGroups = true
        XCTAssertEqual(model.visibleDuplicateTrackGroups.count, 2)
        XCTAssertTrue(model.stopIgnoringDuplicateGroup(titleGroupID))
        XCTAssertFalse(model.stopIgnoringDuplicateGroup(titleGroupID))
        XCTAssertTrue(store.loadIgnoredDuplicateGroupIDs().isEmpty)
    }

    func testIgnoredGroupsPersistAcrossReloadAndSearchFilters() {
        let model = makeModel()
        let fileGroupID = model.visibleDuplicateTrackGroups[0].id
        XCTAssertTrue(model.ignoreDuplicateGroup(fileGroupID))
        XCTAssertFalse(model.ignoreDuplicateGroup("missing"))
        XCTAssertEqual(model.duplicateTrackErrorText, DuplicateTrackError.groupMissing.message)

        let relaunched = makeModel()
        XCTAssertTrue(relaunched.isDuplicateGroupIgnored(fileGroupID))
        XCTAssertEqual(relaunched.visibleDuplicateTrackGroups.map(\.match), [.sameTitleAndLength])
        relaunched.duplicateTrackSearchText = "nothing here"
        XCTAssertTrue(relaunched.visibleDuplicateTrackGroups.isEmpty)
        XCTAssertEqual(relaunched.duplicateTracksEmptyText, "No duplicate groups match the search")
        relaunched.duplicateTrackSearchText = ""
        XCTAssertTrue(relaunched.stopIgnoringAllDuplicateGroups())
        XCTAssertFalse(relaunched.stopIgnoringAllDuplicateGroups())
        XCTAssertEqual(makeModel().visibleDuplicateTrackGroups.count, 2)
    }

    func testPlayingACopyStartsItAndMissingTrackReportsError() {
        let model = makeModel()
        XCTAssertTrue(model.playDuplicateCopy(copy.id))
        XCTAssertEqual(model.currentTrack?.id, copy.id)
        XCTAssertFalse(model.playDuplicateCopy(UUID()))
        XCTAssertEqual(model.duplicateTrackErrorText, "That track is no longer in the library")
    }
}
