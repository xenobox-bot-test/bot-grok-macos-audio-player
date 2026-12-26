import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class RecordingOutputEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var outputDeviceUID: String?

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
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
final class StubOutputDeviceLister: AudioOutputDeviceListing, AudioOutputDeviceChangeObserving {
    var devices: [AudioOutputDevice] = []
    var defaultUID: String?
    private var handler: (@MainActor () -> Void)?
    private(set) var startCount = 0

    func outputDevices() -> [AudioOutputDevice] {
        devices
    }

    func systemDefaultOutputUID() -> String? {
        defaultUID
    }

    func startObservingOutputDeviceChanges(_ handler: @escaping @MainActor () -> Void) {
        startCount += 1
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
final class PlayerViewModelAudioOutputTests: XCTestCase {
    private let speakers = AudioOutputDevice(id: 1, uid: "builtin-speakers", name: "MacBook Pro Speakers", transport: .builtIn, outputChannelCount: 2, isSystemDefault: true)
    private let headphones = AudioOutputDevice(id: 2, uid: "usb-headphones", name: "USB Headphones", transport: .usb, outputChannelCount: 2)
    private let airpods = AudioOutputDevice(id: 3, uid: "airpods", name: "AirPods Pro", transport: .bluetooth, outputChannelCount: 2)

    private var lister: StubOutputDeviceLister!
    private var store: InMemoryAudioOutputPreferencesStore!
    private var engine: RecordingOutputEngine!
    private var episode: AudioTrack!

    override func setUp() async throws {
        lister = StubOutputDeviceLister()
        lister.devices = [headphones, speakers, airpods]
        lister.defaultUID = "builtin-speakers"
        store = InMemoryAudioOutputPreferencesStore()
        engine = RecordingOutputEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 600, kind: .podcast)
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: engine)
        return PlayerViewModel(
            library: [episode],
            controller: controller,
            audioOutputPreferencesStore: store,
            audioOutputDeviceLister: lister,
            audioOutputDeviceObserver: lister
        )
    }

    func testOutputStartsOnTheSystemDefaultAndListsDevicesWithTheDefaultFirst() {
        let model = makeModel()
        XCTAssertTrue(model.followsSystemDefaultOutput)
        XCTAssertEqual(model.availableOutputDevices.map(\.uid), ["builtin-speakers", "airpods", "usb-headphones"])
        XCTAssertEqual(model.audioOutputButtonTitle, "Output: System Default")
        XCTAssertEqual(model.systemDefaultOutputTitle, "System Default (MacBook Pro Speakers)")
        XCTAssertEqual(model.audioOutputStatusText, "Playing through the system default output, MacBook Pro Speakers")
        XCTAssertNil(engine.outputDeviceUID)
        XCTAssertEqual(lister.startCount, 1)
    }

    func testChoosingHeadphonesRoutesPlaybackAndSavesTheChoice() {
        let model = makeModel()
        XCTAssertTrue(model.selectAudioOutputDevice(uid: "usb-headphones"))
        XCTAssertTrue(model.isOutputDeviceSelected(headphones))
        XCTAssertFalse(model.followsSystemDefaultOutput)
        XCTAssertEqual(engine.outputDeviceUID, "usb-headphones")
        XCTAssertEqual(model.audioOutputButtonTitle, "Output: USB Headphones")
        XCTAssertEqual(model.audioOutputStatusText, "Playing through USB Headphones")
        XCTAssertEqual(model.audioOutputSymbolName, "cable.connector")
        XCTAssertEqual(store.loadAudioOutputPreferences().selection, .device(uid: "usb-headphones", name: "USB Headphones"))
    }

    func testSavedChoiceIsRestoredWhenThePlayerOpensAgain() {
        store.saveAudioOutputPreferences(AudioOutputPreferences(selection: .device(uid: "airpods", name: "AirPods Pro")))
        let model = makeModel()
        XCTAssertTrue(model.isOutputDeviceSelected(airpods))
        XCTAssertEqual(engine.outputDeviceUID, "airpods")
        XCTAssertEqual(model.audioOutputSymbolName, "headphones")
    }

    func testUnpluggingTheChosenDeviceFallsBackAndReconnectingRestoresIt() {
        let model = makeModel()
        model.selectAudioOutputDevice(uid: "airpods")
        lister.simulateDeviceChange(devices: [speakers, headphones], defaultUID: "builtin-speakers")
        XCTAssertTrue(model.isAudioOutputFallingBack)
        XCTAssertNil(engine.outputDeviceUID)
        XCTAssertEqual(model.audioOutputSymbolName, "speaker.slash")
        XCTAssertEqual(model.audioOutputButtonTitle, "Output: AirPods Pro missing")
        XCTAssertEqual(
            model.audioOutputStatusText,
            "AirPods Pro is not connected, playing through MacBook Pro Speakers until it returns"
        )
        XCTAssertEqual(store.loadAudioOutputPreferences().selectedDeviceUID, "airpods")

        lister.simulateDeviceChange(devices: [speakers, headphones, airpods], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isAudioOutputFallingBack)
        XCTAssertEqual(engine.outputDeviceUID, "airpods")
        XCTAssertEqual(model.audioOutputStatusText, "Playing through AirPods Pro")
    }

