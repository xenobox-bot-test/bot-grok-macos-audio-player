import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelShowAutoplayTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var dailyOne: AudioTrack!
    private var dailyTwo: AudioTrack!
    private var dailyThree: AudioTrack!
    private var tech: AudioTrack!
    private var song: AudioTrack!

    override func setUp() async throws {
        dailyOne = AudioTrack(url: URL(fileURLWithPath: "/lib/daily1.mp3"), title: "Episode 1", album: "Daily News", duration: 600, kind: .podcast)
        dailyTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/daily2.mp3"), title: "Episode 2", album: "Daily News", duration: 600, kind: .podcast)
        dailyThree = AudioTrack(url: URL(fileURLWithPath: "/lib/daily3.mp3"), title: "Episode 3", album: "Daily News", duration: 300, kind: .podcast)
        tech = AudioTrack(url: URL(fileURLWithPath: "/lib/tech.mp3"), title: "Tech 1", album: "Tech Talk", duration: 900, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 200)
        store = InMemoryLibraryStore(tracks: [dailyOne, dailyTwo, dailyThree, tech, song])
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [dailyOne, dailyTwo, dailyThree, tech, song], controller: controller, libraryStore: store)
    }

    private var dailyKey: String { ShowIdentity.key(for: dailyOne)! }
    private var techKey: String { ShowIdentity.key(for: tech)! }

    private func finishCurrentTrack(_ model: PlayerViewModel) {
        model.controller.trackDidFinish()
        model.refreshPlaybackProgress(elapsed: 0.25)
    }

    func testEnablingAutoplayForAShowPersistsAndShowsInTheSummary() {
        let model = makeModel()
        XCTAssertEqual(model.showAutoplayButtonTitle, "Show Autoplay")
        XCTAssertFalse(model.toggleCurrentShowAutoplay())
        XCTAssertEqual(model.showAutoplayErrorText, "Play a track that belongs to a show first")
        XCTAssertTrue(model.setShowAutoplay(true, forShow: dailyKey))
        XCTAssertTrue(model.isShowAutoplayEnabled(showKey: dailyKey))
        XCTAssertEqual(model.showAutoplayButtonTitle, "Show Autoplay (1)")
        XCTAssertEqual(model.showAutoplaySummaryText, "1 show autoplays")
        XCTAssertEqual(store.loadShowAutoplay().rules.map(\.showKey), [dailyKey])
        XCTAssertFalse(model.setShowAutoplay(true, forShow: "album:missing"))

        let reloaded = makeModel()
        XCTAssertTrue(reloaded.isShowAutoplayEnabled(showKey: dailyKey))
        XCTAssertTrue(reloaded.setShowAutoplay(false, forShow: dailyKey))
        XCTAssertEqual(store.loadShowAutoplay().rules, [])
    }

    func testFinishedEpisodeStartsTheNextEpisodeOfAnAutoplayShow() {
        let model = makeModel()
        model.setShowAutoplay(true, forShow: dailyKey)
        XCTAssertTrue(model.playFromLibrary(trackID: dailyOne.id))
        XCTAssertEqual(model.showAutoplayPlayerBarText, "Then Episode 2")
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, dailyTwo.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.listeningStatus(for: dailyOne.id), .played)
        XCTAssertEqual(model.showAutoplayStartedCount, 1)
        XCTAssertEqual(model.showAutoplayStatusText, "Autoplaying Episode 2")
        XCTAssertEqual(model.showAutoplayPlayerBarText, "Autoplaying Episode 2")
    }

    func testAutoplayContinuesThroughTheShowAndStopsWhenCaughtUp() {
        let model = makeModel()
        model.setShowAutoplay(true, forShow: dailyKey)
        model.playFromLibrary(trackID: dailyOne.id)
        finishCurrentTrack(model)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, dailyThree.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, dailyThree.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.showAutoplayStartedCount, 2)
        XCTAssertEqual(model.showAutoplayStatusText, "Finished every unplayed episode of Daily News")
    }

    func testShowWithoutAutoplayStopsAfterAnEpisodeFinishes() {
        let model = makeModel()
        model.playFromLibrary(trackID: dailyOne.id)
        XCTAssertNil(model.showAutoplayPlayerBarText)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, dailyOne.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.showAutoplayStartedCount, 0)
    }

    func testNewestOrderStartsTheLatestUnplayedEpisode() {
        let model = makeModel()
        model.setShowAutoplay(true, forShow: dailyKey)
        XCTAssertFalse(model.setShowAutoplayOrder(.newestUnfinished, forShow: techKey))
        XCTAssertTrue(model.setShowAutoplayOrder(.newestUnfinished, forShow: dailyKey))
        model.playFromLibrary(trackID: dailyTwo.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, dailyThree.id)
    }

    func testAutoplayWaitsWhileTracksAreWaitingInUpNext() {
        let model = makeModel()
        model.setShowAutoplay(true, forShow: dailyKey)
        model.playFromLibrary(trackID: dailyOne.id)
        model.playLastFromLibrary(trackID: tech.id)
        XCTAssertFalse(model.controller.upcomingTrackIDs().isEmpty)
        XCTAssertEqual(model.showAutoplayPlayerBarText, "Autoplay waits for Up Next")
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, dailyOne.id)
        XCTAssertEqual(model.showAutoplayStartedCount, 0)
    }

    func testEndOfTrackSleepTimerKeepsPlaybackStoppedInsteadOfAutoplaying() {
        let model = makeModel()
        model.setShowAutoplay(true, forShow: dailyKey)
        model.playFromLibrary(trackID: dailyOne.id)
        model.startSleepTimerAtEndOfTrack()
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, dailyOne.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.showAutoplayStartedCount, 0)
        XCTAssertEqual(model.controller.sleepStoppedFinishCount, 1)
    }

    func testRepeatOneRestartsTheEpisodeWithoutAutoplaying() {
        let model = makeModel()
        model.setShowAutoplay(true, forShow: dailyKey)
        model.playFromLibrary(trackID: dailyOne.id)
        model.setRepeatMode(.one)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, dailyOne.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.showAutoplayStartedCount, 0)
    }

    func testCaughtUpFollowedShowContinuesWithAnotherFollowedShowWhenChosen() {
        let model = makeModel()
        model.toggleFollowShow(forTrackID: dailyOne.id)
        model.toggleFollowShow(forTrackID: tech.id)
        model.setShowAutoplay(true, forShow: dailyKey)
        model.setShowAutoplayContinuesAcrossFollowedShows(true)
        XCTAssertTrue(store.loadShowAutoplay().continuesAcrossFollowedShows)
        model.playFromLibrary(trackID: dailyThree.id)
        model.markPlayed(trackID: dailyOne.id)
        model.markPlayed(trackID: dailyTwo.id)
        XCTAssertEqual(model.showAutoplayPlayerBarText, "Then Tech Talk: Tech 1")
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, tech.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.showAutoplayStatusText, "Autoplaying Tech Talk: Tech 1")
    }

    func testFollowedShowsCanAllBeSetToAutoplayAndTurnedOffTogether() {
        let model = makeModel()
        model.toggleFollowShow(forTrackID: dailyOne.id)
        model.toggleFollowShow(forTrackID: tech.id)
        XCTAssertTrue(model.canEnableShowAutoplayForFollowedShows)
        XCTAssertEqual(model.enableShowAutoplayForFollowedShows(), 2)
        XCTAssertEqual(model.enableShowAutoplayForFollowedShows(), 0)
        XCTAssertEqual(model.showAutoplayStatusText, "2 followed shows now autoplay")
        XCTAssertEqual(model.showAutoplayRows.filter(\.isEnabled).count, 2)
        model.showAutoplaySearchText = "tech"
        XCTAssertEqual(model.visibleShowAutoplayRows.map(\.showName), ["Tech Talk"])
        XCTAssertEqual(model.showAutoplaySummaryText, "Showing 1 of 2 shows autoplay")
        model.showAutoplaySearchText = ""
        XCTAssertEqual(model.disableAllShowAutoplay(), 2)
        XCTAssertFalse(model.canDisableAllShowAutoplay)
        XCTAssertEqual(store.loadShowAutoplay().rules, [])
    }

    func testCurrentShowToggleTurnsAutoplayOnAndOffFromThePlayerBar() {
        let model = makeModel()
        model.playFromLibrary(trackID: tech.id)
        XCTAssertEqual(model.currentShowAutoplayToggleTitle, "Autoplay Tech Talk")
        XCTAssertTrue(model.toggleCurrentShowAutoplay())
        XCTAssertEqual(model.currentShowAutoplayToggleTitle, "Stop Autoplay for Tech Talk")
        XCTAssertTrue(model.toggleCurrentShowAutoplay())
        XCTAssertFalse(model.isShowAutoplayEnabled(showKey: techKey))
    }

    func testCorruptedLibraryFileIsNotOverwrittenByAutoplayChanges() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let broken = Data("{not json".utf8)
        try broken.write(to: url)
        let fileStore = FileLibraryStore(fileURL: url)
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(controller: controller, libraryStore: fileStore)
        XCTAssertNotNil(fileStore.corruptionBackupURL)
        model.showAutoplay = ShowAutoplaySettings(
            rules: [ShowAutoplayRule(showKey: dailyKey, showName: "Daily News")],
            continuesAcrossFollowedShows: true
        )
        model.persistShowAutoplay()
        model.setShowAutoplayContinuesAcrossFollowedShows(false)
        XCTAssertEqual(try Data(contentsOf: url), broken)
    }
}
