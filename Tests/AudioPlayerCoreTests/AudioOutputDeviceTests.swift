import CoreAudio
import XCTest
@testable import AudioPlayerCore

@MainActor
final class AudioOutputDeviceTests: XCTestCase {
    private let speakers = AudioOutputDevice(id: 1, uid: "builtin-speakers", name: "MacBook Pro Speakers", transport: .builtIn, outputChannelCount: 2, isSystemDefault: true)
    private let headphones = AudioOutputDevice(id: 2, uid: "usb-headphones", name: "USB Headphones", transport: .usb, outputChannelCount: 2)
    private let airpods = AudioOutputDevice(id: 3, uid: "airpods", name: "AirPods Pro", transport: .bluetooth, outputChannelCount: 2)
    private let microphone = AudioOutputDevice(id: 4, uid: "usb-mic", name: "USB Microphone", transport: .usb, outputChannelCount: 0)

    func testInputOnlyDevicesAndDuplicateUIDsAreRemoved() {
        let duplicate = AudioOutputDevice(id: 9, uid: "usb-headphones", name: "USB Headphones Copy", transport: .usb, outputChannelCount: 2)
        let outputs = AudioOutputRouter.outputDevices(from: [headphones, microphone, speakers, duplicate, airpods])
        XCTAssertEqual(outputs.map(\.uid), ["builtin-speakers", "airpods", "usb-headphones"])
    }

    func testDevicesWithoutUIDAreRemoved() {
        let nameless = AudioOutputDevice(id: 5, uid: "", name: "Unknown", transport: .other, outputChannelCount: 2)
        XCTAssertEqual(AudioOutputRouter.outputDevices(from: [nameless, speakers]).map(\.uid), ["builtin-speakers"])
    }

    func testSystemDefaultSelectionFollowsTheDefaultDeviceWithoutPinningTheEngine() {
        let resolution = AudioOutputRouter.resolve(selection: .systemDefault, devices: [headphones, speakers])
        XCTAssertEqual(resolution.activeDevice, speakers)
        XCTAssertFalse(resolution.isFallingBack)
        XCTAssertNil(resolution.engineDeviceUID)
        XCTAssertEqual(AudioOutputRouter.statusText(for: resolution), "Playing through the system default output, MacBook Pro Speakers")
    }

    func testChosenDeviceThatIsConnectedIsSentToTheEngine() {
        let resolution = AudioOutputRouter.resolve(selection: .device(uid: "airpods", name: "AirPods Pro"), devices: [speakers, airpods])
        XCTAssertEqual(resolution.activeDevice, airpods)
        XCTAssertEqual(resolution.engineDeviceUID, "airpods")
        XCTAssertFalse(resolution.isFallingBack)
        XCTAssertEqual(AudioOutputRouter.statusText(for: resolution), "Playing through AirPods Pro")
    }

    func testChosenDeviceThatIsMissingFallsBackToTheSystemDefault() {
        let resolution = AudioOutputRouter.resolve(selection: .device(uid: "airpods", name: "AirPods Pro"), devices: [speakers, headphones])
        XCTAssertTrue(resolution.isFallingBack)
        XCTAssertEqual(resolution.activeDevice, speakers)
        XCTAssertNil(resolution.engineDeviceUID)
        XCTAssertEqual(resolution.selection, .device(uid: "airpods", name: "AirPods Pro"))
        XCTAssertEqual(
            AudioOutputRouter.statusText(for: resolution),
            "AirPods Pro is not connected, playing through MacBook Pro Speakers until it returns"
        )
    }

    func testMissingChosenDeviceWithoutAKnownDefaultStillReportsTheFallback() {
        let resolution = AudioOutputRouter.resolve(selection: .device(uid: "airpods", name: ""), devices: [headphones])
        XCTAssertTrue(resolution.isFallingBack)
        XCTAssertNil(resolution.activeDevice)
        XCTAssertEqual(
            AudioOutputRouter.statusText(for: resolution),
            "The chosen output device is not connected, playing through the system default output until it returns"
        )
    }

    func testUSBDeviceReconnectedOnAnotherPortIsFoundByItsStableIdentity() {
        let moved = AudioOutputDevice(id: 7, uid: "AppleUSBAudioEngine:CalDigit, Inc.:CalDigit Thunderbolt 3 Audio:22200000:1", name: "CalDigit Audio", transport: .usb, outputChannelCount: 2)
        let resolution = AudioOutputRouter.resolve(
            selection: .device(uid: "AppleUSBAudioEngine:CalDigit, Inc.:CalDigit Thunderbolt 3 Audio:20200000:1", name: "CalDigit Audio"),
            devices: [speakers, moved]
        )
        XCTAssertFalse(resolution.isFallingBack)
        XCTAssertEqual(resolution.activeDevice, moved)
        XCTAssertEqual(resolution.engineDeviceUID, moved.uid)
    }

