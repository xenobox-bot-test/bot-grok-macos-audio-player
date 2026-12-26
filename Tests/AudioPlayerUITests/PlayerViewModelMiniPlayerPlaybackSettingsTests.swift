import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class MiniPlayerPlaybackSettingsStubEngine: AudioEngine {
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
final class PlayerViewModelMiniPlayerPlaybackSettingsTests: XCTestCase {
    private var episode: AudioTrack!
    private var otherEpisode: AudioTrack!
    private var song: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", album: "Daily Show", duration: 240, kind: .podcast)
        otherEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Other", album: "Weekly Show", duration: 240, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.m4a"), title: "Song", duration: 200, kind: .music)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, otherEpisode, song], currentTrackID: episode.id),
            engine: MiniPlayerPlaybackSettingsStubEngine()
        )
        model = PlayerViewModel(library: [episode, otherEpisode, song], controller: controller)
        model.selectQueueTrack(id: episode.id)
        model.setRate(1.0)
        model.setSilenceSkipping(enabled: false)
    }

    func testChoosingAPresetChangesTheSpeedAndShowsAStatus() {
        XCTAssertTrue(model.chooseMiniPlayerSpeed(1.5))
        XCTAssertEqual(model.rate.value, 1.5)
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Speed set to 1.5x from the Mini Player")
        XCTAssertEqual(model.miniPlayerSpeedChoices.filter(\.isSelected).map(\.rate), [1.5])
        XCTAssertEqual(model.miniPlayerPlaybackSettingsBadgeText, "1.5x")
        XCTAssertTrue(model.miniPlayerPlaybackSettingsIsHighlighted)
    }

    func testChoosingTheCurrentSpeedReportsThatItIsAlreadySet() {
        XCTAssertFalse(model.chooseMiniPlayerSpeed(1.0))
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Speed is already 1.0x")
    }

    func testFasterAndSlowerStepThroughTheBuiltInSpeeds() {
        XCTAssertTrue(model.makeMiniPlayerFaster())
        XCTAssertEqual(model.rate.value, 1.25)
        XCTAssertTrue(model.makeMiniPlayerFaster())
        XCTAssertEqual(model.rate.value, 1.5)
        XCTAssertTrue(model.makeMiniPlayerSlower())
        XCTAssertEqual(model.rate.value, 1.25)
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Speed set to 1.25x from the Mini Player")
    }

    func testStepsFromASpeedBetweenBuiltInStepsSnapToTheNeighboringStep() {
        model.setRate(1.1)
        XCTAssertTrue(model.makeMiniPlayerFaster())
        XCTAssertEqual(model.rate.value, 1.25)
        model.setRate(1.1)
        XCTAssertTrue(model.makeMiniPlayerSlower())
        XCTAssertEqual(model.rate.value, 1.0)
    }

    func testSlowerAtTheMinimumAndFasterAtTheMaximumReportTheLimit() {
        model.setRate(0.5)
        XCTAssertFalse(model.canMakeMiniPlayerSlower)
        XCTAssertFalse(model.makeMiniPlayerSlower())
        XCTAssertEqual(model.rate.value, 0.5)
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Already at the slowest speed, 0.5x")
        model.setRate(2.0)
        XCTAssertFalse(model.canMakeMiniPlayerFaster)
        XCTAssertFalse(model.makeMiniPlayerFaster())
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Already at the fastest speed, 2.0x")
    }

    func testResetReturnsToNormalSpeed() {
        model.chooseMiniPlayerSpeed(1.75)
        XCTAssertTrue(model.canResetMiniPlayerSpeed)
        XCTAssertTrue(model.resetMiniPlayerSpeed())
        XCTAssertEqual(model.rate.value, 1.0)
        XCTAssertFalse(model.canResetMiniPlayerSpeed)
        XCTAssertFalse(model.resetMiniPlayerSpeed())
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Speed is already 1.0x")
    }

    func testSilenceSkipToggleUpdatesTheBadgeAndStatus() {
        XCTAssertTrue(model.setMiniPlayerSilenceSkipping(true))
        XCTAssertTrue(model.isSilenceSkippingEnabled)
        XCTAssertEqual(model.miniPlayerPlaybackSettingsBadgeText, "1.0x Skip")
        XCTAssertTrue(model.miniPlayerPlaybackSettingsIsHighlighted)
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Skip Silence turned on from the Mini Player")
        XCTAssertFalse(model.setMiniPlayerSilenceSkipping(true))
        XCTAssertTrue(model.setMiniPlayerSilenceSkipping(false))
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Skip Silence turned off from the Mini Player")
        XCTAssertEqual(model.miniPlayerPlaybackSettingsBadgeText, "1.0x")
    }

    func testSpeedStatusDisappearsWhenTheSpeedChangesElsewhere() {
        model.chooseMiniPlayerSpeed(1.5)
        model.setRate(1.25)
        XCTAssertNil(model.miniPlayerPlaybackSettingsStatusText)
    }

    func testSilenceStatusDisappearsWhenSilenceSkipChangesElsewhere() {
        model.setMiniPlayerSilenceSkipping(true)
        model.setSilenceSkipping(enabled: false)
        XCTAssertNil(model.miniPlayerPlaybackSettingsStatusText)
    }

    func testDismissingTheStatusHidesIt() {
        model.chooseMiniPlayerSpeed(1.25)
        XCTAssertNotNil(model.miniPlayerPlaybackSettingsStatusText)
        model.dismissMiniPlayerPlaybackSettingsStatus()
        XCTAssertNil(model.miniPlayerPlaybackSettingsStatusText)
    }

    func testRememberingTheSpeedForTheShowStoresIt() {
        model.chooseMiniPlayerSpeed(1.5)
        XCTAssertEqual(model.miniPlayerRememberSpeedTitle, "Remember 1.5x for Daily Show")
        XCTAssertTrue(model.canRememberMiniPlayerSpeedForShow)
        XCTAssertTrue(model.rememberMiniPlayerSpeedForShow())
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Daily Show will play at 1.5x from now on")
        XCTAssertEqual(model.miniPlayerRememberedShowSpeedNote, "Daily Show remembers 1.5x")
        XCTAssertFalse(model.canRememberMiniPlayerSpeedForShow)
    }

    func testSpeedStatusDisappearsAfterSwitchingToAnotherTrackAtTheSameSpeed() {
        model.chooseMiniPlayerSpeed(1.5)
        XCTAssertNotNil(model.miniPlayerPlaybackSettingsStatusText)
        model.selectQueueTrack(id: otherEpisode.id)
        model.setRate(1.5)
        XCTAssertEqual(model.rate.value, 1.5, accuracy: 0.001)
        XCTAssertNil(model.miniPlayerPlaybackSettingsStatusText)
    }

    func testRememberedShowSpeedStatusDoesNotFollowToAnotherShowAtTheSameSpeed() {
        model.chooseMiniPlayerSpeed(1.5)
        XCTAssertTrue(model.rememberMiniPlayerSpeedForShow())
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Daily Show will play at 1.5x from now on")
        model.selectQueueTrack(id: otherEpisode.id)
        model.setRate(1.5)
        XCTAssertNil(model.miniPlayerPlaybackSettingsStatusText)
    }

    func testSilenceSkipStatusDisappearsAfterSwitchingTracksWithTheSameSetting() {
        model.setMiniPlayerSilenceSkipping(true)
        XCTAssertNotNil(model.miniPlayerPlaybackSettingsStatusText)
        model.selectQueueTrack(id: song.id)
        model.setSilenceSkipping(enabled: true)
        XCTAssertTrue(model.isSilenceSkippingEnabled)
        XCTAssertNil(model.miniPlayerPlaybackSettingsStatusText)
    }

    func testStatusStaysVisibleWhileTheSameTrackKeepsPlaying() {
        model.chooseMiniPlayerSpeed(1.25)
        model.selectQueueTrack(id: episode.id)
        XCTAssertEqual(model.miniPlayerPlaybackSettingsStatusText, "Speed set to 1.25x from the Mini Player")
    }

    func testButtonHelpReflectsSpeedAndSilenceSkip() {
        model.chooseMiniPlayerSpeed(1.25)
        model.setMiniPlayerSilenceSkipping(true)
        XCTAssertEqual(model.miniPlayerPlaybackSettingsButtonHelp, "Playback Settings, 1.25x, Skip Silence on")
    }
}
