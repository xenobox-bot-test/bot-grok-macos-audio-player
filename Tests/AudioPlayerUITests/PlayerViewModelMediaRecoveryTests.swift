import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMediaRecoveryTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makeModel(tracks: [AudioTrack], store: (any LibraryStore)? = nil) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: tracks,
            controller: controller,
            libraryStore: store ?? InMemoryLibraryStore(tracks: tracks)
        )
    }

    func testScanQuarantineUndoRelinkAndPersistence() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let brokenURL = tempDir.appendingPathComponent("ep_corrupt.mp3")
        try Data("BROKEN_HEADER_DATA".utf8).write(to: brokenURL)
        let track = AudioTrack(url: brokenURL, title: "Broken Episode", album: "Tech Pod", duration: 1200, kind: .podcast)

        let backupDir = tempDir.appendingPathComponent("backups")
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let goodURL = backupDir.appendingPathComponent("ep_corrupt.mp3")
        try Data([0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]).write(to: goodURL)

        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [track], store: fileStore)
        model.presentMediaRecovery()

        XCTAssertTrue(model.isMediaRecoveryPresented)
        XCTAssertEqual(model.mediaRecoveryFindings.count, 1)
        XCTAssertEqual(model.mediaRecoveryFindings[0].reason, .corruptHeader)

        XCTAssertTrue(model.quarantineMediaTrack(
            trackID: track.id,
            reason: .corruptHeader,
            detail: model.mediaRecoveryFindings[0].detail
        ))
        XCTAssertTrue(model.isTrackHidden(track.id))
        XCTAssertEqual(model.mediaRecoveryPreferences.quarantinedRecords.count, 1)

        XCTAssertTrue(model.undoLastMediaQuarantine())
        XCTAssertFalse(model.isTrackHidden(track.id))
        XCTAssertTrue(model.mediaRecoveryPreferences.quarantinedRecords.isEmpty)

        XCTAssertTrue(model.quarantineMediaTrack(
            trackID: track.id,
            reason: .corruptHeader,
            detail: "Corrupt MP3"
        ))

        let candidates = model.scanRelinkCandidates(forQuarantinedTrackID: track.id, in: backupDir)
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates[0].confidenceScore, 100)

        XCTAssertTrue(model.applyRelinkReplacement(trackID: track.id, replacementURL: goodURL))
        XCTAssertFalse(model.isTrackHidden(track.id))
        XCTAssertTrue(model.mediaRecoveryFindings.isEmpty)
        XCTAssertEqual(model.library.first(where: { $0.id == track.id })?.url, goodURL)

        let auditMD = try XCTUnwrap(model.copyMediaRecoveryAuditMarkdown())
        XCTAssertTrue(auditMD.contains("Broken Episode"))

        let reloaded = FileLibraryStore(fileURL: storeURL).loadMediaRecoveryPreferences()
        XCTAssertTrue(reloaded.quarantinedRecords.isEmpty)
        XCTAssertFalse(reloaded.auditLog.isEmpty)
    }

    func testInvalidReplacementAndCorruptStoreGuard() throws {
        let corruptStoreURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("bad".utf8).write(to: corruptStoreURL)
        let corruptStore = FileLibraryStore(fileURL: corruptStoreURL)
        _ = corruptStore.loadLibrary()
        XCTAssertNotNil(corruptStore.corruptionBackupURL)

        let badFile = tempDir.appendingPathComponent("bad.mp3")
        try Data("nope".utf8).write(to: badFile)
        let track = AudioTrack(url: badFile, title: "Bad Ep", duration: 300, kind: .podcast)

        let model = makeModel(tracks: [track], store: corruptStore)
        XCTAssertFalse(model.undoLastMediaQuarantine())
        XCTAssertNotNil(model.mediaRecoveryErrorText)

        XCTAssertFalse(model.applyRelinkReplacement(trackID: track.id, replacementURL: badFile))
        XCTAssertNotNil(model.mediaRecoveryErrorText)

        XCTAssertTrue(model.quarantineMediaTrack(trackID: track.id, reason: .corruptHeader, detail: "Bad"))
        XCTAssertTrue(corruptStore.loadMediaRecoveryPreferences().quarantinedRecords.isEmpty)
    }
}
