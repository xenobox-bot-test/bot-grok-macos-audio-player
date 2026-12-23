import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLastCustomSleepTimerTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("last-custom-sleep-\(UUID().uuidString)")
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

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    func testLastCustomSleepTimerIsUnavailableBeforeAnyCustomStart() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertFalse(model.canStartLastCustomSleepTimer)
        XCTAssertEqual(model.lastCustomSleepTimerMenuTitle, "Last custom")
        XCTAssertFalse(model.startLastCustomSleepTimer())
        XCTAssertFalse(model.sleepTimer.isActive)
    }

    func testLastCustomSleepTimerStartsRememberedCountdown() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "45"))
        model.cancelSleepTimer()
        XCTAssertTrue(model.canStartLastCustomSleepTimer)
        XCTAssertEqual(model.lastCustomSleepTimerMenuTitle, "Last custom: 45 minutes")
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.sleepTimer.mode, .countdown)
        XCTAssertEqual(model.sleepTimer.remaining, 45 * 60, accuracy: 0.001)
        XCTAssertEqual(model.lastCustomSleepMinutes, 45)
    }

    func testFractionalRememberedMinutesAppearInMenuTitle() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "12.5"))
        XCTAssertEqual(model.lastCustomSleepTimerMenuTitle, "Last custom: 12.5 minutes")
        model.cancelSleepTimer()
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertEqual(model.sleepTimer.remaining, 12.5 * 60, accuracy: 0.001)
    }

    func testPresetSleepTimerDoesNotEnableLastCustomAction() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        model.startSleepTimer(minutes: 15)
        XCTAssertFalse(model.canStartLastCustomSleepTimer)
        XCTAssertFalse(model.startLastCustomSleepTimer())
    }

    func testRestoredRememberedMinutesCanStartLastCustomTimer() {
        let url = directory.appendingPathComponent("preferences.json")
        let store = FilePlaybackPreferencesStore(fileURL: url)
        let model = makeModel(store: store)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "25"))
        let restored = makeModel(store: FilePlaybackPreferencesStore(fileURL: url))
        XCTAssertTrue(restored.canStartLastCustomSleepTimer)
        XCTAssertEqual(restored.lastCustomSleepTimerMenuTitle, "Last custom: 25 minutes")
        XCTAssertTrue(restored.startLastCustomSleepTimer())
        XCTAssertEqual(restored.sleepTimer.remaining, 25 * 60, accuracy: 0.001)
    }

    func testStartingLastCustomTimerClearsPreviousInputError() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "18"))
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: "soon"))
        XCTAssertNotNil(model.sleepTimerInputError)
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertNil(model.sleepTimerInputError)
        XCTAssertEqual(model.sleepTimer.remaining, 18 * 60, accuracy: 0.001)
    }

    func testLastCustomSleepTimerMenuRenders() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "33"))
        render(PlayerControlBar(model: model))
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
    }
}
