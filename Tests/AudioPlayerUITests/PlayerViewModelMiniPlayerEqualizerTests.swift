import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class MiniPlayerEqualizerStubEngine: AudioEngine {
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
final class PlayerViewModelMiniPlayerEqualizerTests: XCTestCase {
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
            engine: MiniPlayerEqualizerStubEngine()
        )
        model = PlayerViewModel(library: [episode, otherEpisode, song], controller: controller)
        model.selectQueueTrack(id: episode.id)
        model.setAudioEQEnabled(true)
        model.selectGlobalAudioEQPreset(id: AudioEQPreset.flat.id)
    }

    func testChoosingAPresetChangesTheDefaultEQAndShowsAStatus() {
        XCTAssertTrue(model.chooseMiniPlayerEQPreset(AudioEQPreset.bassBoost.id))
        XCTAssertEqual(model.miniPlayerEqualizerPreset.id, AudioEQPreset.bassBoost.id)
        XCTAssertEqual(model.selectedGlobalAudioEQPreset.id, AudioEQPreset.bassBoost.id)
        XCTAssertEqual(model.miniPlayerEqualizerBadgeText, "Bass Boost")
        XCTAssertTrue(model.miniPlayerEqualizerIsHighlighted)
        XCTAssertEqual(model.miniPlayerEqualizerStatusText, "EQ set to Bass Boost from the Mini Player")
        XCTAssertEqual(model.miniPlayerEQChoices.filter(\.isSelected).map(\.name), ["Bass Boost"])
    }

    func testChoosingTheCurrentPresetReportsThatItIsAlreadySet() {
        XCTAssertFalse(model.chooseMiniPlayerEQPreset(AudioEQPreset.flat.id))
        XCTAssertEqual(model.miniPlayerEqualizerStatusText, "EQ is already Flat")
    }

    func testChoosingAPresetTurnsTheEqualizerBackOn() {
        model.setAudioEQEnabled(false)
        XCTAssertEqual(model.miniPlayerEqualizerBadgeText, "EQ Off")
        XCTAssertTrue(model.chooseMiniPlayerEQPreset(AudioEQPreset.lateNight.id))
        XCTAssertTrue(model.isMiniPlayerEqualizerEnabled)
        XCTAssertEqual(model.miniPlayerEqualizerBadgeText, "Late Night")
    }

    func testEqualizerToggleBypassesAndRestoresThePreset() {
        model.chooseMiniPlayerEQPreset(AudioEQPreset.trebleLift.id)
        XCTAssertTrue(model.setMiniPlayerEqualizerEnabled(false))
        XCTAssertFalse(model.isMiniPlayerEqualizerEnabled)
        XCTAssertEqual(model.miniPlayerEqualizerCurrentPresetText, "Off")
        XCTAssertEqual(model.miniPlayerEqualizerStatusText, "Equalizer turned off from the Mini Player")
        XCTAssertFalse(model.setMiniPlayerEqualizerEnabled(false))
        XCTAssertTrue(model.setMiniPlayerEqualizerEnabled(true))
        XCTAssertEqual(model.miniPlayerEqualizerBadgeText, "Treble Lift")
        XCTAssertEqual(model.miniPlayerEqualizerStatusText, "Equalizer turned on from the Mini Player")
    }

    func testTurningOnVoiceBoostFromFlatCreatesAVoiceBoostPresetWithTheSameBands() {
        XCTAssertFalse(model.isMiniPlayerVoiceBoostOn)
        XCTAssertTrue(model.setMiniPlayerVoiceBoost(true))
        let preset = model.miniPlayerEqualizerPreset
        XCTAssertTrue(preset.voiceBoostEnabled)
        XCTAssertFalse(preset.isBuiltIn)
        XCTAssertEqual(preset.name, "Flat Voice Boost")
        XCTAssertEqual(preset.bands, AudioEQPreset.flat.bands)
        XCTAssertTrue(model.isMiniPlayerVoiceBoostOn)
        XCTAssertEqual(model.miniPlayerEqualizerStatusText, "Voice Boost turned on with Flat Voice Boost")
        XCTAssertFalse(model.setMiniPlayerVoiceBoost(true))
    }

    func testTurningOffVoiceBoostOnABuiltInPresetKeepsItsBands() {
        model.chooseMiniPlayerEQPreset(AudioEQPreset.voiceClarity.id)
        XCTAssertTrue(model.isMiniPlayerVoiceBoostOn)
        XCTAssertTrue(model.setMiniPlayerVoiceBoost(false))
        let preset = model.miniPlayerEqualizerPreset
        XCTAssertFalse(preset.voiceBoostEnabled)
        XCTAssertEqual(preset.bands, AudioEQPreset.voiceClarity.bands)
        XCTAssertEqual(preset.name, "Voice Clarity No Voice Boost")
        XCTAssertFalse(model.isMiniPlayerVoiceBoostOn)
    }

    func testTurningVoiceBoostBackOnACustomPresetRestoresItInPlace() {
        model.chooseMiniPlayerEQPreset(AudioEQPreset.voiceClarity.id)
        model.setMiniPlayerVoiceBoost(false)
        let custom = model.miniPlayerEqualizerPreset
        let count = model.allAudioEQPresets.count
        XCTAssertTrue(model.setMiniPlayerVoiceBoost(true))
        XCTAssertEqual(model.miniPlayerEqualizerPreset.id, custom.id)
        XCTAssertTrue(model.miniPlayerEqualizerPreset.voiceBoostEnabled)
        XCTAssertEqual(model.allAudioEQPresets.count, count)
    }

    func testTurningOnVoiceBoostOnABuiltInPresetReusesAnExistingMatchingPreset() {
        model.chooseMiniPlayerEQPreset(AudioEQPreset.bassBoost.id)
        model.setMiniPlayerVoiceBoost(true)
        let variant = model.miniPlayerEqualizerPreset
        XCTAssertEqual(variant.name, "Bass Boost Voice Boost")
        model.chooseMiniPlayerEQPreset(AudioEQPreset.bassBoost.id)
        let count = model.allAudioEQPresets.count
        XCTAssertTrue(model.setMiniPlayerVoiceBoost(true))
        XCTAssertEqual(model.miniPlayerEqualizerPreset.id, variant.id)
        XCTAssertEqual(model.allAudioEQPresets.count, count)
    }

    func testTurningVoiceBoostOffOnACustomPresetUpdatesItInPlace() {
        let custom = model.createCustomAudioEQPreset(name: "Commute", bands: AudioEQPreset.bassBoost.bands, voiceBoostEnabled: true)!
        XCTAssertEqual(model.miniPlayerEqualizerPreset.id, custom.id)
        XCTAssertTrue(model.setMiniPlayerVoiceBoost(false))
        XCTAssertEqual(model.miniPlayerEqualizerPreset.id, custom.id)
        XCTAssertFalse(model.miniPlayerEqualizerPreset.voiceBoostEnabled)
        XCTAssertEqual(model.miniPlayerEqualizerPreset.bands, AudioEQPreset.bassBoost.bands)
    }

    func testRememberingTheEQForTheShowMakesLaterChoicesFollowThatShow() {
        model.chooseMiniPlayerEQPreset(AudioEQPreset.podcastDeMud.id)
        XCTAssertTrue(model.rememberMiniPlayerEQForShow())
        XCTAssertTrue(model.currentShowHasRememberedMiniPlayerEQ)
        XCTAssertEqual(model.miniPlayerEqualizerStatusText, "Daily Show will use Podcast De-Mud from now on")
        XCTAssertEqual(model.miniPlayerEqualizerSourceNote, "Using the EQ remembered for Daily Show")
        XCTAssertTrue(model.chooseMiniPlayerEQPreset(AudioEQPreset.lateNight.id))
        XCTAssertEqual(model.miniPlayerEqualizerStatusText, "Daily Show now uses Late Night")
        XCTAssertEqual(model.selectedGlobalAudioEQPreset.id, AudioEQPreset.podcastDeMud.id)
        model.selectQueueTrack(id: otherEpisode.id)
        XCTAssertEqual(model.miniPlayerEqualizerPreset.id, AudioEQPreset.podcastDeMud.id)
        XCTAssertFalse(model.currentShowHasRememberedMiniPlayerEQ)
        model.selectQueueTrack(id: episode.id)
        XCTAssertEqual(model.miniPlayerEqualizerPreset.id, AudioEQPreset.lateNight.id)
    }

    func testForgettingTheShowEQReturnsToTheDefaultEQ() {
        model.chooseMiniPlayerEQPreset(AudioEQPreset.bassBoost.id)
        model.rememberMiniPlayerEQForShow()
        model.chooseMiniPlayerEQPreset(AudioEQPreset.lateNight.id)
        XCTAssertTrue(model.forgetMiniPlayerEQForShow())
        XCTAssertFalse(model.currentShowHasRememberedMiniPlayerEQ)
        XCTAssertEqual(model.miniPlayerEqualizerPreset.id, AudioEQPreset.bassBoost.id)
        XCTAssertEqual(model.miniPlayerEqualizerStatusText, "Daily Show uses the default EQ again, Bass Boost")
        XCTAssertFalse(model.forgetMiniPlayerEQForShow())
    }

    func testRememberingTheEQForATrackWithoutAShowIsRejected() {
        model.selectQueueTrack(id: song.id)
        XCTAssertNil(model.currentShowKey)
        XCTAssertFalse(model.canRememberMiniPlayerEQForShow)
        XCTAssertFalse(model.rememberMiniPlayerEQForShow())
        XCTAssertEqual(model.miniPlayerEqualizerStatusText, "Play an episode that belongs to a show to remember its EQ")
    }

    func testStatusDisappearsWhenTheEQChangesElsewhereOrTheTrackChanges() {
        model.chooseMiniPlayerEQPreset(AudioEQPreset.bassBoost.id)
        XCTAssertNotNil(model.miniPlayerEqualizerStatusText)
        model.selectGlobalAudioEQPreset(id: AudioEQPreset.lateNight.id)
        XCTAssertNil(model.miniPlayerEqualizerStatusText)
        model.chooseMiniPlayerEQPreset(AudioEQPreset.bassBoost.id)
        XCTAssertNotNil(model.miniPlayerEqualizerStatusText)
        model.selectQueueTrack(id: otherEpisode.id)
        XCTAssertNil(model.miniPlayerEqualizerStatusText)
    }

    func testDismissingTheStatusHidesIt() {
        model.chooseMiniPlayerEQPreset(AudioEQPreset.bassBoost.id)
        XCTAssertNotNil(model.miniPlayerEqualizerStatusText)
        model.dismissMiniPlayerEqualizerStatus()
        XCTAssertNil(model.miniPlayerEqualizerStatusText)
    }

    func testButtonHelpReflectsThePresetAndVoiceBoost() {
        XCTAssertEqual(model.miniPlayerEqualizerButtonHelp, "Equalizer, Flat, Voice Boost off")
        model.chooseMiniPlayerEQPreset(AudioEQPreset.voiceClarity.id)
        XCTAssertEqual(model.miniPlayerEqualizerButtonHelp, "Equalizer, Voice Clarity, Voice Boost on")
        model.setMiniPlayerEqualizerEnabled(false)
        XCTAssertEqual(model.miniPlayerEqualizerButtonHelp, "Equalizer, off")
    }
}