    func testUSBPortMatchIsRejectedWhenTwoIdenticalDevicesAreConnected() {
        let first = AudioOutputDevice(id: 7, uid: "AppleUSBAudioEngine:Acme:USB DAC:21200000:1", name: "USB DAC", transport: .usb, outputChannelCount: 2)
        let second = AudioOutputDevice(id: 8, uid: "AppleUSBAudioEngine:Acme:USB DAC:22200000:1", name: "USB DAC", transport: .usb, outputChannelCount: 2)
        let resolution = AudioOutputRouter.resolve(
            selection: .device(uid: "AppleUSBAudioEngine:Acme:USB DAC:20200000:1", name: "USB DAC"),
            devices: [speakers, first, second]
        )
        XCTAssertTrue(resolution.isFallingBack)
        XCTAssertNil(resolution.engineDeviceUID)
    }

    func testUSBPortMatchKeepsProductAndStreamApart() {
        let otherProduct = AudioOutputDevice(id: 7, uid: "AppleUSBAudioEngine:Acme:USB DAC Mini:22200000:1", name: "USB DAC Mini", transport: .usb, outputChannelCount: 2)
        let otherStream = AudioOutputDevice(id: 8, uid: "AppleUSBAudioEngine:Acme:USB DAC:22200000:2", name: "USB DAC", transport: .usb, outputChannelCount: 2)
        let resolution = AudioOutputRouter.resolve(
            selection: .device(uid: "AppleUSBAudioEngine:Acme:USB DAC:20200000:1", name: "USB DAC"),
            devices: [speakers, otherProduct, otherStream]
        )
        XCTAssertTrue(resolution.isFallingBack)
        XCTAssertNil(AudioOutputRouter.usbIdentityIgnoringLocation("BuiltInSpeakerDevice"))
        XCTAssertNil(AudioOutputRouter.usbIdentityIgnoringLocation("AppleUSBAudioEngine:Acme:USB DAC:1"))
    }

    func testExactUSBMatchWinsOverTheSameDeviceOnAnotherPort() {
        let original = AudioOutputDevice(id: 7, uid: "AppleUSBAudioEngine:Acme:USB DAC:20200000:1", name: "USB DAC", transport: .usb, outputChannelCount: 2)
        let otherPort = AudioOutputDevice(id: 8, uid: "AppleUSBAudioEngine:Acme:USB DAC:22200000:1", name: "USB DAC", transport: .usb, outputChannelCount: 2)
        let resolution = AudioOutputRouter.resolve(
            selection: .device(uid: original.uid, name: "USB DAC"),
            devices: [speakers, otherPort, original]
        )
        XCTAssertEqual(resolution.engineDeviceUID, original.uid)
    }

    func testDefaultDeviceCanBeFoundByUIDWhenNoDeviceIsMarked() {
        let unmarked = AudioOutputDevice(id: 1, uid: "builtin-speakers", name: "MacBook Pro Speakers", transport: .builtIn, outputChannelCount: 2)
        XCTAssertEqual(AudioOutputRouter.systemDefaultDevice(in: [headphones, unmarked], defaultUID: "builtin-speakers"), unmarked)
        XCTAssertNil(AudioOutputRouter.systemDefaultDevice(in: [headphones], defaultUID: "missing"))
    }

    func testTransportTypesMapFromCoreAudioValues() {
        XCTAssertEqual(AudioOutputTransport(coreAudioTransportType: kAudioDeviceTransportTypeBuiltIn), .builtIn)
        XCTAssertEqual(AudioOutputTransport(coreAudioTransportType: kAudioDeviceTransportTypeBluetooth), .bluetooth)
        XCTAssertEqual(AudioOutputTransport(coreAudioTransportType: kAudioDeviceTransportTypeUSB), .usb)
        XCTAssertEqual(AudioOutputTransport(coreAudioTransportType: kAudioDeviceTransportTypeHDMI), .hdmi)
        XCTAssertEqual(AudioOutputTransport(coreAudioTransportType: kAudioDeviceTransportTypeAirPlay), .airPlay)
        XCTAssertEqual(AudioOutputTransport(coreAudioTransportType: 0), .other)
        XCTAssertEqual(AudioOutputTransport.bluetooth.label, "Bluetooth")
        XCTAssertEqual(AudioOutputTransport.airPlay.symbolName, "airplayaudio")
    }

    func testMenuTitleMarksTheSystemDefaultDevice() {
        XCTAssertEqual(speakers.menuTitle, "MacBook Pro Speakers (Built-in), System Default")
        XCTAssertEqual(headphones.menuTitle, "USB Headphones (USB)")
    }

