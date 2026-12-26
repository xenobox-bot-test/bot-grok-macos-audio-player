import XCTest
@testable import AudioPlayerCore

final class FocusListeningSessionTests: XCTestCase {
    func testStateClampsPlanAndResetsIdleProgress() {
        let state = FocusListeningState(focusMinutes: 1, breakMinutes: 90, rounds: 20)
        XCTAssertEqual(state.focusMinutes, 5)
        XCTAssertEqual(state.breakMinutes, 60)
        XCTAssertEqual(state.rounds, 8)
        let idle = FocusListeningState(phase: .idle, currentRound: 3, phaseElapsedSeconds: 50, totalFocusedSeconds: 90)
        XCTAssertEqual(idle.currentRound, 0)
        XCTAssertEqual(idle.totalFocusedSeconds, 0)
        let active = FocusListeningState(focusMinutes: 10, rounds: 8, phase: .focusing, currentRound: 12, phaseElapsedSeconds: 5000)
        XCTAssertEqual(active.currentRound, 8)
        XCTAssertEqual(active.phaseElapsedSeconds, 600)
        XCTAssertEqual(FocusListeningEngine.validate(focusMinutes: 4, breakMinutes: 5, rounds: 2), .invalidFocusMinutes)
        XCTAssertEqual(FocusListeningEngine.validate(focusMinutes: 25, breakMinutes: 0, rounds: 2), .invalidBreakMinutes)
        XCTAssertEqual(FocusListeningEngine.validate(focusMinutes: 25, breakMinutes: 5, rounds: 9), .invalidRounds)
        XCTAssertNil(FocusListeningEngine.validate(focusMinutes: 25, breakMinutes: 5, rounds: 4))
    }

    func testRoundsBreaksAndCompletionThroughListeningTime() {
        var state = FocusListeningState(focusMinutes: 5, breakMinutes: 1, rounds: 2)
        state = FocusListeningEngine.starting(state, at: Date(timeIntervalSince1970: 100), trackTitle: "Episode 1")
        XCTAssertEqual(state.phase, .focusing)
        XCTAssertEqual(state.sessionTrackTitles, ["Episode 1"])

        var result = FocusListeningEngine.advance(state, listenedSeconds: 0, breakSeconds: 100)
        XCTAssertEqual(result.state.phaseElapsedSeconds, 0)

        result = FocusListeningEngine.advance(state, listenedSeconds: 200, breakSeconds: 0)
        XCTAssertEqual(result.event, .none)
        XCTAssertEqual(result.state.phaseRemainingSeconds, 100)

        result = FocusListeningEngine.advance(result.state, listenedSeconds: 150, breakSeconds: 0)
        XCTAssertEqual(result.event, .breakStarted(round: 1))
        XCTAssertEqual(result.state.phase, .onBreak)
        XCTAssertEqual(result.state.totalFocusedSeconds, 300)

        result = FocusListeningEngine.advance(result.state, listenedSeconds: 500, breakSeconds: 30)
        XCTAssertEqual(result.state.phase, .onBreak)
        XCTAssertEqual(result.state.phaseElapsedSeconds, 30)

        let skipped = FocusListeningEngine.skippingBreak(result.state)
        XCTAssertEqual(skipped.event, .roundStarted(round: 2))
        XCTAssertEqual(skipped.state.phase, .focusing)
        XCTAssertEqual(FocusListeningEngine.skippingBreak(skipped.state).event, .none)

        result = FocusListeningEngine.advance(skipped.state, listenedSeconds: 300, breakSeconds: 0)
        XCTAssertEqual(result.event, .sessionCompleted)
        XCTAssertEqual(result.state.completedRounds, 2)

        let finished = FocusListeningEngine.finishing(result.state, at: Date(timeIntervalSince1970: 900), endedEarly: false)
        XCTAssertEqual(finished.phase, .idle)
        XCTAssertEqual(finished.history.count, 1)
        XCTAssertEqual(finished.history[0].focusedSeconds, 600)
        XCTAssertEqual(finished.history[0].plannedFocusSeconds, 600)
        XCTAssertEqual(finished.history[0].startedAt, Date(timeIntervalSince1970: 100))
        XCTAssertEqual(FocusListeningEngine.recordSummary(finished.history[0]), "10 min focused, 2/2 rounds, completed, 1 episode")
    }

    func testBreakEndsByElapsedTimeAndEarlyEndIsRecorded() {
        var state = FocusListeningState(focusMinutes: 5, breakMinutes: 2, rounds: 3)
        state = FocusListeningEngine.starting(state, at: Date(timeIntervalSince1970: 0), trackTitle: nil)
        state = FocusListeningEngine.notingTrack("A", in: state)
        state = FocusListeningEngine.notingTrack("A", in: state)
        state = FocusListeningEngine.notingTrack("B", in: state)
        XCTAssertEqual(state.sessionTrackTitles, ["A", "B"])
        var result = FocusListeningEngine.advance(state, listenedSeconds: 300, breakSeconds: 0)
        XCTAssertEqual(result.state.phase, .onBreak)
        result = FocusListeningEngine.advance(result.state, listenedSeconds: 0, breakSeconds: 120)
        XCTAssertEqual(result.event, .roundStarted(round: 2))

        let ended = FocusListeningEngine.finishing(result.state, at: Date(timeIntervalSince1970: 600), endedEarly: true)
        XCTAssertTrue(ended.history[0].endedEarly)
        XCTAssertEqual(ended.history[0].trackTitles, ["A", "B"])
        XCTAssertEqual(FocusListeningEngine.finishing(ended, at: Date(), endedEarly: true).history.count, 1)
        XCTAssertEqual(FocusListeningEngine.formatClock(61.2), "1:02")
        XCTAssertEqual(FocusListeningEngine.formatMinutes(5400), "1 hr 30 min")
    }

    func testDecodingToleratesMissingFieldsAndUnknownPhase() throws {
        let json = "{\"focusMinutes\": 500, \"phase\": \"mystery\", \"rounds\": 0}"
        let decoded = try JSONDecoder().decode(FocusListeningState.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.focusMinutes, 180)
        XCTAssertEqual(decoded.rounds, 1)
        XCTAssertEqual(decoded.phase, .idle)
    }

    func testFileStoreRoundTripsAndBacksUpCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("focus-listening.json")
        let store = FileFocusListeningStore(fileURL: fileURL)
        XCTAssertEqual(store.loadFocusListeningStateWithRecovery().state, .standard)

        var state = FocusListeningState(focusMinutes: 30, breakMinutes: 10, rounds: 3, resumesPlaybackAfterBreak: false)
        state = FocusListeningEngine.starting(state, at: Date(timeIntervalSince1970: 2000), trackTitle: "Episode 7")
        state = FocusListeningEngine.advance(state, listenedSeconds: 120, breakSeconds: 0).state
        state.history = [FocusListeningRecord(startedAt: Date(timeIntervalSince1970: 0), endedAt: Date(timeIntervalSince1970: 60), plannedFocusSeconds: 1500, focusedSeconds: 600, completedRounds: 1, plannedRounds: 3, trackTitles: ["Old"], endedEarly: true)]
        store.saveFocusListeningState(state)
        let loaded = store.loadFocusListeningStateWithRecovery()
        XCTAssertNil(loaded.recoveryWarning)
        XCTAssertEqual(loaded.state, state)

        try Data("nope".utf8).write(to: fileURL)
        let recovered = store.loadFocusListeningStateWithRecovery()
        XCTAssertEqual(recovered.state, .standard)
        XCTAssertNotNil(recovered.recoveryWarning)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: fileURL).path))
    }
}
