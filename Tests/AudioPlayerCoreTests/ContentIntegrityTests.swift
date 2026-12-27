import Foundation
import XCTest
@testable import AudioPlayerCore

final class ContentIntegrityTests: XCTestCase {
    private var directory: URL!
    private var library: URL!
    private var backups: URL!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("content-integrity-\(UUID().uuidString)", isDirectory: true)
        library = directory.appendingPathComponent("library", isDirectory: true)
        backups = directory.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: backups, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func track(_ name: String = "episode.mp3", content: String = "original") throws -> AudioTrack {
        let url = library.appendingPathComponent(name)
        try Data(content.utf8).write(to: url)
        return AudioTrack(url: url, title: name, duration: 30, kind: .podcast)
    }

    private func baseline(_ track: AudioTrack) throws -> ContentIntegrityBaseline {
        ContentIntegrityBaseline(
            trackID: track.id,
            path: ContentIntegrity.path(of: track.url),
            fingerprint: try AudioContentHasher.fingerprint(of: track.url),
            recordedAt: now
        )
    }

    func testScanDetectsSameSizeChangesMissingAndUnreadableFiles() throws {
        let unchanged = try track("same.mp3")
        let changed = try track("changed.mp3")
        let missing = try track("missing.mp3")
        let unreadable = try track("folder.mp3")
        let fresh = try track("fresh.mp3")
        let baselines = try [unchanged, changed, missing, unreadable].map(baseline)
        try Data("modified".utf8).write(to: changed.url)
        try FileManager.default.removeItem(at: missing.url)
        try FileManager.default.removeItem(at: unreadable.url)
        try FileManager.default.createDirectory(at: unreadable.url, withIntermediateDirectories: false)

        let entries = try ContentIntegrity.scan(
            tracks: [unchanged, changed, missing, unreadable, fresh, unchanged],
            baselines: baselines
        )
        XCTAssertEqual(entries.map(\.status), [.unchanged, .changed, .missing, .unreadable, .unrecorded])
        XCTAssertEqual(entries[1].current?.byteCount, baselines[1].fingerprint.byteCount)
        XCTAssertNotEqual(entries[1].current?.sha256, baselines[1].fingerprint.sha256)
        XCTAssertNil(entries[2].current)
    }

    func testRelocatedTrackIsReportedSeparately() throws {
        let original = try track()
        let saved = try baseline(original)
        let movedURL = library.appendingPathComponent("moved.mp3")
        try FileManager.default.moveItem(at: original.url, to: movedURL)
        let moved = AudioTrack(id: original.id, url: movedURL, title: original.title, duration: 30, kind: .podcast)
        let entry = try ContentIntegrity.inspect(track: moved, baseline: saved)
        XCTAssertEqual(entry.status, .relocated)
        XCTAssertEqual(entry.current, saved.fingerprint)
        XCTAssertThrowsError(try ContentIntegrity.restore(track: moved, entry: entry, baseline: saved, from: backups)) {
            XCTAssertEqual($0 as? ContentIntegrityError, .fileChanged)
        }
    }

    func testRestoreChangedFilePreservesPreviousContent() throws {
        let audio = try track()
        let saved = try baseline(audio)
        let nested = backups.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("different".utf8).write(to: backups.appendingPathComponent("episode.mp3"))
        try Data("XXXXXXXX".utf8).write(to: backups.appendingPathComponent("same-size.mp3"))
        let good = nested.appendingPathComponent("renamed.mp3")
        try Data("original".utf8).write(to: good)
        try Data("modified".utf8).write(to: audio.url)
        let entry = try ContentIntegrity.inspect(track: audio, baseline: saved)

        let result = try ContentIntegrity.restore(track: audio, entry: entry, baseline: saved, from: backups)
        XCTAssertEqual(result.source.resolvingSymlinksInPath(), good.resolvingSymlinksInPath())
        XCTAssertEqual(try String(contentsOf: audio.url, encoding: .utf8), "original")
        let preserved = try XCTUnwrap(result.preservedFile)
        XCTAssertEqual(try String(contentsOf: preserved, encoding: .utf8), "modified")
        XCTAssertEqual(result.entry.status, .unchanged)
        XCTAssertTrue(FileManager.default.fileExists(atPath: good.path))
    }

