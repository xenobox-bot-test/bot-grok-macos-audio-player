import Foundation
import XCTest
@testable import AudioPlayerCore

final class QueueSnapshotTests: XCTestCase {
    private func makeTrack(title: String, artist: String = "Show", duration: TimeInterval = 300) -> AudioTrack {
        AudioTrack(
            url: URL(fileURLWithPath: "/lib/\(title).mp3"),
            title: title,
            artist: artist,
            duration: duration,
            kind: .podcast
        )
    }

    func testCaptureDeduplicatesTracksAndClampsPosition() {
        let first = makeTrack(title: "Ep1", duration: 180)
        let second = makeTrack(title: "Ep2", duration: 240)
        let result = QueueSnapshotCatalog.capture(
            name: "  Morning Commute  ",
            note: "  Coffee run  ",
            queue: [first, first, second],
            currentTrackID: first.id,
            currentTime: 999,
            existing: [],
            now: Date(timeIntervalSince1970: 1000)
        )
        guard case .success(let snapshot) = result else {
            return XCTFail("Expected capture to succeed")
        }
        XCTAssertEqual(snapshot.name, "Morning Commute")
        XCTAssertEqual(snapshot.note, "Coffee run")
        XCTAssertEqual(snapshot.entries.map(\.trackID), [first.id, second.id])
        XCTAssertEqual(snapshot.currentTrackID, first.id)
        XCTAssertEqual(snapshot.currentTime, 180)
        XCTAssertEqual(snapshot.totalDuration, 420)
    }

    func testCaptureRejectsEmptyQueueEmptyNameLongNameAndDuplicateName() {
        let track = makeTrack(title: "Ep1")
        XCTAssertEqual(
            QueueSnapshotCatalog.capture(name: "Mix", queue: [], currentTrackID: nil, currentTime: 0, existing: []),
            .failure(.emptyQueue)
        )
        XCTAssertEqual(
            QueueSnapshotCatalog.capture(name: "   ", queue: [track], currentTrackID: track.id, currentTime: 0, existing: []),
            .failure(.emptyName)
        )
        let longName = String(repeating: "a", count: QueueSnapshotCatalog.maximumNameLength + 1)
        XCTAssertEqual(
            QueueSnapshotCatalog.capture(name: longName, queue: [track], currentTrackID: track.id, currentTime: 0, existing: []),
            .failure(.nameTooLong)
        )
        let existing = QueueSnapshot(name: "Deep Work", entries: [QueueSnapshotEntry(track: track)])
        XCTAssertEqual(
            QueueSnapshotCatalog.capture(name: "deep work", queue: [track], currentTrackID: track.id, currentTime: 0, existing: [existing]),
            .failure(.duplicateName)
        )
    }

    func testResolveSeparatesAvailableAndMissingTracksAndFallsBackCurrentTrack() {
        let missing = makeTrack(title: "Deleted", duration: 120)
        let present = makeTrack(title: "Present", duration: 240)
        let snapshot = QueueSnapshot(
            name: "Mixed",
            entries: [QueueSnapshotEntry(track: missing), QueueSnapshotEntry(track: present)],
            currentTrackID: missing.id,
            currentTime: 65
        )
        let resolution = QueueSnapshotCatalog.resolve(snapshot, against: [present])
        XCTAssertEqual(resolution.availableTracks, [present])
        XCTAssertEqual(resolution.missingEntries.map(\.trackID), [missing.id])
        XCTAssertEqual(resolution.resolvedCurrentTrackID, present.id)
        XCTAssertEqual(resolution.resolvedCurrentTime, 0)
    }

    func testFileStoreRoundTripsAndBacksUpCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("queue-snapshots.json")
        let store = FileQueueSnapshotStore(fileURL: fileURL)
        let track = makeTrack(title: "Saved Ep", duration: 360)
        let snapshot = QueueSnapshot(
            name: "Evening",
            note: "Wind down",
            entries: [QueueSnapshotEntry(track: track)],
            currentTrackID: track.id,
            currentTime: 42,
            createdAt: Date(timeIntervalSince1970: 2000),
            updatedAt: Date(timeIntervalSince1970: 2000)
        )
        store.saveQueueSnapshots([snapshot])
        let loaded = store.loadQueueSnapshotsWithRecovery()
        XCTAssertNil(loaded.recoveryWarning)
        XCTAssertEqual(loaded.snapshots, [snapshot])

        try Data("not-valid-json{{{".utf8).write(to: fileURL)
        let recovered = store.loadQueueSnapshotsWithRecovery()
        XCTAssertEqual(recovered.snapshots, [])
        XCTAssertNotNil(recovered.recoveryWarning)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: fileURL).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testExportTextIncludesNameNoteAndSavedPosition() {
        let track = makeTrack(title: "Focus Ep", artist: "Host", duration: 600)
        let snapshot = QueueSnapshot(
            name: "Focus",
            note: "Coding playlist",
            entries: [QueueSnapshotEntry(track: track)],
            currentTrackID: track.id,
            currentTime: 95
        )
        let text = QueueSnapshotCatalog.exportText(for: snapshot)
        XCTAssertTrue(text.contains("Focus"))
        XCTAssertTrue(text.contains("Coding playlist"))
        XCTAssertTrue(text.contains("Focus Ep — Host (10:00) [Saved at 1:35]"))
    }
}
