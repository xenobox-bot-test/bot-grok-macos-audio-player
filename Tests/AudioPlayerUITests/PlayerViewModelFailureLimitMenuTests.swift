import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFailureLimitMenuTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("failure-limit-menu-\(UUID().uuidString)")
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

    func testFailureLimitMenuStartsAtFive() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertEqual(model.consecutiveFailureLimit, 5)
        XCTAssertEqual(model.consecutiveFailureLimitMenuOptions, [1, 2, 3, 5, 10])
    }

    func testChoosingFailureLimitPersistsIt() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setConsecutiveFailureLimit(2)
        XCTAssertEqual(model.consecutiveFailureLimit, 2)
        XCTAssertEqual(store.loadPreferences().consecutiveFailureLimit, 2)
    }

    func testRestoredFailureLimitIsAppliedToController() {
        let url = directory.appendingPathComponent("preferences.json")
        let model = makeModel(store: FilePlaybackPreferencesStore(fileURL: url))
        model.setConsecutiveFailureLimit(3)
        let restored = makeModel(store: FilePlaybackPreferencesStore(fileURL: url))
        XCTAssertEqual(restored.consecutiveFailureLimit, 3)
        XCTAssertEqual(restored.controller.errorRecoveryPolicy.consecutiveFailureLimit, 3)
    }

    func testChangingFailureLimitKeepsManualRecoveryChoice() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setAutomaticallySkipsFailedTracks(false)
        model.setConsecutiveFailureLimit(10)
        XCTAssertFalse(model.automaticallySkipsFailedTracks)
        XCTAssertEqual(model.consecutiveFailureLimit, 10)
        XCTAssertFalse(store.loadPreferences().automaticallySkipsFailedTracks)
        XCTAssertEqual(store.loadPreferences().consecutiveFailureLimit, 10)
    }

    func testOutOfRangeFailureLimitIsClamped() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        model.setConsecutiveFailureLimit(0)
        XCTAssertEqual(model.consecutiveFailureLimit, 1)
        model.setConsecutiveFailureLimit(40)
        XCTAssertEqual(model.consecutiveFailureLimit, 20)
    }

    func testCustomFailureLimitAppearsInMenuOptions() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        model.setConsecutiveFailureLimit(7)
        XCTAssertEqual(model.consecutiveFailureLimitMenuOptions, [1, 2, 3, 5, 7, 10])
    }

    func testFailureLimitMenuRenders() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        model.setConsecutiveFailureLimit(2)
        render(PlayerControlBar(model: model))
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
    }
}
