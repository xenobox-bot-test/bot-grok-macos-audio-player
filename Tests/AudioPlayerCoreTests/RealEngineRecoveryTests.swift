import XCTest
@testable import AudioPlayerCore

@MainActor
final class RealEngineRecoveryTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("m5-recovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func goodWAV(_ name: String) throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: 2).write(to: url)
        return AudioTrack(url: url, duration: 2)
    }

    private func corruptWAV(_ name: String) throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try Data("this is not audio".utf8).write(to: url)
        return AudioTrack(url: url)
    }

    private func unsupported(_ name: String, ext: String) throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension(ext)
        try Data("plain text".utf8).write(to: url)
        return AudioTrack(url: url)
    }

    private func missing(_ name: String) -> AudioTrack {
        AudioTrack(url: directory.appendingPathComponent(name).appendingPathExtension("wav"))
    }

    func testMixedQueueRecoversToRealWAVBySkippingBrokenFiles() throws {
        let list = [
            try corruptWAV("corrupt"),
            try unsupported("notes", ext: "txt"),
            try unsupported("data", ext: "xyz"),
            missing("gone"),
            try goodWAV("good")
        ]
        let store = InMemoryResumePositionStore()
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list[0].id),
            engine: AVFoundationAudioEngine(),
            resumeStore: store
        )
        XCTAssertFalse(controller.loadCurrentTrack())
        XCTAssertEqual(controller.state, .failed(.corruptedFile))
        let outcome = controller.recoverFromCurrentError()
        XCTAssertEqual(outcome, .recovered(trackID: list[4].id, skippedTrackIDs: list.prefix(4).map(\.id)))
        XCTAssertEqual(controller.currentTrack?.id, list[4].id)
        XCTAssertEqual(controller.duration, 2, accuracy: 0.1)
        XCTAssertEqual(controller.errorHistory.map(\.kind), [.corruptedFile, .unsupportedFormat, .unsupportedFormat, .missingFile])
        XCTAssertNil(controller.currentError)
        for track in list.prefix(4) {
            XCTAssertNil(store.position(for: track.id))
        }
    }

    func testPlayWithRecoveryFromIdleSkipsBrokenFirstTrack() throws {
        let list = [try unsupported("readme", ext: "txt"), try goodWAV("good")]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list[0].id),
            engine: AVFoundationAudioEngine()
        )
        let outcome = controller.playWithRecovery()
        XCTAssertEqual(outcome, .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.currentTrack?.id, list[1].id)
    }

    func testFullyBrokenRealQueueStopsSafely() throws {
        let list = [try corruptWAV("a"), try unsupported("b", ext: "txt"), missing("c"), try corruptWAV("d")]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list[0].id),
            engine: AVFoundationAudioEngine()
        )
        let outcome = controller.playWithRecovery()
        XCTAssertEqual(outcome, .stoppedNoPlayableTrack(skippedTrackIDs: list.map(\.id)))
        guard case .failed = controller.state else { return XCTFail("expected failed state") }
        XCTAssertEqual(controller.errorHistory.count, 4)
        XCTAssertEqual(controller.currentTrack?.id, list[3].id)
    }

    func testRealQueueStopsAtConsecutiveFailureLimit() throws {
        let list = [try corruptWAV("a"), try corruptWAV("b"), try corruptWAV("c"), try goodWAV("good")]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list[0].id),
            engine: AVFoundationAudioEngine()
        )
        controller.errorRecoveryPolicy = ErrorRecoveryPolicy(consecutiveFailureLimit: 2)
        let outcome = controller.playWithRecovery()
        XCTAssertEqual(outcome, .stoppedAtFailureLimit(skippedTrackIDs: [list[0].id, list[1].id]))
        XCTAssertEqual(controller.currentTrack?.id, list[1].id)
    }

    func testRetryAfterRepairingRealFileClearsError() throws {
        let broken = try corruptWAV("repair")
        let controller = PlaybackController(
            playlist: Playlist(tracks: [broken], currentTrackID: broken.id),
            engine: AVFoundationAudioEngine()
        )
        XCTAssertFalse(controller.playWithRecovery().didRecover)
        XCTAssertNotNil(controller.currentError)
        try SilentWAV.data(duration: 1).write(to: broken.url)
        XCTAssertEqual(controller.retryCurrentTrack(), .retrySucceeded(trackID: broken.id))
        XCTAssertNil(controller.currentError)
        XCTAssertEqual(controller.errorHistory.first?.result, .retriedSuccessfully)
    }

    func testZeroByteWAVIsTreatedAsCorruptedAndSkipped() throws {
        let url = directory.appendingPathComponent("zero").appendingPathExtension("wav")
        try Data().write(to: url)
        let list = [AudioTrack(url: url), try goodWAV("good")]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: list[0].id),
            engine: AVFoundationAudioEngine()
        )
        let outcome = controller.playWithRecovery()
        XCTAssertEqual(outcome, .recovered(trackID: list[1].id, skippedTrackIDs: [list[0].id]))
        XCTAssertEqual(controller.errorHistory.first?.kind, .corruptedFile)
    }
}
