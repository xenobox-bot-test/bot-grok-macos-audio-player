import XCTest
@testable import AudioPlayerCore

final class PlaybackErrorRecoveryPolicyTests: XCTestCase {
    func testErrorKindMapsFromPlaybackFailure() {
        XCTAssertEqual(PlaybackErrorKind(.corruptedFile), .corruptedFile)
        XCTAssertEqual(PlaybackErrorKind(.unsupportedFormat), .unsupportedFormat)
        XCTAssertEqual(PlaybackErrorKind(.fileNotFound), .missingFile)
        XCTAssertEqual(PlaybackErrorKind(.unknown("boom")), .unknown("boom"))
    }

    func testEveryErrorKindHasDisplayName() {
        let kinds: [PlaybackErrorKind] = [.corruptedFile, .unsupportedFormat, .missingFile, .failedToStart, .unknown("x")]
        for kind in kinds {
            XCTAssertFalse(kind.displayName.isEmpty)
        }
    }

    func testFailureLimitIsAtLeastOne() {
        XCTAssertEqual(ErrorRecoveryPolicy(consecutiveFailureLimit: 0).consecutiveFailureLimit, 1)
        XCTAssertEqual(ErrorRecoveryPolicy(consecutiveFailureLimit: -4).consecutiveFailureLimit, 1)
        XCTAssertEqual(ErrorRecoveryPolicy.automatic.consecutiveFailureLimit, 5)
        XCTAssertTrue(ErrorRecoveryPolicy.automatic.automaticallySkipsToNextPlayableTrack)
        XCTAssertFalse(ErrorRecoveryPolicy.manual.automaticallySkipsToNextPlayableTrack)
    }

    func testReachedLimitComparesAgainstConsecutiveFailures() {
        let policy = ErrorRecoveryPolicy(consecutiveFailureLimit: 3)
        XCTAssertFalse(policy.reachedLimit(consecutiveFailures: 2))
        XCTAssertTrue(policy.reachedLimit(consecutiveFailures: 3))
        XCTAssertTrue(policy.reachedLimit(consecutiveFailures: 4))
    }

    func testRecordResolutionUpdatesResult() {
        var record = PlaybackErrorRecord(trackID: UUID(), trackTitle: "A", kind: .corruptedFile)
        XCTAssertEqual(record.result, .pending)
        record.resolve(.skippedToNextTrack)
        XCTAssertEqual(record.result, .skippedToNextTrack)
    }

    func testOutcomeRecoveryClassification() {
        XCTAssertTrue(RecoveryOutcome.playing.didRecover)
        XCTAssertTrue(RecoveryOutcome.recovered(trackID: UUID(), skippedTrackIDs: []).didRecover)
        XCTAssertTrue(RecoveryOutcome.retrySucceeded(trackID: UUID()).didRecover)
        XCTAssertFalse(RecoveryOutcome.noError.didRecover)
        XCTAssertFalse(RecoveryOutcome.stoppedNoPlayableTrack(skippedTrackIDs: []).didRecover)
        XCTAssertFalse(RecoveryOutcome.stoppedAtFailureLimit(skippedTrackIDs: []).didRecover)
        XCTAssertFalse(RecoveryOutcome.stoppedByPolicy(trackID: UUID()).didRecover)
    }
}

