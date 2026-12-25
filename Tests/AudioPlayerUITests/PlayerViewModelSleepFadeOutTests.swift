import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSleepFadeOutTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sleep-fade-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("one.wav")
        try SilentWAV.data(duration: 60).write(to: url)
        track = AudioTrack(url: url, title: "one", duration: 60)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeModel(store: (any PlaybackPreferencesStore)?) -> PlayerViewModel {
        PlayerViewModel(
            library: [track],
            controller: PlaybackController(engine: StubAudioEngine()),
            preferencesStore: store
        )
    }

    func testFadeOutToggleIsOffByDefault() {
        let model = makeModel(store: nil)
        XCTAssertFalse(model.isSleepFadeOutEnabled)
        XCTAssertFalse(model.isSleepFadingOut)
    }

    func testEnablingFadeOutSavesPreference() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setSleepFadeOut(enabled: true)
        XCTAssertTrue(model.isSleepFadeOutEnabled)
        XCTAssertTrue(store.loadPreferences().sleepFadeOutEnabled)
    }

    func testSettingSameFadeOutValueDoesNotSaveAgain() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setSleepFadeOut(enabled: false)
        XCTAssertEqual(store.saveCount, 0)
        model.setSleepFadeOut(enabled: true)
        model.setSleepFadeOut(enabled: true)
        XCTAssertEqual(store.saveCount, 1)
    }

    func testToggleFadeOutFlipsAndPersists() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.toggleSleepFadeOut()
        XCTAssertTrue(model.isSleepFadeOutEnabled)
        model.toggleSleepFadeOut()
        XCTAssertFalse(model.isSleepFadeOutEnabled)
        XCTAssertFalse(store.loadPreferences().sleepFadeOutEnabled)
    }

    func testSavedFadeOutChoiceIsRestoredOnLaunch() {
        let store = InMemoryPlaybackPreferencesStore(preferences: PlaybackPreferences(sleepFadeOutEnabled: true))
        let model = makeModel(store: store)
        XCTAssertTrue(model.isSleepFadeOutEnabled)
    }

    func testOtherPreferenceSavesKeepFadeOutChoice() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setSleepFadeOut(enabled: true)
        model.persistPlaybackPreferences()
        XCTAssertTrue(store.loadPreferences().sleepFadeOutEnabled)
    }

    func testFadeOutStatusAppearsOnlyDuringFade() {
        let model = makeModel(store: nil)
        model.playFromLibrary(trackID: track.id)
        model.setSleepFadeOut(enabled: true)
        model.startSleepTimer(minutes: 1)
        XCTAssertFalse(model.isSleepFadingOut)
        XCTAssertEqual(model.sleepFadeOutPercentText, "100%")
        model.synchronizePlayback(elapsed: 55)
        XCTAssertTrue(model.isSleepFadingOut)
        XCTAssertEqual(model.sleepFadeOutPercentText, "50%")
        model.cancelSleepTimer()
        XCTAssertFalse(model.isSleepFadingOut)
        XCTAssertEqual(model.sleepFadeOutPercentText, "100%")
    }

    func testControlBarRendersWithFadeOutEnabledAndFading() {
        let model = makeModel(store: nil)
        model.playFromLibrary(trackID: track.id)
        model.setSleepFadeOut(enabled: true)
        model.startSleepTimer(minutes: 0.1)
        model.synchronizePlayback(elapsed: 3)
        XCTAssertTrue(model.isSleepFadingOut)
        let host = NSHostingView(rootView: AudioPlayerRootView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1100)
    }

    func testPreferencesDecodeMissingFadeOutAsOff() throws {
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: Data("{}".utf8))
        XCTAssertFalse(decoded.sleepFadeOutEnabled)
        let encoded = try JSONEncoder().encode(PlaybackPreferences(sleepFadeOutEnabled: true))
        let roundTrip = try JSONDecoder().decode(PlaybackPreferences.self, from: encoded)
        XCTAssertTrue(roundTrip.sleepFadeOutEnabled)
    }
}
