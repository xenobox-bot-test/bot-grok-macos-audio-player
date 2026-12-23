import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLastCustomSleepTimerEdgeTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("last-custom-sleep-edge-\(UUID().uuidString)")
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

    func testLastCustomSleepTimerUsesLaterRememberedMinutes() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "18"))
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "42"))
        model.cancelSleepTimer()
        XCTAssertEqual(model.lastCustomSleepTimerMenuTitle, "Last custom: 42 minutes")
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertEqual(model.sleepTimer.remaining, 42 * 60, accuracy: 0.001)
    }

    func testInvalidLaterCustomInputKeepsLastCustomStartMinutes() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "14"))
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: "721"))
        model.cancelSleepTimer()
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertEqual(model.sleepTimer.remaining, 14 * 60, accuracy: 0.001)
        XCTAssertEqual(model.lastCustomSleepMinutes, 14)
    }

    func testLastCustomSleepTimerReplacesEndOfTrackTimer() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "20"))
        model.startSleepTimerAtEndOfTrack()
        XCTAssertEqual(model.sleepTimer.mode, .endOfTrack)
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertEqual(model.sleepTimer.mode, .countdown)
        XCTAssertEqual(model.sleepTimer.remaining, 20 * 60, accuracy: 0.001)
    }

    func testLastCustomSleepTimerRestartsRememberedCountdownOverPreset() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "22"))
        model.startSleepTimer(minutes: 30)
        XCTAssertEqual(model.sleepTimer.remaining, 30 * 60, accuracy: 0.001)
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertEqual(model.sleepTimer.remaining, 22 * 60, accuracy: 0.001)
        XCTAssertEqual(model.lastCustomSleepMinutes, 22)
    }

    func testBoundaryRememberedMinutesStartLastCustomTimer() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "1"))
        model.cancelSleepTimer()
        XCTAssertEqual(model.lastCustomSleepTimerMenuTitle, "Last custom: 1 minutes")
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertEqual(model.sleepTimer.remaining, 60, accuracy: 0.001)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "720"))
        model.cancelSleepTimer()
        XCTAssertEqual(model.lastCustomSleepTimerMenuTitle, "Last custom: 720 minutes")
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertEqual(model.sleepTimer.remaining, 720 * 60, accuracy: 0.001)
    }

    func testModelWithoutPreferencesStoreCanStartLastCustomTimer() {
        let model = makeModel(store: nil)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "8"))
        model.cancelSleepTimer()
        XCTAssertTrue(model.canStartLastCustomSleepTimer)
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertEqual(model.sleepTimer.remaining, 8 * 60, accuracy: 0.001)
    }

    func testCancelAndExtendAfterLastCustomStartKeepRememberedMinutes() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "27"))
        model.cancelSleepTimer()
        XCTAssertTrue(model.startLastCustomSleepTimer())
        XCTAssertTrue(model.extendSleepTimer(byMinutes: 5))
        XCTAssertEqual(model.sleepTimer.remaining, 32 * 60, accuracy: 0.001)
        model.cancelSleepTimer()
        XCTAssertEqual(model.lastCustomSleepMinutes, 27)
        XCTAssertEqual(store.loadPreferences().lastCustomSleepMinutes, 27)
        XCTAssertTrue(model.canStartLastCustomSleepTimer)
    }

    func testDisabledLastCustomMenuRendersBeforeRememberedMinutes() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertFalse(model.canStartLastCustomSleepTimer)
        render(PlayerControlBar(model: model))
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
    }
}