    func testPreferencesRoundTripThroughSelection() {
        let chosen = AudioOutputPreferences(selection: .device(uid: "airpods", name: "AirPods Pro"))
        XCTAssertEqual(chosen.selection, .device(uid: "airpods", name: "AirPods Pro"))
        XCTAssertEqual(AudioOutputPreferences(selection: .systemDefault).selection, .systemDefault)
        XCTAssertEqual(AudioOutputPreferences(selectedDeviceUID: "").selection, .systemDefault)
    }

    func testFileStoreSavesAndLoadsTheChosenDevice() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("audio-output-preferences.json")
        let store = FileAudioOutputPreferencesStore(fileURL: url)
        XCTAssertEqual(store.loadAudioOutputPreferences(), AudioOutputPreferences())
        store.saveAudioOutputPreferences(AudioOutputPreferences(selection: .device(uid: "usb-headphones", name: "USB Headphones")))
        let reloaded = FileAudioOutputPreferencesStore(fileURL: url)
        XCTAssertEqual(reloaded.loadAudioOutputPreferences().selection, .device(uid: "usb-headphones", name: "USB Headphones"))
        store.saveAudioOutputPreferences(AudioOutputPreferences(selection: .systemDefault))
        XCTAssertEqual(reloaded.loadAudioOutputPreferences().selection, .systemDefault)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    func testFileStoreFallsBackToSystemDefaultWhenTheFileIsDamaged() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("json")
        try Data("{not json".utf8).write(to: url)
        let store = FileAudioOutputPreferencesStore(fileURL: url)
        XCTAssertEqual(store.loadAudioOutputPreferences().selection, .systemDefault)
        try? FileManager.default.removeItem(at: url)
    }

    func testInMemoryStoreCountsSaves() {
        let store = InMemoryAudioOutputPreferencesStore()
        store.saveAudioOutputPreferences(AudioOutputPreferences(selectedDeviceUID: "airpods", selectedDeviceName: "AirPods Pro"))
        XCTAssertEqual(store.saveCount, 1)
        XCTAssertEqual(store.loadAudioOutputPreferences().selectedDeviceUID, "airpods")
    }

    func testCoreAudioListerReturnsOnlyOutputDevicesWithUniqueUIDs() {
        let lister = CoreAudioOutputDeviceLister()
        let devices = lister.outputDevices()
        XCTAssertTrue(devices.allSatisfy { $0.outputChannelCount > 0 && !$0.uid.isEmpty })
        XCTAssertEqual(Set(devices.map(\.uid)).count, devices.count)
        XCTAssertLessThanOrEqual(devices.filter(\.isSystemDefault).count, 1)
        if let defaultUID = lister.systemDefaultOutputUID(), !devices.isEmpty {
            XCTAssertTrue(devices.contains { $0.uid == defaultUID })
        }
    }

    func testCoreAudioChangeObserverCanStartAndStopRepeatedly() {
        let lister = CoreAudioOutputDeviceLister()
        lister.startObservingOutputDeviceChanges {}
        lister.startObservingOutputDeviceChanges {}
        lister.stopObservingOutputDeviceChanges()
        lister.stopObservingOutputDeviceChanges()
    }
}

@MainActor
final class AudioOutputEngineRoutingTests: XCTestCase {
    private func makeWAV() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("wav")
        try SilentWAV.data(duration: 1).write(to: url)
        return url
    }

    func testEngineKeepsTheChosenOutputDeviceAcrossLoads() throws {
        let url = try makeWAV()
        defer { try? FileManager.default.removeItem(at: url) }
        let engine = AVFoundationAudioEngine()
        XCTAssertNil(engine.outputDeviceUID)
        engine.outputDeviceUID = "usb-headphones"
        try engine.load(url: url)
        XCTAssertEqual(engine.outputDeviceUID, "usb-headphones")
        engine.outputDeviceUID = nil
        XCTAssertNil(engine.outputDeviceUID)
    }

    func testControllerReappliesTheOutputDeviceWhenTheNextTrackLoads() throws {
        let first = try makeWAV()
        let second = try makeWAV()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let tracks = [
            AudioTrack(url: first, title: "First", duration: 1),
            AudioTrack(url: second, title: "Second", duration: 1)
        ]
        let engine = AVFoundationAudioEngine()
        let controller = PlaybackController(playlist: Playlist(tracks: tracks), engine: engine)
        controller.setOutputDeviceUID("airpods")
        XCTAssertEqual(engine.outputDeviceUID, "airpods")
        XCTAssertTrue(controller.load(trackID: tracks[0].id))
        XCTAssertTrue(controller.load(trackID: tracks[1].id))
        XCTAssertEqual(controller.outputDeviceUID, "airpods")
        XCTAssertEqual(controller.appliedOutputDeviceUID, "airpods")
        controller.setOutputDeviceUID(nil)
        XCTAssertNil(engine.outputDeviceUID)
    }
}
