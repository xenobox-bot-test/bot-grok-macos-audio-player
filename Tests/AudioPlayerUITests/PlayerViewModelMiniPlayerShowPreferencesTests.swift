import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerShowPreferencesTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var nextEpisode: AudioTrack!
    private var otherShow: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        nextEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode2.m4a"), title: "Episode 2", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        otherShow = AudioTrack(url: URL(fileURLWithPath: "/lib/news.m4a"), title: "News", artist: "Host B", album: "Morning News", duration: 300, kind: .podcast)
        plain = AudioTrack(url: URL(fileURLWithPath: "/lib/plain.mp3"), title: "Plain", duration: 300, kind: .music)
        let tracks: [AudioTrack] = [episode, nextEpisode, otherShow, plain]
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: episode.id),
            engine: engine
        )
        model = PlayerViewModel(library: tracks, controller: controller)
    }

    func testShowPreferencesStartWithDefaultsAndTheShowBadge() {
        XCTAssertTrue(model.canEditMiniPlayerShowPreferences)
        XCTAssertEqual(model.miniPlayerShowPreferencesTitle, "Daily Show Preferences")
        XCTAssertEqual(model.miniPlayerShowPreferencesBadgeText, "Show")
        XCTAssertFalse(model.miniPlayerShowPreferencesIsHighlighted)
        XCTAssertEqual(model.miniPlayerShowPreferencesSummaryText, "Daily Show uses the default settings for every preference")
        XCTAssertEqual(model.miniPlayerShowPreferencesRememberedCount, 0)
        XCTAssertNil(model.miniPlayerShowPreferencesStatusText)
        XCTAssertNil(model.miniPlayerShowPreferencesUnavailableText)
        XCTAssertFalse(model.canResetMiniPlayerShowPreferences)
    }

    func testChoosingASpeedForTheShowRemembersItAndFollowsTheNextEpisodeOfTheSameShow() {
        XCTAssertTrue(model.chooseMiniPlayerShowPreferencesSpeed(1.5))
        XCTAssertEqual(model.rate.value, 1.5)
        XCTAssertEqual(model.rememberedShowSpeedForCurrentTrack?.value, 1.5)
        XCTAssertTrue(model.isMiniPlayerShowPreferencesSpeedSelected(1.5))
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show now plays at 1.5x")
        XCTAssertEqual(model.miniPlayerShowPreferencesBadgeText, "Show 1")
        XCTAssertEqual(model.miniPlayerShowPreferencesSpeedText, "1.5x, remembered for this show")
        XCTAssertFalse(model.chooseMiniPlayerShowPreferencesSpeed(1.5))
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show already remembers 1.5x")
        XCTAssertTrue(model.playFromLibrary(trackID: nextEpisode.id))
        XCTAssertEqual(model.rate.value, 1.5)
        XCTAssertNil(model.miniPlayerShowPreferencesStatusText)
        XCTAssertTrue(model.useDefaultSpeedForMiniPlayerShowPreferences())
        XCTAssertNil(model.rememberedShowSpeedForCurrentTrack)
        XCTAssertEqual(model.miniPlayerShowPreferencesBadgeText, "Show")
        XCTAssertFalse(model.useDefaultSpeedForMiniPlayerShowPreferences())
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show already uses the default speed")
    }

    func testIntroAndOutroPresetsAreSavedForTheShowAndOverlappingOnesAreRejected() {
        XCTAssertTrue(model.setMiniPlayerShowPreferencesIntro(30))
        XCTAssertEqual(model.currentShowIntroSeconds, 30)
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show now skips the first 0:30")
        XCTAssertTrue(model.isMiniPlayerShowPreferencesIntroSelected(30))
        XCTAssertTrue(model.setMiniPlayerShowPreferencesOutro(60))
        XCTAssertEqual(model.currentShowOutroSeconds, 60)
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show now skips the last 1:00")
        XCTAssertEqual(model.miniPlayerShowPreferencesTrimText, "Skips intro 0:30, outro 1:00")
        XCTAssertFalse(model.setMiniPlayerShowPreferencesIntro(30))
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show already uses that intro and outro skip")
        XCTAssertFalse(model.setMiniPlayerShowPreferencesIntro(250))
        XCTAssertEqual(model.currentShowIntroSeconds, 30)
        XCTAssertTrue(model.miniPlayerShowPreferencesStatusText?.contains("would overlap the outro skip") ?? false)
        XCTAssertTrue(model.setMiniPlayerShowPreferencesIntro(0))
        XCTAssertEqual(model.currentShowIntroSeconds, 0)
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show no longer skips its intro")
        XCTAssertEqual(model.miniPlayerShowPreferencesRememberedCount, 1)
    }

    func testSkipSilenceAndSkipIntervalsCanBeRememberedAndReturnedToDefaults() {
        XCTAssertTrue(model.setMiniPlayerShowPreferencesSilence(true))
        XCTAssertTrue(model.isSilenceSkippingEnabled)
        XCTAssertTrue(model.currentShowHasRememberedSilenceSkipping)
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show now keeps skip silence on")
        XCTAssertFalse(model.setMiniPlayerShowPreferencesSilence(true))
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show already remembers skip silence on")
        XCTAssertTrue(model.setMiniPlayerShowPreferencesBackwardSkip(10))
        XCTAssertEqual(model.backwardSkipSeconds, 10)
        XCTAssertEqual(model.forwardSkipSeconds, 15)
        XCTAssertTrue(model.isMiniPlayerShowPreferencesBackwardSkipSelected(10))
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show now skips back 10s and forward 15s")
        XCTAssertTrue(model.setMiniPlayerShowPreferencesForwardSkip(30))
        XCTAssertEqual(model.forwardSkipSeconds, 30)
        XCTAssertEqual(model.miniPlayerShowPreferencesSkipIntervalsText, "Back 10s, forward 30s, remembered for this show")
        XCTAssertEqual(model.miniPlayerShowPreferencesRememberedCount, 2)
        XCTAssertTrue(model.useDefaultSkipIntervalsForMiniPlayerShowPreferences())
        XCTAssertFalse(model.currentShowHasRememberedSkipIntervals)
        XCTAssertEqual(model.backwardSkipSeconds, 15)
        XCTAssertTrue(model.useDefaultSilenceForMiniPlayerShowPreferences())
        XCTAssertFalse(model.currentShowHasRememberedSilenceSkipping)
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show is back to the default skip silence")
    }

    func testVolumePresetIsRememberedForTheShowAndUseDefaultRestoresIt() {
        XCTAssertTrue(model.chooseMiniPlayerShowPreferencesVolume(.half))
        XCTAssertEqual(model.volume, 0.5)
        XCTAssertEqual(model.rememberedShowVolumeForCurrentTrack, 0.5)
        XCTAssertTrue(model.isMiniPlayerShowPreferencesVolumeSelected(.half))
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show now plays at 50% volume")
        XCTAssertEqual(model.miniPlayerShowPreferencesVolumeText, "50%, remembered for this show")
        XCTAssertFalse(model.chooseMiniPlayerShowPreferencesVolume(.half))
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show already remembers 50% volume")
        XCTAssertTrue(model.useDefaultVolumeForMiniPlayerShowPreferences())
        XCTAssertNil(model.rememberedShowVolumeForCurrentTrack)
        XCTAssertFalse(model.useDefaultVolumeForMiniPlayerShowPreferences())
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show already uses the default volume")
    }

    func testRememberCurrentSettingsSavesSpeedSilenceSkipsAndVolumeTogetherAndResetAllClearsThem() {
        model.setRate(1.25)
        model.setVolume(0.75)
        model.setBackwardSkipSeconds(30)
        XCTAssertTrue(model.canRememberCurrentSettingsForMiniPlayerShowPreferences)
        XCTAssertTrue(model.rememberCurrentSettingsForMiniPlayerShowPreferences())
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Remembered 4 current settings for Daily Show")
        XCTAssertEqual(model.rememberedShowSpeedForCurrentTrack?.value, 1.25)
        XCTAssertEqual(model.rememberedShowVolumeForCurrentTrack, 0.75)
        XCTAssertTrue(model.currentShowHasRememberedSkipIntervals)
        XCTAssertTrue(model.currentShowHasRememberedSilenceSkipping)
        XCTAssertEqual(model.miniPlayerShowPreferencesBadgeText, "Show 4")
        XCTAssertFalse(model.rememberCurrentSettingsForMiniPlayerShowPreferences())
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show already remembers the current settings")
        XCTAssertTrue(model.setMiniPlayerShowPreferencesOutro(45))
        XCTAssertTrue(model.canResetMiniPlayerShowPreferences)
        XCTAssertTrue(model.resetMiniPlayerShowPreferences())
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Reset 5 preferences for Daily Show to the defaults")
        XCTAssertEqual(model.miniPlayerShowPreferencesRememberedCount, 0)
        XCTAssertFalse(model.resetMiniPlayerShowPreferences())
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "Daily Show already uses the default settings")
    }

    func testPreferencesStaySeparatePerShowAndTracksWithoutAShowCannotBeEdited() {
        XCTAssertTrue(model.chooseMiniPlayerShowPreferencesSpeed(1.75))
        XCTAssertTrue(model.playFromLibrary(trackID: otherShow.id))
        XCTAssertEqual(model.miniPlayerShowPreferencesTitle, "Morning News Preferences")
        XCTAssertEqual(model.miniPlayerShowPreferencesBadgeText, "Show")
        XCTAssertNil(model.rememberedShowSpeedForCurrentTrack)
        XCTAssertTrue(model.playFromLibrary(trackID: plain.id))
        XCTAssertFalse(model.canEditMiniPlayerShowPreferences)
        XCTAssertEqual(model.miniPlayerShowPreferencesUnavailableText, "This track does not belong to a show")
        XCTAssertFalse(model.chooseMiniPlayerShowPreferencesSpeed(1.5))
        XCTAssertEqual(model.miniPlayerShowPreferencesStatusText, "This track does not belong to a show")
        XCTAssertFalse(model.resetMiniPlayerShowPreferences())
        XCTAssertFalse(model.rememberCurrentSettingsForMiniPlayerShowPreferences())
        model.dismissMiniPlayerShowPreferencesStatus()
        XCTAssertNil(model.miniPlayerShowPreferencesStatusText)
    }
}
