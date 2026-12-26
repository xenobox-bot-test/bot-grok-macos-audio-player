import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class MiniPlayerBookmarkStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 240
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }

    func seek(to time: TimeInterval) {
        currentTime = min(max(time, 0), duration)
    }
}

@MainActor
final class PlayerViewModelMiniPlayerBookmarksTests: XCTestCase {
    private var track: AudioTrack!
    private var other: AudioTrack!
    private var model: PlayerViewModel!

    private func makeModel(withCurrentTrack: Bool = true, bookmarks: [Bookmark] = []) {
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 240, kind: .podcast)
        other = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Other", duration: 240, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, other], currentTrackID: withCurrentTrack ? track.id : nil),
            engine: MiniPlayerBookmarkStubEngine()
        )
        model = PlayerViewModel(library: [track, other], controller: controller, bookmarks: bookmarks)
        if withCurrentTrack {
            model.selectQueueTrack(id: track.id)
        }
    }

    override func setUp() async throws {
        makeModel()
    }

    func testAddingABookmarkAtTheCurrentMomentListsItWithItsTime() {
        XCTAssertTrue(model.seek(to: 65))
        XCTAssertTrue(model.addMiniPlayerBookmark())
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertEqual(model.miniPlayerBookmarkRows.map(\.timeText), ["1:05"])
        XCTAssertEqual(model.miniPlayerBookmarkRows.first?.title, "Bookmark 1:05")
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Bookmarked Bookmark 1:05 at 1:05 from the Mini Player")
        XCTAssertEqual(model.miniPlayerBookmarkCountText, "1 bookmark")
        XCTAssertEqual(model.miniPlayerBookmarkButtonSymbolName, "bookmark.fill")
        XCTAssertTrue(model.isCurrentMomentBookmarkedInMiniPlayer)
    }

    func testLabelAndNoteAreStoredWithTheBookmark() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "  Key   idea ", note: " Listen again "))
        let row = model.miniPlayerBookmarkRows.first
        XCTAssertEqual(row?.title, "Key idea")
        XCTAssertEqual(row?.note, "Listen again")
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Bookmarked Key idea at 0:30 from the Mini Player")
    }

    func testBlankLabelFallsBackToTheTimestampTitle() {
        XCTAssertTrue(model.seek(to: 12))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "   ", note: "  "))
        XCTAssertEqual(model.miniPlayerBookmarkRows.first?.title, "Bookmark 0:12")
        XCTAssertNil(model.miniPlayerBookmarkRows.first?.note)
    }

    func testAddingAgainAtTheSameMomentWithoutDetailsIsRejected() {
        XCTAssertTrue(model.seek(to: 40))
        XCTAssertTrue(model.addMiniPlayerBookmark())
        XCTAssertFalse(model.addMiniPlayerBookmark())
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "This moment is already bookmarked")
    }

    func testAddingDetailsAtAnAlreadyBookmarkedMomentUpdatesIt() {
        XCTAssertTrue(model.seek(to: 40))
        XCTAssertTrue(model.addMiniPlayerBookmark())
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Guest story", note: "Starts here"))
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertEqual(model.miniPlayerBookmarkRows.first?.title, "Guest story")
        XCTAssertEqual(model.miniPlayerBookmarkRows.first?.note, "Starts here")
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Updated Guest story at this moment from the Mini Player")
    }

    func testRepeatingTheSameDetailsAtABookmarkedMomentIsRejected() {
        XCTAssertTrue(model.seek(to: 40))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Guest story"))
        XCTAssertFalse(model.addMiniPlayerBookmark(label: "Guest story"))
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "This moment is already bookmarked")
    }

    func testChoosingABookmarkSeeksThereAndReportsTheJump() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Early"))
        XCTAssertTrue(model.seek(to: 150))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Late"))
        XCTAssertTrue(model.seek(to: 0))
        let late = model.miniPlayerBookmarkRows[1]
        XCTAssertTrue(model.canJumpToMiniPlayerBookmark(late.id))
        XCTAssertTrue(model.jumpToMiniPlayerBookmark(late.id))
        XCTAssertEqual(model.currentTime, 150, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Jumped to Late at 2:30 from the Mini Player")
        XCTAssertTrue(model.miniPlayerBookmarkRows[1].isAtPlayhead)
        XCTAssertFalse(model.miniPlayerBookmarkRows[0].isAhead)
    }

    func testUnknownBookmarkIsRejectedWithoutSeeking() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertFalse(model.jumpToMiniPlayerBookmark(UUID()))
        XCTAssertEqual(model.currentTime, 30, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "That bookmark is not in this track")
        XCTAssertFalse(model.canJumpToMiniPlayerBookmark(UUID()))
    }

    func testRemovingABookmarkDropsItFromTheList() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Early"))
        XCTAssertTrue(model.seek(to: 80))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Later"))
        let early = model.miniPlayerBookmarkRows[0]
        XCTAssertTrue(model.canRemoveMiniPlayerBookmark(early.id))
        XCTAssertTrue(model.removeMiniPlayerBookmark(early.id))
        XCTAssertEqual(model.miniPlayerBookmarkRows.map(\.title), ["Later"])
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Removed Early from the Mini Player")
        XCTAssertFalse(model.removeMiniPlayerBookmark(early.id))
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "That bookmark is not in this track")
    }

    func testBookmarksFromOtherTracksAreNotListed() {
        let foreign = Bookmark(trackID: other.id, title: "Other track", time: 10)
        makeModel(bookmarks: [foreign])
        XCTAssertTrue(model.miniPlayerBookmarkRows.isEmpty)
        XCTAssertFalse(model.removeMiniPlayerBookmark(foreign.id))
        XCTAssertFalse(model.jumpToMiniPlayerBookmark(foreign.id))
        XCTAssertEqual(model.bookmarkStore.bookmarks.count, 1)
    }

    func testTrackWithoutBookmarksShowsAnEmptyMessage() {
        XCTAssertTrue(model.miniPlayerBookmarkRows.isEmpty)
        XCTAssertEqual(model.miniPlayerBookmarkEmptyText, "No bookmarks in this track yet")
        XCTAssertEqual(model.miniPlayerBookmarkButtonHelp, "Bookmarks, none in this track")
        XCTAssertEqual(model.miniPlayerBookmarkButtonSymbolName, "bookmark")
        XCTAssertNil(model.miniPlayerBookmarkCountText)
        XCTAssertTrue(model.canAddMiniPlayerBookmark)
    }

    func testNoLoadedTrackAsksToPlayOneBeforeBookmarking() {
        makeModel(withCurrentTrack: false)
        XCTAssertNil(model.currentTrack)
        XCTAssertEqual(model.miniPlayerBookmarkEmptyText, "Play a track to bookmark moments in the Mini Player")
        XCTAssertFalse(model.canAddMiniPlayerBookmark)
        XCTAssertFalse(model.addMiniPlayerBookmark())
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Play a track before bookmarking from the Mini Player")
        XCTAssertFalse(model.jumpToMiniPlayerBookmark(UUID()))
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Play a track before jumping to a bookmark from the Mini Player")
        XCTAssertEqual(model.miniPlayerBookmarkAddHelp, "Play a track before bookmarking from the Mini Player")
    }

    func testAddHelpAndMomentTextFollowThePlayhead() {
        XCTAssertTrue(model.seek(to: 75))
        XCTAssertEqual(model.miniPlayerBookmarkMomentText, "1:15")
        XCTAssertEqual(model.miniPlayerBookmarkAddHelp, "Bookmark this moment at 1:15")
        XCTAssertFalse(model.isCurrentMomentBookmarkedInMiniPlayer)
    }

    func testDismissingBookmarkStatusClearsIt() {
        XCTAssertTrue(model.addMiniPlayerBookmark())
        XCTAssertNotNil(model.miniPlayerBookmarkStatusText)
        model.dismissMiniPlayerBookmarkStatus()
        XCTAssertNil(model.miniPlayerBookmarkStatusText)
    }

    func testBookmarkStatusHidesAfterSwitchingToAnotherTrack() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Key idea"))
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Bookmarked Key idea at 0:30 from the Mini Player")
        XCTAssertTrue(model.selectQueueTrack(id: other.id))
        XCTAssertEqual(model.currentTrack?.id, other.id)
        XCTAssertNil(model.miniPlayerBookmarkStatusText)
        XCTAssertTrue(model.miniPlayerBookmarkRows.isEmpty)
    }

    func testRemovedBookmarkStatusDoesNotFollowTheNextTrack() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Early"))
        let early = model.miniPlayerBookmarkRows[0]
        XCTAssertTrue(model.removeMiniPlayerBookmark(early.id))
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Removed Early from the Mini Player")
        XCTAssertEqual(model.next(), .moved(other))
        XCTAssertEqual(model.currentTrack?.id, other.id)
        XCTAssertNil(model.miniPlayerBookmarkStatusText)
    }

    func testBookmarkStatusReturnsWhenTheSameTrackIsLoadedAgain() {
        XCTAssertTrue(model.seek(to: 45))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Guest story"))
        XCTAssertTrue(model.selectQueueTrack(id: other.id))
        XCTAssertNil(model.miniPlayerBookmarkStatusText)
        XCTAssertTrue(model.selectQueueTrack(id: track.id))
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Bookmarked Guest story at 0:45 from the Mini Player")
    }

    func testMissingTrackBookmarkPromptClearsOnceATrackIsLoaded() {
        makeModel(withCurrentTrack: false)
        XCTAssertFalse(model.addMiniPlayerBookmark())
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Play a track before bookmarking from the Mini Player")
        XCTAssertTrue(model.selectQueueTrack(id: track.id))
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertNil(model.miniPlayerBookmarkStatusText)
    }

    func testBookmarkStatusOnTheNewTrackReplacesThePreviousTrackStatus() {
        XCTAssertTrue(model.seek(to: 10))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "First"))
        XCTAssertTrue(model.selectQueueTrack(id: other.id))
        XCTAssertTrue(model.seek(to: 70))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: "Second"))
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Bookmarked Second at 1:10 from the Mini Player")
        XCTAssertTrue(model.selectQueueTrack(id: track.id))
        XCTAssertNil(model.miniPlayerBookmarkStatusText)
    }
}