    func testUSBDeviceReconnectedOnAnotherPortIsAdoptedAndSaved() {
        let dock = AudioOutputDevice(id: 7, uid: "AppleUSBAudioEngine:CalDigit, Inc.:CalDigit Thunderbolt 3 Audio:20200000:1", name: "CalDigit Audio", transport: .usb, outputChannelCount: 2)
        let movedDock = AudioOutputDevice(id: 8, uid: "AppleUSBAudioEngine:CalDigit, Inc.:CalDigit Thunderbolt 3 Audio:22200000:1", name: "CalDigit Audio", transport: .usb, outputChannelCount: 2)
        lister.devices = [speakers, headphones, dock]
        let model = makeModel()
        XCTAssertTrue(model.selectAudioOutputDevice(uid: dock.uid))
        lister.simulateDeviceChange(devices: [speakers, headphones], defaultUID: "builtin-speakers")
        XCTAssertTrue(model.isAudioOutputFallingBack)

        lister.simulateDeviceChange(devices: [speakers, headphones, movedDock], defaultUID: "builtin-speakers")
        XCTAssertFalse(model.isAudioOutputFallingBack)
        XCTAssertEqual(engine.outputDeviceUID, movedDock.uid)
        XCTAssertTrue(model.isOutputDeviceSelected(movedDock))
        XCTAssertEqual(store.loadAudioOutputPreferences().selectedDeviceUID, movedDock.uid)
    }

    func testSavedUSBDeviceOnAnotherPortIsAdoptedWhenThePlayerOpensAgain() {
        let movedDock = AudioOutputDevice(id: 8, uid: "AppleUSBAudioEngine:CalDigit, Inc.:CalDigit Thunderbolt 3 Audio:22200000:1", name: "CalDigit Audio", transport: .usb, outputChannelCount: 2)
        store.saveAudioOutputPreferences(AudioOutputPreferences(selection: .device(uid: "AppleUSBAudioEngine:CalDigit, Inc.:CalDigit Thunderbolt 3 Audio:20200000:1", name: "CalDigit Audio")))
        lister.devices = [speakers, movedDock]
        let model = makeModel()
        XCTAssertFalse(model.isAudioOutputFallingBack)
        XCTAssertEqual(engine.outputDeviceUID, movedDock.uid)
        XCTAssertTrue(model.isOutputDeviceSelected(movedDock))
        XCTAssertEqual(store.loadAudioOutputPreferences().selectedDeviceUID, movedDock.uid)
    }

    func testReturningToSystemDefaultClearsThePinnedDevice() {
        let model = makeModel()
        model.selectAudioOutputDevice(uid: "usb-headphones")
        model.useSystemDefaultAudioOutput()
        XCTAssertTrue(model.followsSystemDefaultOutput)
        XCTAssertNil(engine.outputDeviceUID)
        XCTAssertNil(store.loadAudioOutputPreferences().selectedDeviceUID)
        XCTAssertEqual(store.saveCount, 2)
    }

    func testChoosingADeviceThatDisappearedIsRejectedWithAStatus() {
        let model = makeModel()
        XCTAssertFalse(model.selectAudioOutputDevice(uid: "gone"))
        XCTAssertEqual(model.audioOutputSelectionStatus, "That output device is no longer available")
        XCTAssertTrue(model.followsSystemDefaultOutput)
        model.clearAudioOutputSelectionStatus()
        XCTAssertNil(model.audioOutputSelectionStatus)
    }

    func testChangingTheSystemDefaultUpdatesTheStatusWhileFollowingIt() {
        let model = makeModel()
        let headphonesDefault = AudioOutputDevice(id: 2, uid: "usb-headphones", name: "USB Headphones", transport: .usb, outputChannelCount: 2, isSystemDefault: true)
        let speakersNotDefault = AudioOutputDevice(id: 1, uid: "builtin-speakers", name: "MacBook Pro Speakers", transport: .builtIn, outputChannelCount: 2)
        lister.simulateDeviceChange(devices: [speakersNotDefault, headphonesDefault], defaultUID: "usb-headphones")
        XCTAssertEqual(model.activeOutputDevice?.uid, "usb-headphones")
        XCTAssertEqual(model.systemDefaultOutputTitle, "System Default (USB Headphones)")
        XCTAssertNil(engine.outputDeviceUID)
    }

    func testModelWithoutAListerReportsSelectionUnavailable() {
        let controller = PlaybackController(playlist: Playlist(tracks: [episode]), engine: engine)
        let model = PlayerViewModel(library: [episode], controller: controller)
        XCTAssertEqual(model.audioOutputStatusText, "Output device selection is unavailable")
        XCTAssertTrue(model.availableOutputDevices.isEmpty)
    }

    func testNoOutputDevicesIsReported() {
        lister.devices = []
        lister.defaultUID = nil
        let model = makeModel()
        XCTAssertEqual(model.audioOutputStatusText, "No audio output device was found")
    }
}
