import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSleepTimerMemoryTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sleep-memory-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("one.wav")
        try SilentWAV.data(duration: 60).write(to: url)
        track = AudioTrack(url: url, title: "one", duration: 60)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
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

    func testSuccessfulCustomSleepTimerRemembersMinutes() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        XCTAssertEqual(model.lastCustomSleepMinutesText, "")
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "45"))
        XCTAssertEqual(model.lastCustomSleepMinutes, 45)
        XCTAssertEqual(model.lastCustomSleepMinutesText, "45")
        XCTAssertEqual(store.loadPreferences().lastCustomSleepMinutes, 45)
    }

    func testFractionalCustomSleepMinutesKeepDecimalText() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "12.5"))
        XCTAssertEqual(model.lastCustomSleepMinutesText, "12.5")
    }

    func testInvalidCustomSleepTimerDoesNotReplaceRememberedMinutes() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "20"))
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: "soon"))
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: "0"))
        XCTAssertEqual(model.lastCustomSleepMinutes, 20)
        XCTAssertEqual(store.loadPreferences().lastCustomSleepMinutes, 20)
    }

    func testPresetSleepTimerDoesNotReplaceRememberedCustomMinutes() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "18"))
        model.startSleepTimer(minutes: 30)
        model.startSleepTimerAtEndOfTrack()
        XCTAssertEqual(model.lastCustomSleepMinutes, 18)
    }

    func testNewModelRestoresRememberedCustomSleepMinutes() {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let model = makeModel(store: store)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "25"))
        let restored = makeModel(store: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(restored.lastCustomSleepMinutes, 25)
        XCTAssertEqual(restored.lastCustomSleepMinutesText, "25")
    }

    func testChangingRateKeepsRememberedCustomSleepMinutes() {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let model = makeModel(store: store)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "40"))
        model.setRate(1.5)
        let loaded = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertEqual(loaded.rate, 1.5)
        XCTAssertEqual(loaded.lastCustomSleepMinutes, 40)
    }

    func testModelWithoutPreferencesStoreStillRemembersCustomMinutesInMemory() {
        let model = makeModel(store: nil)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "8"))
        XCTAssertEqual(model.lastCustomSleepMinutesText, "8")
    }

    func testCustomSleepTimerFormRendersRememberedMinutes() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "33"))
        render(CustomSleepTimerForm(model: model, minutesText: .constant(model.lastCustomSleepMinutesText), onStarted: {}), width: 220, height: 140)
        render(PlayerControlBar(model: model))
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
    }
}