    func testRestoreMissingFile() throws {
        let audio = try track()
        let saved = try baseline(audio)
        try FileManager.default.copyItem(at: audio.url, to: backups.appendingPathComponent("copy.mp3"))
        try FileManager.default.removeItem(at: audio.url)
        let entry = try ContentIntegrity.inspect(track: audio, baseline: saved)
        let result = try ContentIntegrity.restore(track: audio, entry: entry, baseline: saved, from: backups)
        XCTAssertNil(result.preservedFile)
        XCTAssertEqual(try AudioContentHasher.fingerprint(of: audio.url), saved.fingerprint)

        let restored = try ContentIntegrity.inspect(track: audio, baseline: saved)
        XCTAssertThrowsError(try ContentIntegrity.restore(track: audio, entry: restored, baseline: saved, from: backups)) {
            XCTAssertEqual($0 as? ContentIntegrityError, .notRestorable)
        }
    }

    func testRestoreRejectsMissingMatchesAndFilesChangedAfterScan() throws {
        let audio = try track()
        let saved = try baseline(audio)
        try Data("modified".utf8).write(to: audio.url)
        let entry = try ContentIntegrity.inspect(track: audio, baseline: saved)
        XCTAssertThrowsError(try ContentIntegrity.restore(track: audio, entry: entry, baseline: saved, from: backups)) {
            XCTAssertEqual($0 as? ContentIntegrityError, .noMatchingBackup)
        }
        XCTAssertThrowsError(try ContentIntegrity.findBackup(for: saved, in: directory.appendingPathComponent("absent"))) {
            XCTAssertEqual($0 as? ContentIntegrityError, .invalidBackupFolder)
        }

        try Data("original".utf8).write(to: backups.appendingPathComponent("copy.mp3"))
        try Data("newer change".utf8).write(to: audio.url)
        XCTAssertThrowsError(try ContentIntegrity.restore(track: audio, entry: entry, baseline: saved, from: backups)) {
            XCTAssertEqual($0 as? ContentIntegrityError, .fileChanged)
        }
        XCTAssertEqual(try String(contentsOf: audio.url, encoding: .utf8), "newer change")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: library.path), ["episode.mp3"])
    }

    func testRestoreDoesNotReplaceSymbolicLinks() throws {
        let audio = try track()
        let link = library.appendingPathComponent("link.mp3")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: audio.url)
        let linked = AudioTrack(url: link, title: "Link", duration: 30)
        let saved = try baseline(linked)
        try Data("modified".utf8).write(to: audio.url)
        let entry = try ContentIntegrity.inspect(track: linked, baseline: saved)
        XCTAssertThrowsError(try ContentIntegrity.restore(track: linked, entry: entry, baseline: saved, from: backups)) {
            XCTAssertEqual($0 as? ContentIntegrityError, .symbolicLink)
        }
    }

    func testEmptyAndCancelledScansThrow() throws {
        XCTAssertThrowsError(try ContentIntegrity.scan(tracks: [], baselines: [])) {
            XCTAssertEqual($0 as? ContentIntegrityError, .noTracks)
        }
        let audio = try track()
        XCTAssertThrowsError(try ContentIntegrity.scan(tracks: [audio], baselines: [], isCancelled: { true })) {
            XCTAssertTrue($0 is CancellationError)
        }
    }

    func testFilteringAndCSVReport() throws {
        let first = try track("first.mp3")
        let second = try track("second.mp3")
        let saved = try baseline(first)
        try Data("modified".utf8).write(to: first.url)
        let entries = try ContentIntegrity.scan(
            tracks: [first, second],
            titles: [first.id: "=SUM(1,2) \"quoted\""],
            baselines: [saved]
        )
        XCTAssertEqual(ContentIntegrity.visibleEntries(entries, filter: .attention, search: "").map(\.id), [first.id])
        XCTAssertEqual(ContentIntegrity.visibleEntries(entries, filter: .unrecorded, search: "SECOND").map(\.id), [second.id])
        XCTAssertTrue(ContentIntegrity.visibleEntries(entries, filter: .all, search: "nothing here").isEmpty)

        let csv = ContentIntegrity.csv(entries: entries, baselines: [saved])
        XCTAssertTrue(csv.contains("\"'=SUM(1,2) \"\"quoted\"\"\""))
        XCTAssertTrue(csv.contains(saved.fingerprint.sha256))
        let report = directory.appendingPathComponent("report.csv")
        try ContentIntegrity.writeReport(csv, to: report, tracks: [first, second])
        XCTAssertEqual(try String(contentsOf: report, encoding: .utf8), csv)
        XCTAssertThrowsError(try ContentIntegrity.writeReport(csv, to: first.url, tracks: [first])) {
            XCTAssertEqual($0 as? ContentIntegrityError, .unsafeReportDestination)
        }
        XCTAssertEqual(try String(contentsOf: first.url, encoding: .utf8), "modified")
    }
}