@MainActor
final class PlaybackControllerRecoveryTests: XCTestCase {
    private func tracks(_ names: [String]) -> [AudioTrack] {
        names.map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func makeController(
        _ list: [AudioTrack],
        engine: MockAudioEngine,
        policy: ErrorRecoveryPolicy = .automatic,
        store: InMemoryResumePositionStore? = nil
    ) -> PlaybackController {
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list.first?.id),
            engine: engine,
            resumeStore: store
        )
        controller.errorRecoveryPolicy = policy
        return controller
    }

    func testPlayWithRecoveryOnHealthyTrackStartsPlayback() {
        let engine = MockAudioEngine()
        let list = tracks(["a"])
        let controller = makeController(list, engine: engine)
        XCTAssertEqual(controller.playWithRecovery(), .playing)
        XCTAssertEqual(controller.state, .playing)
        XCTAssertTrue(controller.errorHistory.isEmpty)
    }

    func testPlayWithRecoveryOnEmptyQueueReportsNoError() {
        let controller = PlaybackController(engine: MockAudioEngine())
        XCTAssertEqual(controller.playWithRecovery(), .noError)
    }

    func testRecoverWithoutErrorReportsNoError() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks(["a"]), engine: engine)
        controller.play()
        XCTAssertEqual(controller.recoverFromCurrentError(), .noError)
        XCTAssertEqual(controller.skipFailedTrack(), .noError)
    }

    func testCorruptedTrackIsSkippedToNextHealthyTrack() {
        let engine = MockAudioEngine()
        let list = tracks(["bad", "good"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        let controller = makeController(list, engine: engine)
        XCTAssertEqual(controller.playWithRecovery(), .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.state, .playing)
        XCTAssertEqual(controller.currentTrack?.id, list[1].id)
        XCTAssertEqual(controller.errorHistory.count, 1)
        XCTAssertEqual(controller.errorHistory[0].kind, .corruptedFile)
        XCTAssertEqual(controller.errorHistory[0].trackTitle, "bad")
        XCTAssertEqual(controller.errorHistory[0].result, .skippedToNextTrack)
        XCTAssertNil(controller.currentError)
    }

    func testConsecutiveFailuresOfDifferentKindsAreAllSkipped() {
        let engine = MockAudioEngine()
        let list = tracks(["corrupt", "text", "missing", "good"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        engine.errorsByURL[list[1].url] = .unsupportedFormat
        engine.errorsByURL[list[2].url] = .fileNotFound
        let controller = makeController(list, engine: engine)
        let outcome = controller.playWithRecovery()
        XCTAssertEqual(outcome, .recovered(trackID: list[3].id, skippedTrackIDs: list.prefix(3).map(\.id)))
        XCTAssertEqual(controller.errorHistory.map(\.kind), [.corruptedFile, .unsupportedFormat, .missingFile])
        XCTAssertEqual(controller.failedTrackIDs, Set(list.prefix(3).map(\.id)))
    }

    func testAllBrokenQueueStopsSafelyInFailedState() {
        let engine = MockAudioEngine()
        let list = tracks(["a", "b", "c"])
        for track in list { engine.errorsByURL[track.url] = .cannotDecode }
        let controller = makeController(list, engine: engine)
        XCTAssertEqual(controller.playWithRecovery(), .stoppedNoPlayableTrack(skippedTrackIDs: list.map(\.id)))
        guard case .failed = controller.state else { return XCTFail("expected failed state") }
        XCTAssertEqual(controller.errorHistory.count, 3)
        XCTAssertTrue(controller.errorHistory.allSatisfy { $0.result == .stoppedNoPlayableTrack })
        XCTAssertNotNil(controller.currentError)
        XCTAssertFalse(controller.isPlaying)
    }

    func testConsecutiveFailureLimitStopsBeforeTryingRemainingTracks() {
        let engine = MockAudioEngine()
        let list = tracks(["a", "b", "c", "d", "good"])
        for track in list.prefix(4) { engine.errorsByURL[track.url] = .cannotDecode }
        let controller = makeController(list, engine: engine, policy: ErrorRecoveryPolicy(consecutiveFailureLimit: 2))
        XCTAssertEqual(controller.playWithRecovery(), .stoppedAtFailureLimit(skippedTrackIDs: [list[0].id, list[1].id]))
        XCTAssertEqual(engine.loadedURLs, [list[0].url, list[1].url])
        XCTAssertEqual(controller.currentTrack?.id, list[1].id)
        guard case .failed = controller.state else { return XCTFail("expected failed state") }
    }

    func testFailureLimitOfOneNeverSkips() {
        let engine = MockAudioEngine()
        let list = tracks(["bad", "good"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        let controller = makeController(list, engine: engine, policy: ErrorRecoveryPolicy(consecutiveFailureLimit: 1))
        XCTAssertEqual(controller.playWithRecovery(), .stoppedAtFailureLimit(skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.currentTrack?.id, list[0].id)
    }

    func testManualPolicyKeepsFailedStateUntilUserActs() {
        let engine = MockAudioEngine()
        let list = tracks(["bad", "good"])
        engine.errorsByURL[list[0].url] = .unsupportedFormat
        let controller = makeController(list, engine: engine, policy: .manual)
        XCTAssertEqual(controller.playWithRecovery(), .stoppedByPolicy(trackID: list[0].id))
        XCTAssertEqual(controller.state, .failed(.unsupportedFormat))
        XCTAssertEqual(controller.currentTrack?.id, list[0].id)
        XCTAssertEqual(controller.errorHistory[0].result, .stoppedByPolicy)
        XCTAssertEqual(controller.skipFailedTrack(), .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.state, .playing)
    }

    func testRecoveryAfterExplicitLoadFailure() {
        let engine = MockAudioEngine()
        let list = tracks(["bad", "good"])
        engine.errorsByURL[list[0].url] = .fileNotFound
        let controller = makeController(list, engine: engine)
        XCTAssertFalse(controller.loadCurrentTrack())
        XCTAssertEqual(controller.state, .failed(.fileNotFound))
        XCTAssertEqual(controller.recoverFromCurrentError(), .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
    }

    func testRetrySucceedsAfterFileIsRepaired() {
        let engine = MockAudioEngine()
        let list = tracks(["flaky"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        let controller = makeController(list, engine: engine)
        XCTAssertEqual(controller.playWithRecovery(), .stoppedNoPlayableTrack(skippedTrackIDs: [list[0].id]))
        engine.errorsByURL[list[0].url] = nil
        XCTAssertEqual(controller.retryCurrentTrack(), .retrySucceeded(trackID: list[0].id))
        XCTAssertEqual(controller.state, .playing)
        XCTAssertEqual(controller.errorHistory.last?.result, .retriedSuccessfully)
        XCTAssertNil(controller.currentError)
    }

    func testRetryThatFailsAgainKeepsFailedStateAndAddsHistory() {
        let engine = MockAudioEngine()
        let list = tracks(["bad"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        let controller = makeController(list, engine: engine)
        controller.playWithRecovery()
        XCTAssertEqual(controller.retryCurrentTrack(), .stoppedByPolicy(trackID: list[0].id))
        XCTAssertEqual(controller.state, .failed(.corruptedFile))
        XCTAssertEqual(controller.errorHistory.count, 2)
    }

    func testRetryWithoutTrackReportsNoError() {
        let controller = PlaybackController(engine: MockAudioEngine())
        XCTAssertEqual(controller.retryCurrentTrack(), .noError)
    }

    func testSkipFailedTrackAtEndOfQueueStopsSafely() {
        let engine = MockAudioEngine()
        let list = tracks(["good", "bad"])
        engine.errorsByURL[list[1].url] = .cannotDecode
        let controller = makeController(list, engine: engine)
        controller.load(trackID: list[1].id)
        XCTAssertEqual(controller.skipFailedTrack(), .stoppedNoPlayableTrack(skippedTrackIDs: [list[1].id]))
        XCTAssertEqual(controller.state, .failed(.corruptedFile))
    }

    func testLoadedTrackWhoseEngineReportsPlayFalseStillStartsLikeRegularPlay() {
        let engine = MockAudioEngine()
        let list = tracks(["a", "b"])
        let controller = makeController(list, engine: engine)
        engine.playResult = false
        XCTAssertEqual(controller.playWithRecovery(), .playing)
        XCTAssertEqual(controller.state, .playing)
        XCTAssertTrue(controller.errorHistory.isEmpty)
    }

    func testRetryOnLoadedTrackStartsEvenWhenEngineReportsPlayFalse() {
        let engine = MockAudioEngine()
        let list = tracks(["a"])
        let controller = makeController(list, engine: engine)
        controller.loadCurrentTrack()
        engine.playResult = false
        XCTAssertEqual(controller.retryCurrentTrack(), .retrySucceeded(trackID: list[0].id))
        XCTAssertEqual(controller.state, .playing)
    }

    func testDismissedBannerReturnsWhenNewErrorOccurs() {
        let engine = MockAudioEngine()
        let list = tracks(["bad", "worse"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        engine.errorsByURL[list[1].url] = .cannotDecode
        let controller = makeController(list, engine: engine, policy: .manual)
        controller.playWithRecovery()
        XCTAssertNotNil(controller.visibleError)
        controller.dismissErrorBanner()
        XCTAssertNil(controller.visibleError)
        XCTAssertNotNil(controller.currentError)
        controller.retryCurrentTrack()
        XCTAssertNotNil(controller.visibleError)
        controller.clearErrorHistory()
        XCTAssertTrue(controller.errorHistory.isEmpty)
    }

    func testSuccessfulLoadClearsCurrentErrorBanner() {
        let engine = MockAudioEngine()
        let list = tracks(["bad", "good"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        let controller = makeController(list, engine: engine, policy: .manual)
        controller.playWithRecovery()
        XCTAssertNotNil(controller.currentError)
        XCTAssertTrue(controller.load(trackID: list[1].id))
        XCTAssertNil(controller.currentError)
        XCTAssertEqual(controller.errorHistory.count, 1)
    }

    func testFailedTrackDoesNotOverwriteResumePositionWithPreviousTrackTime() {
        let store = InMemoryResumePositionStore()
        let engine = MockAudioEngine()
        let list = tracks(["good", "bad"])
        engine.errorsByURL[list[1].url] = .cannotDecode
        let controller = makeController(list, engine: engine, policy: .manual, store: store)
        controller.play()
        engine.currentTime = 42
        controller.pause()
        XCTAssertEqual(store.position(for: list[0].id), 42)
        XCTAssertFalse(controller.load(trackID: list[1].id))
        controller.saveCurrentPosition()
        XCTAssertNil(store.position(for: list[1].id))
        XCTAssertEqual(store.position(for: list[0].id), 42)
    }

    func testRecoveryKeepsResumePositionOfRecoveredTrack() {
        let store = InMemoryResumePositionStore()
        let engine = MockAudioEngine()
        let list = tracks(["bad", "good"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        store.save(position: 30, duration: 100, for: list[1].id)
        let controller = makeController(list, engine: engine, store: store)
        XCTAssertTrue(controller.playWithRecovery().didRecover)
        XCTAssertEqual(controller.currentTime, 30)
        XCTAssertNil(store.position(for: list[0].id))
    }
}
