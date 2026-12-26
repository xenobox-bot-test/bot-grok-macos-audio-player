import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerAudioOutputBalanceTests: XCTestCase {
    private let speakers = AudioOutputDevice(id: 1, uid: "builtin-speakers", name: "MacBook Pro Speakers", transport: .builtIn, outputChannelCount: 2, isSystemDefault: true)
    private let headphones = AudioOutputDevice(id: 2, uid: "usb-headphones", name: "USB Headphones", transport: .usb, outputChannelCount: 2)
    private let airpods = AudioOutputDevice(id: 3, uid: "airpods", name: "AirPods Pro", transport: .bluetooth, outputChannelCount: 2)

    private var lister: StubOutputDeviceLister!
    private var engine: RecordingOutputEngine!
    private var episode: AudioTrack!
    private var nextEpisode: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        lister = StubOutputDeviceLister()
        lister.devices = [headphones, speakers, airpods]
        lister.defaultUID = "builtin-speakers"
        engine = RecordingOutputEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        nextEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode2.m4a"), title: "Episode 2", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        let tracks: [AudioTrack] = [episode, nextEpisode]
        let controller = PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: episode.id), engine: engine)
        model = PlayerViewModel(
            library: tracks,
            controller: controller,
            audioOutputPreferencesStore: InMemoryAudioOutputPreferencesStore(),
            audioOutputDeviceLister: lister,
            audioOutputDeviceObserver: lister
        )
    }

    func testAudioButtonStartsIdleOnTheSystemDefault() {
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceBadgeText, "Audio")
        XCTAssertFalse(model.miniPlayerAudioOutputBalanceIsHighlighted)
        XCTAssertTrue(model.followsSystemDefaultOutput)
        XCTAssertEqual(model.miniPlayerOutputDevices.map(\.uid), ["builtin-speakers", "airpods", "usb-headphones"])
        XCTAssertNil(model.miniPlayerOutputUnavailableText)
        XCTAssertNil(model.miniPlayerAudioOutputBalanceStatusText)
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceSummaryText, "Volume 100%, balance Center")
    }

    func testChoosingHeadphonesSwitchesTheOutputAndShowsItInTheBadge() {
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.selectMiniPlayerOutputDevice(uid: "usb-headphones"))
        XCTAssertTrue(model.isMiniPlayerOutputDeviceSelected(headphones))
        XCTAssertFalse(model.followsSystemDefaultOutput)
        XCTAssertEqual(engine.outputDeviceUID, "usb-headphones")
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Output switched to USB Headphones")
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceBadgeText, "USB Headphones")
        XCTAssertTrue(model.miniPlayerAudioOutputBalanceIsHighlighted)
        XCTAssertFalse(model.selectMiniPlayerOutputDevice(uid: "usb-headphones"))
    }

    func testReturningToTheSystemDefaultClearsTheChosenDevice() {
        XCTAssertTrue(model.selectMiniPlayerOutputDevice(uid: "airpods"))
        XCTAssertTrue(model.useSystemDefaultMiniPlayerOutput())
        XCTAssertTrue(model.followsSystemDefaultOutput)
        XCTAssertNil(engine.outputDeviceUID)
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Output follows the system default")
        XCTAssertFalse(model.useSystemDefaultMiniPlayerOutput())
    }

    func testChoosingADeviceThatDisappearedReportsItWithoutChangingTheOutput() {
        XCTAssertFalse(model.selectMiniPlayerOutputDevice(uid: "gone"))
        XCTAssertTrue(model.followsSystemDefaultOutput)
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "That output device is no longer available")
    }

    func testRefreshPicksUpANewlyConnectedDevice() {
        let display = AudioOutputDevice(id: 4, uid: "hdmi-display", name: "Studio Display", transport: .hdmi, outputChannelCount: 2)
        lister.devices = [headphones, speakers, airpods, display]
        XCTAssertTrue(model.refreshMiniPlayerOutputDevices())
        XCTAssertTrue(model.miniPlayerOutputDevices.contains(display))
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Output device list refreshed")
    }

    func testUnpluggingTheChosenDeviceShowsTheFallbackInTheBadge() {
        XCTAssertTrue(model.selectMiniPlayerOutputDevice(uid: "usb-headphones"))
        lister.simulateDeviceChange(devices: [speakers, airpods], defaultUID: "builtin-speakers")
        XCTAssertTrue(model.isAudioOutputFallingBack)
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceBadgeText, "USB Headphones missing")
        XCTAssertNil(model.miniPlayerAudioOutputBalanceStatusText)
    }

    func testVolumePresetsSetTheVolumeAndUnmute() {
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.applyMiniPlayerVolumePreset(.half))
        XCTAssertEqual(model.volume, 0.5, accuracy: 0.001)
        XCTAssertTrue(model.isMiniPlayerVolumePresetSelected(.half))
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Volume set to 50%")
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceBadgeText, "50%")
        XCTAssertFalse(model.applyMiniPlayerVolumePreset(.half))
        _ = model.toggleMiniPlayerMute()
        XCTAssertTrue(model.isMuted)
        XCTAssertEqual(model.miniPlayerMuteButtonTitle, "Unmute")
        XCTAssertTrue(model.applyMiniPlayerVolumePreset(.quarter))
        XCTAssertFalse(model.isMuted)
        XCTAssertEqual(model.volume, 0.25, accuracy: 0.001)
    }

    func testMuteToggleReportsMutedAndUnmuted() {
        XCTAssertTrue(model.toggleMiniPlayerMute())
        XCTAssertTrue(model.isMuted)
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Playback is muted")
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceBadgeText, "Muted")
        XCTAssertFalse(model.toggleMiniPlayerMute())
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Playback is unmuted")
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceBadgeText, "Audio")
    }

    func testBalancePresetsNudgesAndSliderMoveTheStereoBalance() {
        XCTAssertTrue(model.applyMiniPlayerBalancePreset(.left))
        XCTAssertEqual(model.stereoBalance, -0.5, accuracy: 0.001)
        XCTAssertTrue(model.isMiniPlayerBalancePresetSelected(.left))
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Stereo balance moved to Left 50%")
        XCTAssertTrue(model.nudgeMiniPlayerBalanceLeft())
        XCTAssertEqual(model.stereoBalance, -0.6, accuracy: 0.001)
        XCTAssertTrue(model.nudgeMiniPlayerBalanceRight())
        XCTAssertEqual(model.stereoBalance, -0.5, accuracy: 0.001)
        model.setMiniPlayerStereoBalanceFromSlider(0.3)
        XCTAssertEqual(model.stereoBalance, 0.3, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Stereo balance moved to Right 30%")
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceBadgeText, "Right 30%")
        XCTAssertTrue(model.applyMiniPlayerBalancePreset(.center))
        XCTAssertEqual(model.stereoBalance, 0, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Stereo balance is centered")
        XCTAssertFalse(model.applyMiniPlayerBalancePreset(.center))
    }

    func testBalanceNudgeStopsAtTheEdges() {
        model.setStereoBalance(-1)
        XCTAssertFalse(model.canMoveStereoBalanceLeft)
        XCTAssertFalse(model.nudgeMiniPlayerBalanceLeft())
        model.setStereoBalance(1)
        XCTAssertFalse(model.nudgeMiniPlayerBalanceRight())
    }

    func testStatusClearsWhenTheTrackChangesOrTheBalanceChangesElsewhere() {
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.applyMiniPlayerBalancePreset(.right))
        XCTAssertEqual(model.miniPlayerAudioOutputBalanceStatusText, "Stereo balance moved to Right 50%")
        model.centerStereoBalance()
        XCTAssertNil(model.miniPlayerAudioOutputBalanceStatusText)
        XCTAssertTrue(model.applyMiniPlayerVolumePreset(.threeQuarters))
        XCTAssertNotNil(model.miniPlayerAudioOutputBalanceStatusText)
        XCTAssertTrue(model.playFromLibrary(trackID: nextEpisode.id))
        XCTAssertNil(model.miniPlayerAudioOutputBalanceStatusText)
    }

    func testDismissingTheStatusHidesIt() {
        XCTAssertTrue(model.applyMiniPlayerVolumePreset(.quarter))
        XCTAssertNotNil(model.miniPlayerAudioOutputBalanceStatusText)
        model.dismissMiniPlayerAudioOutputBalanceStatus()
        XCTAssertNil(model.miniPlayerAudioOutputBalanceStatusText)
    }

    func testWithoutAnOutputDeviceListerTheOutputControlsSayTheyAreUnavailable() {
        let tracks: [AudioTrack] = [episode]
        let plain = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: episode.id), engine: RecordingOutputEngine())
        )
        XCTAssertFalse(plain.miniPlayerAudioOutputAvailable)
        XCTAssertFalse(plain.canRefreshMiniPlayerOutputDevices)
        XCTAssertEqual(plain.miniPlayerOutputUnavailableText, "Output device selection is unavailable")
        XCTAssertFalse(plain.refreshMiniPlayerOutputDevices())
        XCTAssertEqual(plain.miniPlayerAudioOutputBalanceStatusText, "Output device selection is unavailable")
        XCTAssertTrue(plain.applyMiniPlayerBalancePreset(.right))
        XCTAssertEqual(plain.stereoBalance, 0.5, accuracy: 0.001)
    }
}
