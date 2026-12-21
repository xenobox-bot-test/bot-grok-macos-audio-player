import XCTest
@testable import AudioPlayerCore

@MainActor
final class M5ControllerEdgeCaseTests: XCTestCase {
    private func tracks(_ names: [String]) -> [AudioTrack] {
        names.map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func makeController(
        _ list: [AudioTrack],
        engine: MockAudioEngine,
        policy: ErrorRecoveryPolicy = .automatic,
        store: InMemoryResumePositionStore? = nil,
        wraps: Bool = false
    ) -> PlaybackController {
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list.first?.id),
            engine: engine,
            resumeStore: store
        )
        controller.errorRecoveryPolicy = policy
        controller.wrapsAtBoundaries = wraps
        return controller
    }

    func testRecoveryDoesNotWrapToEarlierHealthyTrack() {
        let engine = MockAudioEngine()
        let list = tracks(["good", "bad"])
        engine.errorsByURL[list[1].url] = .cannotDecode
        let controller = makeController(list, engine: engine, wraps: true)
        controller.load(trackID: list[1].id)
        XCTAssertEqual(controller.recoverFromCurrentError(), .stoppedNoPlayableTrack(skippedTrackIDs: [list[1].id]))
        XCTAssertEqual(controller.currentTrack?.id, list[1].id)
        XCTAssertEqual(controller.state, .failed(.corruptedFile))
    }

    func testFailureLimitEqualToBrokenPrefixStopsJustBeforeHealthyTrack() {
        let engine = MockAudioEngine()
        let list = tracks(["a", "b", "c", "good"])
        for track in list.prefix(3) { engine.errorsByURL[track.url] = .cannotDecode }
        let controller = makeController(list, engine: engine, policy: ErrorRecoveryPolicy(consecutiveFailureLimit: 3))
        XCTAssertEqual(controller.playWithRecovery(), .stoppedAtFailureLimit(skippedTrackIDs: list.prefix(3).map(\.id)))
        XCTAssertFalse(engine.loadedURLs.contains(list[3].url))
        controller.errorRecoveryPolicy = ErrorRecoveryPolicy(consecutiveFailureLimit: 4)
        XCTAssertEqual(controller.recoverFromCurrentError(), .recovered(trackID: list[3].id, skippedTrackIDs: [list[2].id]))
        XCTAssertEqual(controller.state, .playing)
    }

    func testSwitchingFromManualToAutomaticPolicyAllowsRecovery() {
        let engine = MockAudioEngine()
        let list = tracks(["bad", "good"])
        engine.errorsByURL[list[0].url] = .unsupportedFormat
        let controller = makeController(list, engine: engine, policy: .manual)
        XCTAssertEqual(controller.playWithRecovery(), .stoppedByPolicy(trackID: list[0].id))
        controller.errorRecoveryPolicy = .automatic
        XCTAssertEqual(controller.playWithRecovery(), .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.state, .playing)
        XCTAssertNil(controller.currentError)
    }

    func testSwitchingToManualPolicyStopsAtNextFailure() {
        let engine = MockAudioEngine()
        let list = tracks(["bad", "good"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        let controller = makeController(list, engine: engine)
        controller.errorRecoveryPolicy = .manual
        XCTAssertEqual(controller.playWithRecovery(), .stoppedByPolicy(trackID: list[0].id))
        XCTAssertEqual(controller.errorHistory.count, 1)
    }

    func testUnknownEngineErrorIsRecordedAsUnknownKind() {
        struct OddError: Error {}
        let engine = MockAudioEngine()
        let list = tracks(["odd"])
        engine.errorsByURL[list[0].url] = .nothingLoaded
        let controller = makeController(list, engine: engine)
        controller.loadCurrentTrack()
        guard case .failed(.unknown) = controller.state else { return XCTFail("expected unknown failure") }
        guard case .unknown = controller.errorHistory.first?.kind else { return XCTFail("expected unknown kind") }
        _ = OddError()
    }

    func testRepeatedRecoveryCallsAfterStoppingDoNotLoopForever() {
        let engine = MockAudioEngine()
        let list = tracks(["a", "b"])
        for track in list { engine.errorsByURL[track.url] = .fileNotFound }
        let controller = makeController(list, engine: engine)
        XCTAssertEqual(controller.playWithRecovery(), .stoppedNoPlayableTrack(skippedTrackIDs: list.map(\.id)))
        let loadsAfterFirst = engine.loadedURLs.count
        XCTAssertEqual(controller.playWithRecovery(), .stoppedNoPlayableTrack(skippedTrackIDs: [list[1].id]))
        XCTAssertEqual(engine.loadedURLs.count, loadsAfterFirst)
        guard case .failed = controller.state else { return XCTFail("expected failed state") }
    }

    func testDismissedBannerStaysDismissedUntilAnotherError() {
        let engine = MockAudioEngine()
        let list = tracks(["bad"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        let controller = makeController(list, engine: engine, policy: .manual)
        controller.playWithRecovery()
        controller.dismissErrorBanner()
        controller.dismissErrorBanner()
        XCTAssertNil(controller.visibleError)
        XCTAssertTrue(controller.isErrorBannerDismissed)
    }

    func testClearingHistoryKeepsCurrentErrorVisible() {
        let engine = MockAudioEngine()
        let list = tracks(["bad"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        let controller = makeController(list, engine: engine, policy: .manual)
        controller.playWithRecovery()
        controller.clearErrorHistory()
        XCTAssertTrue(controller.errorHistory.isEmpty)
        XCTAssertTrue(controller.failedTrackIDs.isEmpty)
        XCTAssertNotNil(controller.visibleError)
    }

    func testSkipFailedTrackSkipsOverFollowingBrokenTracks() {
        let engine = MockAudioEngine()
        let list = tracks(["a", "b", "c", "good"])
        for track in list.prefix(3) { engine.errorsByURL[track.url] = .cannotDecode }
        let controller = makeController(list, engine: engine, policy: .manual)
        controller.playWithRecovery()
        XCTAssertEqual(controller.skipFailedTrack(), .recovered(trackID: list[3].id, skippedTrackIDs: list.prefix(3).map(\.id)))
        XCTAssertEqual(controller.state, .playing)
    }

    func testSkipFailedTrackRespectsFailureLimit() {
        let engine = MockAudioEngine()
        let list = tracks(["a", "b", "c", "good"])
        for track in list.prefix(3) { engine.errorsByURL[track.url] = .cannotDecode }
        let controller = makeController(list, engine: engine, policy: ErrorRecoveryPolicy(automaticallySkipsToNextPlayableTrack: false, consecutiveFailureLimit: 2))
        controller.playWithRecovery()
        XCTAssertEqual(controller.skipFailedTrack(), .stoppedAtFailureLimit(skippedTrackIDs: [list[0].id, list[1].id]))
    }

    func testRetryWhilePlayingHealthyTrackRestartsIt() {
        let engine = MockAudioEngine()
        let list = tracks(["good"])
        let controller = makeController(list, engine: engine)
        controller.play()
        XCTAssertEqual(controller.retryCurrentTrack(), .retrySucceeded(trackID: list[0].id))
        XCTAssertEqual(controller.state, .playing)
        XCTAssertTrue(controller.errorHistory.isEmpty)
    }

    func testResumePositionOfFailedTrackIsNeverCreatedByRecovery() {
        let store = InMemoryResumePositionStore()
        let engine = MockAudioEngine()
        let list = tracks(["bad", "worse", "good"])
        engine.errorsByURL[list[0].url] = .cannotDecode
        engine.errorsByURL[list[1].url] = .unsupportedFormat
        let controller = makeController(list, engine: engine, store: store)
        XCTAssertTrue(controller.playWithRecovery().didRecover)
        XCTAssertTrue(store.savedTrackIDs.isEmpty)
        engine.currentTime = 20
        controller.pause()
        XCTAssertEqual(store.savedTrackIDs, [list[2].id])
    }

    func testPlayWithRecoveryWhilePausedResumesPlayback() {
        let engine = MockAudioEngine()
        let list = tracks(["good"])
        let controller = makeController(list, engine: engine)
        controller.play()
        controller.pause()
        XCTAssertEqual(controller.playWithRecovery(), .playing)
        XCTAssertEqual(controller.state, .playing)
    }

    func testPlayWithRecoveryAfterStopKeepsStoppedTrackPlayable() {
        let engine = MockAudioEngine()
        let list = tracks(["good"])
        let controller = makeController(list, engine: engine)
        controller.play()
        controller.stop()
        XCTAssertEqual(controller.playWithRecovery(), .playing)
        XCTAssertEqual(controller.state, .playing)
    }
}

@MainActor
final class M5RealFileEdgeCaseTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("m5-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func goodWAV(_ name: String, ext: String = "wav") throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension(ext)
        try SilentWAV.data(duration: 30).write(to: url)
        return AudioTrack(url: url, duration: 30)
    }

    private func write(_ name: String, ext: String, data: Data) throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension(ext)
        try data.write(to: url)
        return AudioTrack(url: url)
    }

    func testUppercaseUnsupportedExtensionIsSkipped() throws {
        let list = [try write("NOTES", ext: "TXT", data: Data("text".utf8)), try goodWAV("good")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        XCTAssertEqual(controller.playWithRecovery(), .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.errorHistory.first?.kind, .unsupportedFormat)
    }

    func testUppercaseWAVExtensionIsPlayable() throws {
        let list = [try goodWAV("LOUD", ext: "WAV")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        XCTAssertEqual(controller.playWithRecovery(), .playing)
        XCTAssertTrue(controller.errorHistory.isEmpty)
    }

    func testTruncatedWAVHeaderIsCorruptedAndSkipped() throws {
        let truncated = SilentWAV.data(duration: 1).prefix(20)
        let list = [try write("truncated", ext: "wav", data: Data(truncated)), try goodWAV("good")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        XCTAssertEqual(controller.playWithRecovery(), .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.errorHistory.first?.kind, .corruptedFile)
    }

    func testDirectoryNamedLikeWAVIsSkippedAsCorrupted() throws {
        let dir = directory.appendingPathComponent("folder").appendingPathExtension("wav")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let list = [AudioTrack(url: dir), try goodWAV("good")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        let outcome = controller.playWithRecovery()
        XCTAssertEqual(outcome, .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.errorHistory.count, 1)
    }

    func testFileWithoutExtensionIsUnsupportedAndSkipped() throws {
        let url = directory.appendingPathComponent("noextension")
        try Data("x".utf8).write(to: url)
        let list = [AudioTrack(url: url), try goodWAV("good")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        XCTAssertEqual(controller.playWithRecovery(), .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.errorHistory.first?.kind, .unsupportedFormat)
    }

    func testManualPolicyOnRealBrokenFileThenSkipRecovers() throws {
        let list = [try write("bad", ext: "wav", data: Data("junk".utf8)), try write("notes", ext: "xyz", data: Data("x".utf8)), try goodWAV("good")]
        let controller = PlaybackController(playlist: Playlist(tracks: list, currentTrackID: list[0].id), engine: AVFoundationAudioEngine())
        controller.errorRecoveryPolicy = .manual
        XCTAssertEqual(controller.playWithRecovery(), .stoppedByPolicy(trackID: list[0].id))
        XCTAssertEqual(controller.skipFailedTrack(), .recovered(trackID: list[2].id, skippedTrackIDs: [list[0].id, list[1].id]))
        XCTAssertEqual(controller.errorHistory.map(\.kind), [.corruptedFile, .unsupportedFormat])
    }

    func testRecoveredTrackKeepsItsResumePositionFromFileStore() throws {
        let storeURL = directory.appendingPathComponent("resume.json")
        let list = [try write("bad", ext: "wav", data: Data("junk".utf8)), try goodWAV("good")]
        let seed = FileResumePositionStore(fileURL: storeURL)
        seed.save(position: 12.0, duration: 30, for: list[1].id)
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list[0].id),
            engine: AVFoundationAudioEngine(),
            resumeStore: FileResumePositionStore(fileURL: storeURL)
        )
        XCTAssertTrue(controller.playWithRecovery().didRecover)
        XCTAssertEqual(controller.currentTime, 12.0, accuracy: 0.05)
    }
}
