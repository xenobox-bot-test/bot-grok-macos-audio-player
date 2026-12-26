import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class DisconnectEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var outputDeviceUID: String?

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() {
        isPlaying = false
    }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
private final class DisconnectDeviceLister: AudioOutputDeviceListing, AudioOutputDeviceChangeObserving {
    var devices: [AudioOutputDevice] = []
    var defaultUID: String?
    private var handler: (@MainActor () -> Void)?

    func outputDevices() -> [AudioOutputDevice] {
        devices
    }

    func systemDefaultOutputUID() -> String? {
        defaultUID
    }

    func startObservingOutputDeviceChanges(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    func stopObservingOutputDeviceChanges() {
        handler = nil
    }

    func simulateDeviceChange(devices: [AudioOutputDevice], defaultUID: String?) {
        self.devices = devices
        self.defaultUID = defaultUID
        handler?()
    }
}

@MainActor
final class PlayerViewModelOutputDisconnectPauseTests: XCTestCase {
    private let speakers = AudioOutputDevice(id: 1, uid: "builtin-speakers", name: "MacBook Pro Speakers", transport: .builtIn, outputChannelCount: 2, isSystemDefault: true)
    private let speakersNotDefault = AudioOutputDevice(id: 1, uid: "builtin-speakers", name: "MacBook Pro Speakers", transport: .builtIn, outputChannelCount: 2)
    private let airpods = AudioOutputDevice(id: 3, uid: "airpods", name: "AirPods Pro", transport: .bluetooth, outputChannelCount: 2)
    private let airpodsDefault = AudioOutputDevice(id: 3, uid: "airpods", name: "AirPods Pro", transport: .bluetooth, outputChannelCount: 2, isSystemDefault: true)
    private let dock = AudioOutputDevice(id: 7, uid: "AppleUSBAudioEngine:CalDigit, Inc.:CalDigit Thunderbolt 3 Audio:20200000:1", name: "CalDigit Audio", transport: .usb, outputChannelCount: 2)
    private let movedDock = AudioOutputDevice(id: 8, uid: "AppleUSBAudioEngine:CalDigit, Inc.:CalDigit Thunderbolt 3 Audio:22200000:1", name: "CalDigit Audio", transport: .usb, outputChannelCount: 2)

    private var lister: DisconnectDeviceLister!
    private var store: InMemoryOutputDisconnectPausePreferencesStore!
    private var engine: DisconnectEngine!
    private var episode: AudioTrack!

