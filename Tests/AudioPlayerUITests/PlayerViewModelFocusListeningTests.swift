import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class FocusListeningStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 7200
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
final class PlayerViewModelFocusListeningTests: XCTestCase {
    private var engine: FocusListeningStubEngine!
    private var store: InMemoryFocusListeningStore!
    private var episode: AudioTrack!

    override func setUp() async throws {
        engine = FocusListeningStubEngine()
        store = InMemoryFocusListeningStore()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/long.mp3"), title: "Long Episode", album: "Deep Talks", duration: 7200, kind: .podcast)
    }

    private func makeModel(state: FocusListeningState = .standard, warning: String? = nil) -> PlayerViewModel {
        store = InMemoryFocusListeningStore(state: state, simulatedRecoveryWarning: warning)
        let controller = PlaybackController(playlist: Playlist(tracks: [episode]), engine: engine)
        let model = PlayerViewModel(library: [episode], controller: controller, focusListeningStore: store)
        model.currentDate = { Date(timeIntervalSince1970: 10_000) }
        return model
    }

    func testStartRequiresPlaybackAndRejectsInvalidPlan() {
        let model = makeModel()
        XCTAssertFalse(model.startFocusListeningSession())
        XCTAssertEqual(model.focusListeningErrorText, FocusListeningValidationError.nothingPlaying.message)
        XCTAssertFalse(model.configureFocusListening(focusMinutes: 2, breakMinutes: 5, rounds: 2))
        XCTAssertEqual(model.focusListeningErrorText, FocusListeningValidationError.invalidFocusMinutes.message)
        XCTAssertTrue(model.configureFocusListening(focusMinutes: 5, breakMinutes: 1, rounds: 2))
        XCTAssertEqual(model.focusListeningState.focusMinutes, 5)

        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.startFocusListeningSession())
        XCTAssertEqual(model.focusListeningState.phase, .focusing)
        XCTAssertFalse(model.startFocusListeningSession())
        XCTAssertEqual(model.focusListeningErrorText, FocusListeningValidationError.sessionAlreadyActive.message)
        XCTAssertFalse(model.configureFocusListening(focusMinutes: 10, breakMinutes: 1, rounds: 2))
    }

    func testListeningTimeDrivesRoundsBreakPauseResumeAndCompletion() {
        let model = makeModel(state: FocusListeningState(focusMinutes: 5, breakMinutes: 1, rounds: 2))
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.startFocusListeningSession())

        _ = model.synchronizePlayback(elapsed: 120)
        XCTAssertEqual(model.focusListeningState.phaseElapsedSeconds, 120, accuracy: 0.5)

        _ = model.synchronizePlayback(elapsed: 200)
        XCTAssertEqual(model.focusListeningState.phase, .onBreak)
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.focusListeningState.pausedByBreak)
        XCTAssertEqual(model.focusListeningStatusText, "Round 1 done. Break for 1 min")

        model.advanceFocusListening(elapsed: 30, wasPlaying: false)
        XCTAssertEqual(model.focusListeningState.phase, .onBreak)
        model.advanceFocusListening(elapsed: 30, wasPlaying: false)
        XCTAssertEqual(model.focusListeningState.phase, .focusing)
        XCTAssertEqual(model.focusListeningState.currentRound, 2)
        XCTAssertTrue(model.isPlaying)

        _ = model.synchronizePlayback(elapsed: 300)
        XCTAssertEqual(model.focusListeningState.phase, .idle)
        XCTAssertEqual(model.focusListeningState.history.count, 1)
        XCTAssertFalse(model.focusListeningState.history[0].endedEarly)
        XCTAssertEqual(model.focusListeningState.history[0].completedRounds, 2)
        XCTAssertEqual(model.focusListeningStatusText, "Focus session complete after 2 rounds")
        XCTAssertGreaterThanOrEqual(store.saveCount, 3)
    }

    func testSkipBreakEndEarlyAndHistoryClear() {
        let model = makeModel(state: FocusListeningState(focusMinutes: 5, breakMinutes: 5, rounds: 3))
        XCTAssertFalse(model.skipFocusListeningBreak())
        XCTAssertFalse(model.endFocusListeningSession())
        XCTAssertEqual(model.focusListeningErrorText, FocusListeningValidationError.noActiveSession.message)

        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.startFocusListeningSession())
        _ = model.refreshPlaybackProgress(elapsed: 300)
        XCTAssertEqual(model.focusListeningState.phase, .onBreak)
        XCTAssertTrue(model.canSkipFocusListeningBreak)
        XCTAssertTrue(model.skipFocusListeningBreak())
        XCTAssertEqual(model.focusListeningState.currentRound, 2)
        XCTAssertTrue(model.isPlaying)

        XCTAssertTrue(model.endFocusListeningSession())
        XCTAssertEqual(model.focusListeningState.phase, .idle)
        XCTAssertEqual(model.focusListeningHistoryNewestFirst.count, 1)
        XCTAssertTrue(model.focusListeningHistoryNewestFirst[0].endedEarly)
        XCTAssertEqual(model.focusListeningHistoryNewestFirst[0].trackTitles, ["Long Episode"])
        model.clearFocusListeningHistory()
        XCTAssertTrue(model.focusListeningState.history.isEmpty)
    }

    func testRecoveryWarningAndPresentation() {
        let model = makeModel(warning: "Focus session file was corrupted and reset.")
        XCTAssertEqual(model.focusListeningRecoveryWarningText, "Focus session file was corrupted and reset.")
        model.dismissFocusListeningRecoveryWarning()
        XCTAssertNil(model.focusListeningRecoveryWarningText)
        model.presentFocusListening()
        XCTAssertTrue(model.isFocusListeningPresented)
        model.closeFocusListening()
        XCTAssertFalse(model.isFocusListeningPresented)
        XCTAssertEqual(model.focusListeningButtonTitle, "Focus Sessions")
    }

    func testFocusListeningViewBuilds() {
        let model = makeModel()
        let view = FocusListeningView(model: model, onClose: {})
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 620, height: 580)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 620)
    }
}
