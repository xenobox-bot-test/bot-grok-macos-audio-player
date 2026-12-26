import XCTest
@testable import AudioPlayerCore

final class MediaRecoveryVaultTests: XCTestCase {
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

    func testBinaryHeaderInspectionAcrossValidAndCorruptFiles() throws {
        let validMP3 = tempDir.appendingPathComponent("valid.mp3")
        try Data([0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]).write(to: validMP3)
        if case .valid(let format, let size) = MediaRecoveryVaultEngine.inspectAudioFile(at: validMP3) {
            XCTAssertEqual(format, "MP3 (ID3)")
            XCTAssertEqual(size, 10)
        } else {
            return XCTFail("Expected valid MP3")
        }

        let validWAV = tempDir.appendingPathComponent("valid.wav")
        try Data([0x52, 0x49, 0x46, 0x46, 0x24, 0x00, 0x00, 0x00, 0x57, 0x41, 0x56, 0x45]).write(to: validWAV)
        XCTAssertTrue(MediaRecoveryVaultEngine.inspectAudioFile(at: validWAV).isValid)

        let validFLAC = tempDir.appendingPathComponent("valid.flac")
        try Data([0x66, 0x4C, 0x61, 0x43, 0x00, 0x00, 0x00, 0x22]).write(to: validFLAC)
        XCTAssertTrue(MediaRecoveryVaultEngine.inspectAudioFile(at: validFLAC).isValid)

        let corruptMP3 = tempDir.appendingPathComponent("corrupt.mp3")
        try Data("NOT_AN_AUDIO_FILE".utf8).write(to: corruptMP3)
        if case .invalid(let reason, _) = MediaRecoveryVaultEngine.inspectAudioFile(at: corruptMP3) {
            XCTAssertEqual(reason, .corruptHeader)
        } else {
            return XCTFail("Expected corruptHeader")
        }

        let zeroByte = tempDir.appendingPathComponent("empty.mp3")
        try Data().write(to: zeroByte)
        if case .invalid(let reason, _) = MediaRecoveryVaultEngine.inspectAudioFile(at: zeroByte) {
            XCTAssertEqual(reason, .zeroByteFile)
        } else {
            return XCTFail("Expected zeroByteFile")
        }

        let unsupported = tempDir.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: unsupported)
        if case .invalid(let reason, _) = MediaRecoveryVaultEngine.inspectAudioFile(at: unsupported) {
            XCTAssertEqual(reason, .unsupportedFormat)
        } else {
            return XCTFail("Expected unsupportedFormat")
        }

        let missing = tempDir.appendingPathComponent("gone.mp3")
        if case .invalid(let reason, _) = MediaRecoveryVaultEngine.inspectAudioFile(at: missing) {
            XCTAssertEqual(reason, .missingFile)
        } else {
            return XCTFail("Expected missingFile")
        }
    }

    func testQuarantineCandidateDiscoveryValidationAuditAndCodableRoundTrip() throws {
        let brokenURL = tempDir.appendingPathComponent("episode_42.mp3")
        try Data("corrupted-bytes".utf8).write(to: brokenURL)
        let track = AudioTrack(url: brokenURL, title: "Episode 42 Swift", album: "Swift Pod", duration: 1800, kind: .podcast)

        let findings = MediaRecoveryVaultEngine.scanTracks([track], quarantinedIDs: [], titleProvider: { $0.title })
        XCTAssertEqual(findings.count, 1)
        XCTAssertEqual(findings[0].reason, .corruptHeader)

        var prefs = MediaRecoveryPreferences.standard
        prefs = try MediaRecoveryVaultEngine.quarantineTrack(
            track,
            title: track.title,
            reason: .corruptHeader,
            detail: findings[0].detail,
            wasHiddenBefore: false,
            in: prefs
        ).get()
        XCTAssertEqual(prefs.quarantinedRecords.count, 1)
        XCTAssertEqual(prefs.auditLog.count, 1)

        if case .failure(let err) = MediaRecoveryVaultEngine.quarantineTrack(
            track,
            title: track.title,
            reason: .corruptHeader,
            detail: "dup",
            wasHiddenBefore: false,
            in: prefs
        ) {
            XCTAssertEqual(err, .alreadyQuarantined)
        } else {
            return XCTFail("Expected alreadyQuarantined")
        }

        let backupDir = tempDir.appendingPathComponent("backup")
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let exactReplacement = backupDir.appendingPathComponent("episode_42.mp3")
        try Data([0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]).write(to: exactReplacement)
        let badBackup = backupDir.appendingPathComponent("bad_backup.mp3")
        try Data("garbage".utf8).write(to: badBackup)

        let candidates = try MediaRecoveryVaultEngine.findRelinkCandidates(
            for: prefs.quarantinedRecords[0],
            in: backupDir
        ).get()
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates[0].confidenceScore, 100)
        XCTAssertEqual(candidates[0].url.lastPathComponent, "episode_42.mp3")

        let validated = try MediaRecoveryVaultEngine.validateReplacement(track: track, replacementURL: exactReplacement).get()
        XCTAssertEqual(validated.id, track.id)
        XCTAssertEqual(validated.url, exactReplacement)

        prefs = MediaRecoveryVaultEngine.recordRelinkSuccess(
            trackID: track.id,
            trackTitle: track.title,
            replacementURL: exactReplacement,
            in: prefs
        )
        XCTAssertTrue(prefs.quarantinedRecords.isEmpty)
        XCTAssertEqual(prefs.auditLog.count, 2)

        let markdown = try MediaRecoveryVaultEngine.exportAuditLogMarkdown(from: prefs).get()
        XCTAssertTrue(markdown.contains("Relinked"))

        let encoded = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(MediaRecoveryPreferences.self, from: encoded)
        XCTAssertEqual(decoded, prefs)
    }
}