    override func setUp() async throws {
        lister = DisconnectDeviceLister()
        lister.devices = [speakers, airpods]
        lister.defaultUID = "builtin-speakers"
        store = InMemoryOutputDisconnectPausePreferencesStore(
            preferences: OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: true, resumesWhenOutputReconnects: false)
        )
        engine = DisconnectEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 600, kind: .podcast)
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: engine)
        return PlayerViewModel(
            library: [episode],
            controller: controller,
            audioOutputDeviceLister: lister,
            audioOutputDeviceObserver: lister,
            outputDisconnectPausePreferencesStore: store
        )
    }

    private func makePlayingModel() -> PlayerViewModel {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.isPlaying)
        return model
    }

    func testPauseOnDisconnectIsOffUntilTheListenerTurnsItOn() {
        let fresh = InMemoryOutputDisconnectPausePreferencesStore()
        let controller = PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: engine)
        let model = PlayerViewModel(
            library: [episode],
            controller: controller,
            audioOutputDeviceLister: lister,
            audioOutputDeviceObserver: lister,
            outputDisconnectPausePreferencesStore: fresh
        )
        XCTAssertFalse(model.pausesWhenOutputDisconnects)
        XCTAssertFalse(model.resumesWhenOutputReconnects)
        model.selectAudioOutputDevice(uid: "airpods")
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        XCTAssertTrue(model.isPlaying)
        XCTAssertNil(model.outputDisconnectPauseStatus)
    }

    func testUnpluggingTheChosenHeadphonesWhilePlayingPausesAndExplainsWhy() {
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        engine.currentTime = 120
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.currentTime, 120)
        XCTAssertTrue(model.isWaitingForOutputReconnect)
        XCTAssertEqual(
            model.outputDisconnectPauseStatus,
            "Paused because AirPods Pro disconnected. Audio would continue on MacBook Pro Speakers."
        )
    }

    func testSystemDefaultHeadphonesDisconnectingWhilePlayingPauses() {
        lister.devices = [speakersNotDefault, airpodsDefault]
        lister.defaultUID = "airpods"
        let model = makePlayingModel()
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.outputDisconnectPauseStatus, "Paused because AirPods Pro disconnected. Audio would continue on MacBook Pro Speakers.")
    }

    func testUnpluggingWhilePausedDoesNotArmReconnectResume() {
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        model.togglePlayPause()
        XCTAssertFalse(model.isPlaying)
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isWaitingForOutputReconnect)
        XCTAssertNil(model.outputDisconnectPauseStatus)
    }

    func testSwitchingTheSystemDefaultToAnotherConnectedDeviceKeepsPlaying() {
        lister.devices = [speakersNotDefault, airpodsDefault]
        lister.defaultUID = "airpods"
        let model = makePlayingModel()
        let speakersDefault = AudioOutputDevice(id: 1, uid: "builtin-speakers", name: "MacBook Pro Speakers", transport: .builtIn, outputChannelCount: 2, isSystemDefault: true)
        lister.simulateDeviceChange(devices: [speakersDefault, airpods], defaultUID: "builtin-speakers")
        XCTAssertTrue(model.isPlaying)
        XCTAssertNil(model.outputDisconnectPauseStatus)
    }

    func testChoosingAnotherOutputWhilePlayingDoesNotPause() {
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        model.useSystemDefaultAudioOutput()
        XCTAssertTrue(model.isPlaying)
        XCTAssertNil(model.outputDisconnectPauseStatus)
    }

    func testUSBDeviceMovingToAnotherPortIsNotTreatedAsADisconnect() {
        lister.devices = [speakers, dock]
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: dock.uid)
        lister.simulateDeviceChange(devices: [speakers, movedDock], defaultUID: "builtin-speakers")
        XCTAssertTrue(model.isPlaying)
        XCTAssertNil(model.outputDisconnectPauseStatus)
    }

    func testReconnectResumesWhenResumeIsOnAndNothingChangedWhilePaused() {
        store.saveOutputDisconnectPausePreferences(
            OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: true, resumesWhenOutputReconnects: true)
        )
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        engine.currentTime = 90
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.outputDisconnectPauseStatus, "Paused because AirPods Pro disconnected. Playback resumes when it reconnects.")
        lister.simulateDeviceChange(devices: [speakers, airpods], defaultUID: "builtin-speakers")
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.isWaitingForOutputReconnect)
        XCTAssertEqual(model.outputDisconnectPauseStatus, "Resumed because AirPods Pro reconnected.")
        XCTAssertEqual(engine.outputDeviceUID, "airpods")
    }

    func testReconnectStaysPausedWhenResumeIsOff() {
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        lister.simulateDeviceChange(devices: [speakers, airpods], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.isWaitingForOutputReconnect)
    }

    func testReconnectDoesNotResumeAfterTheListenerStartedAndPausedAgain() {
        store.saveOutputDisconnectPausePreferences(
            OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: true, resumesWhenOutputReconnects: true)
        )
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        model.togglePlayPause()
        XCTAssertTrue(model.isPlaying)
        engine.currentTime += 30
        model.togglePlayPause()
        XCTAssertFalse(model.isPlaying)
        lister.simulateDeviceChange(devices: [speakers, airpods], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.isWaitingForOutputReconnect)
    }

    func testReconnectDoesNotResumeAfterTheListenerStopped() {
        store.saveOutputDisconnectPausePreferences(
            OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: true, resumesWhenOutputReconnects: true)
        )
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        model.stop()
        lister.simulateDeviceChange(devices: [speakers, airpods], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.isWaitingForOutputReconnect)
    }

    func testReconnectDoesNotResumeAfterSeekingWhilePaused() {
        store.saveOutputDisconnectPausePreferences(
            OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: true, resumesWhenOutputReconnects: true)
        )
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        engine.currentTime = 200
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        XCTAssertTrue(model.seek(to: 300))
        lister.simulateDeviceChange(devices: [speakers, airpods], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isPlaying)
    }

    func testTurningPauseOffClearsTheWaitingState() {
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        XCTAssertTrue(model.isWaitingForOutputReconnect)
        model.setPausesWhenOutputDisconnects(false)
        XCTAssertFalse(model.isWaitingForOutputReconnect)
        XCTAssertNil(model.outputDisconnectPauseStatus)
        XCTAssertEqual(store.saveCount, 1)
    }

    func testChoicesAreSavedAndRestored() {
        let model = makeModel()
        model.setPausesWhenOutputDisconnects(true)
        model.setResumesWhenOutputReconnects(true)
        XCTAssertEqual(
            store.loadOutputDisconnectPausePreferences(),
            OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: true, resumesWhenOutputReconnects: true)
        )
        let reopened = makeModel()
        XCTAssertTrue(reopened.pausesWhenOutputDisconnects)
        XCTAssertTrue(reopened.resumesWhenOutputReconnects)
    }

    func testClearingTheStatusKeepsPlaybackPaused() {
        let model = makePlayingModel()
        model.selectAudioOutputDevice(uid: "airpods")
        lister.simulateDeviceChange(devices: [speakers], defaultUID: "builtin-speakers")
        model.clearOutputDisconnectPauseStatus()
        XCTAssertNil(model.outputDisconnectPauseStatus)
        XCTAssertFalse(model.isPlaying)
    }
}
