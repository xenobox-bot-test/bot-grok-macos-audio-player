import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMenuBarPlayerTests: XCTestCase {
    private var store: InMemoryMenuBarPlayerPreferencesStore!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var third: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        store = InMemoryMenuBarPlayerPreferencesStore()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/first.m4a"), title: "First Episode With A Very Long Title Indeed", artist: "Daily Show", duration: 600, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/second.m4a"), title: "Second", artist: "Daily Show", duration: 300, kind: .podcast)
        third = AudioTrack(url: URL(fileURLWithPath: "/lib/third.m4a"), title: "Third", artist: "Daily Show", duration: 120, kind: .podcast)
        model = makeModel()
    }

    private func makeModel(tracks: [AudioTrack]? = nil) -> PlayerViewModel {
        let list = tracks ?? [first, second, third]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list.first?.id),
            engine: StubAudioEngine()
        )
        return PlayerViewModel(library: list, controller: controller, menuBarPlayerPreferencesStore: store)
    }

    private func startFirst() {
        model.playFromLibrary(trackID: first.id)
    }

    func testMenuBarPlayerIsShownByDefaultAndChoicesAreRestored() {
        XCTAssertTrue(model.showsMenuBarPlayer)
        XCTAssertFalse(model.showsTitleInMenuBar)
        XCTAssertTrue(model.showsMenuBarUpNext)
        XCTAssertEqual(model.menuBarPlayerVisibilityMenuTitle, "Hide Menu Bar Player")
        model.toggleShowsMenuBarPlayer()
        model.toggleShowsTitleInMenuBar()
        model.toggleShowsMenuBarUpNext()
        XCTAssertEqual(store.saveCount, 3)
        let restored = makeModel()
        XCTAssertFalse(restored.showsMenuBarPlayer)
        XCTAssertTrue(restored.showsTitleInMenuBar)
        XCTAssertFalse(restored.showsMenuBarUpNext)
        XCTAssertEqual(restored.menuBarPlayerVisibilityMenuTitle, "Show Menu Bar Player")
        XCTAssertEqual(restored.menuBarTitleVisibilityMenuTitle, "Hide Title in Menu Bar")
        XCTAssertEqual(restored.menuBarUpNextVisibilityMenuTitle, "Show Up Next in Menu Bar Player")
    }

    func testSettingSameChoiceDoesNotSaveAgain() {
        model.setShowsMenuBarPlayer(true)
        model.setShowsTitleInMenuBar(false)
        model.setShowsMenuBarUpNext(true)
        XCTAssertEqual(store.saveCount, 0)
    }

    func testLabelShowsShortTitleOnlyWhenTitleOptionIsOn() {
        startFirst()
        XCTAssertNil(model.menuBarPlayerLabelTitle)
        model.setShowsTitleInMenuBar(true)
        XCTAssertEqual(model.menuBarPlayerLabelTitle, "First Episode With A Ve…")
    }

    func testSymbolAndPlayPauseButtonFollowPlaybackState() {
        startFirst()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.menuBarPlayerSymbolName, "play.circle.fill")
        XCTAssertEqual(model.menuBarPlayerPlayPauseSymbolName, "pause.fill")
        XCTAssertEqual(model.menuBarPlayerPlayPauseTitle, "Pause")
        model.menuBarTogglePlayPause()
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.menuBarPlayerSymbolName, "pause.circle")
        XCTAssertEqual(model.menuBarPlayerPlayPauseSymbolName, "play.fill")
        model.menuBarTogglePlayPause()
        XCTAssertTrue(model.isPlaying)
    }

    func testTitleAndSubtitleShowTrackAndShow() {
        startFirst()
        XCTAssertEqual(model.menuBarPlayerTitle, "First Episode With A Very Long Title Indeed")
        XCTAssertEqual(model.menuBarPlayerSubtitle, "Daily Show")
        XCTAssertTrue(model.canUseMenuBarTransport)
    }

    func testTimeTextAndProgressFollowSeeking() {
        startFirst()
        XCTAssertEqual(model.menuBarPlayerProgress, 0)
        model.menuBarSeek(toProgress: 0.5)
        XCTAssertEqual(model.currentTime, 150, accuracy: 0.5)
        XCTAssertEqual(model.menuBarPlayerProgress, 0.5, accuracy: 0.01)
        XCTAssertEqual(model.menuBarPlayerTimeText, "2:30 · -2:30")
        model.setRate(2)
        XCTAssertEqual(model.menuBarPlayerTimeText, "2:30 · -1:15")
        XCTAssertEqual(model.menuBarPlayerRateText, "2.0x")
    }

    func testSkipButtonsMoveBySavedSkipIntervals() {
        startFirst()
        model.seek(to: 100)
        model.menuBarSkipForward()
        XCTAssertEqual(model.currentTime, 100 + Double(model.forwardSkipSeconds), accuracy: 0.5)
        model.menuBarSkipBackward()
        XCTAssertEqual(model.currentTime, 100, accuracy: 0.5)
    }

    func testUpNextListsFollowingTracksAndPlaysChosenOne() {
        startFirst()
        XCTAssertEqual(model.menuBarUpNextTracks.map(\.id), [second.id, third.id])
        XCTAssertEqual(model.menuBarUpNextHeaderText, "Up Next · 2 tracks")
        XCTAssertNil(model.menuBarHiddenUpNextText)
        XCTAssertTrue(model.menuBarPlayUpNextTrack(id: third.id))
        XCTAssertEqual(model.currentTrack?.id, third.id)
        XCTAssertTrue(model.isPlaying)
    }

    func testPlayingTrackThatIsNotUpNextIsRejected() {
        startFirst()
        XCTAssertFalse(model.menuBarPlayUpNextTrack(id: first.id))
        XCTAssertFalse(model.menuBarPlayUpNextTrack(id: UUID()))
        XCTAssertEqual(model.currentTrack?.id, first.id)
    }

    func testUpNextShowsAtMostFiveRowsAndCountsTheRest() {
        let many = (0..<8).map { AudioTrack(url: URL(fileURLWithPath: "/lib/many-\($0).m4a"), title: "Many \($0)", duration: 60, kind: .podcast) }
        let big = makeModel(tracks: many)
        big.playFromLibrary(trackID: many[0].id)
        XCTAssertEqual(big.upNextCount, 7)
        XCTAssertEqual(big.menuBarUpNextTracks.count, 5)
        XCTAssertEqual(big.menuBarHiddenUpNextText, "2 more in the queue")
    }

    func testBookmarkButtonAddsBookmarkAndReportsTime() {
        startFirst()
        model.seek(to: 75)
        XCTAssertNil(model.menuBarPlayerBookmarkStatusText)
        XCTAssertTrue(model.menuBarAddBookmark())
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertEqual(model.menuBarPlayerBookmarkStatusText, "Bookmarked at 1:15")
        model.menuBarTogglePlayPause()
        XCTAssertNil(model.menuBarPlayerBookmarkStatusText)
    }

    func testSleepTimerTextAppearsWhileTimerRuns() {
        startFirst()
        XCTAssertNil(model.menuBarPlayerSleepText)
        model.startSleepTimer(minutes: 15)
        XCTAssertEqual(model.menuBarPlayerSleepText?.hasPrefix("Sleep timer: "), true)
        model.cancelSleepTimer()
        XCTAssertNil(model.menuBarPlayerSleepText)
    }

    func testEmptyLibraryHasIdleLabelAndNoTransport() {
        let empty = makeModel(tracks: [])
        XCTAssertNil(empty.currentTrack)
        XCTAssertEqual(empty.menuBarPlayerSymbolName, "waveform")
        XCTAssertFalse(empty.canUseMenuBarTransport)
        XCTAssertEqual(empty.menuBarPlayerTitle, "Nothing playing")
        XCTAssertEqual(empty.menuBarPlayerSubtitle, "Choose a track in the player window")
        XCTAssertEqual(empty.menuBarPlayerTimeText, "0:00 · -0:00")
        XCTAssertFalse(empty.menuBarAddBookmark())
        XCTAssertEqual(empty.menuBarPlayerBookmarkStatusText, "Nothing is playing to bookmark")
    }

    func testMenuBarDrivesProgressOnlyWhileMainPlayerBarIsNotMounted() {
        XCTAssertTrue(model.menuBarDrivesPlaybackProgress)
        model.mainPlayerProgressDriverDidAppear()
        XCTAssertFalse(model.menuBarDrivesPlaybackProgress)
        model.mainPlayerProgressDriverDidDisappear()
        XCTAssertTrue(model.menuBarDrivesPlaybackProgress)
    }

    func testMenuBarRefreshDoesNotAdvanceSleepTimerWhileMainPlayerBarIsMounted() {
        startFirst()
        model.startSleepTimer(minutes: 10)
        let before = model.sleepTimer.remaining
        model.mainPlayerProgressDriverDidAppear()
        XCTAssertFalse(model.refreshPlaybackProgressFromMenuBar(elapsed: 30))
        XCTAssertEqual(model.sleepTimer.remaining, before, accuracy: 0.001)
        model.refreshPlaybackProgress(elapsed: 30)
        XCTAssertEqual(model.sleepTimer.remaining, before - 30, accuracy: 0.001)
    }

    func testMenuBarRefreshAdvancesSleepTimerOnceMainPlayerBarIsGone() {
        startFirst()
        model.startSleepTimer(minutes: 10)
        let before = model.sleepTimer.remaining
        model.mainPlayerProgressDriverDidAppear()
        model.mainPlayerProgressDriverDidDisappear()
        XCTAssertTrue(model.menuBarDrivesPlaybackProgress)
        model.refreshPlaybackProgressFromMenuBar(elapsed: 30)
        XCTAssertEqual(model.sleepTimer.remaining, before - 30, accuracy: 0.001)
    }

    func testMenuBarStaysOutOfProgressWhileAnyMainPlayerWindowRemains() {
        model.mainPlayerProgressDriverDidAppear()
        model.mainPlayerProgressDriverDidAppear()
        model.mainPlayerProgressDriverDidDisappear()
        XCTAssertFalse(model.menuBarDrivesPlaybackProgress)
        model.mainPlayerProgressDriverDidDisappear()
        XCTAssertTrue(model.menuBarDrivesPlaybackProgress)
    }

    func testUnbalancedDisappearKeepsMenuBarDrivingProgress() {
        model.mainPlayerProgressDriverDidDisappear()
        XCTAssertEqual(model.mainPlayerProgressDriverCount, 0)
        XCTAssertTrue(model.menuBarDrivesPlaybackProgress)
        model.mainPlayerProgressDriverDidAppear()
        XCTAssertFalse(model.menuBarDrivesPlaybackProgress)
    }
}
