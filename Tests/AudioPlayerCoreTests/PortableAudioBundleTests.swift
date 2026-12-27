import Foundation
import XCTest
@testable import AudioPlayerCore

final class PortableAudioBundleTests: XCTestCase {
    private var directory: URL!
    private var sourceDirectory: URL!
    private var destination: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("portable-bundle-\(UUID().uuidString)", isDirectory: true)
        sourceDirectory = directory.appendingPathComponent("source", isDirectory: true)
        destination = directory.appendingPathComponent("destination", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeSource(_ name: String, title: String? = nil, show: String? = "Daily Show", content: String? = "abc") throws -> PortableBundleSource {
        let url = sourceDirectory.appendingPathComponent(name)
        if let content {
            try Data(content.utf8).write(to: url)
        }
        return PortableBundleSource(track: AudioTrack(url: url, title: title ?? name, artist: "Host", album: show, duration: 12, kind: .podcast))
    }

    func testFingerprintMatchesKnownSHA256Values() throws {
        let url = sourceDirectory.appendingPathComponent("hash.wav")
        try Data("abc".utf8).write(to: url)
        XCTAssertEqual(
            try AudioContentHasher.fingerprint(of: url),
            AudioContentFingerprint(sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", byteCount: 3)
        )
        try Data().write(to: url)
        XCTAssertEqual(
            try AudioContentHasher.fingerprint(of: url).sha256,
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        let large = Data(repeating: 7, count: 600_000)
        try large.write(to: url)
        XCTAssertEqual(try AudioContentHasher.fingerprint(of: url).byteCount, 600_000)
    }

    func testExportCopiesAudioTranscriptsAndRelativePlaylist() throws {
        let first = try makeSource("one.mp3", title: "Same/Title")
        let second = try makeSource("two.m4a", title: "Same/Title", content: "second")
        let transcript = "WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHello\n"
        try Data(transcript.utf8).write(to: sourceDirectory.appendingPathComponent("one.en.vtt"))
        let plan = try PortableAudioBundle.plan(sources: [first, second, first], options: PortableBundleOptions(folderName: "Trip"))
        XCTAssertEqual(plan.items.map(\.audioPath), ["Daily Show/001 Same-Title.mp3", "Daily Show/002 Same-Title.m4a"])
        XCTAssertEqual(plan.items[0].transcriptPath, "Daily Show/001 Same-Title.vtt")
        XCTAssertNil(plan.items[1].transcriptPath)
        XCTAssertEqual(plan.totalBytes, Int64(3 + 6 + transcript.utf8.count))

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let record = try PortableAudioBundle.export(plan: plan, to: destination, now: now)
        XCTAssertEqual(record.trackCount, 2)
        XCTAssertEqual(record.createdAt, now)
        XCTAssertEqual(record.folder.lastPathComponent, "Trip")
        let copied = record.folder.appendingPathComponent(plan.items[0].audioPath)
        XCTAssertEqual(try String(contentsOf: copied, encoding: .utf8), "abc")
        XCTAssertEqual(TranscriptSidecarLoader.load(beside: copied).cues.map(\.text), ["Hello"])
        let playlist = try String(contentsOf: record.folder.appendingPathComponent(PortableAudioBundle.playlistName), encoding: .utf8)
        XCTAssertTrue(playlist.hasPrefix("#EXTM3U\n"))
        XCTAssertTrue(playlist.contains("#EXTINF:12,Host - Same/Title"))
        XCTAssertTrue(playlist.contains("Daily Show/002 Same-Title.m4a"))
        XCTAssertFalse(playlist.contains(sourceDirectory.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.url.path))
        let report = try PortableAudioBundle.verify(folder: record.folder)
        XCTAssertTrue(report.isIntact)
        XCTAssertEqual(report.entries.count, 4)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), ["Trip"])
    }

    func testFlatExportWithoutTranscriptsAndDistinctShowFolders() throws {
        let first = try makeSource("a.wav", show: "A/B")
        let second = try makeSource("b.wav", show: "A:B")
        try Data("WEBVTT".utf8).write(to: sourceDirectory.appendingPathComponent("a.vtt"))
        let grouped = try PortableAudioBundle.plan(sources: [first, second], options: PortableBundleOptions())
        XCTAssertTrue(grouped.items[0].audioPath.hasPrefix("A-B/"))
        XCTAssertTrue(grouped.items[1].audioPath.hasPrefix("A-B 2/"))
        let flat = try PortableAudioBundle.plan(
            sources: [first, second],
            options: PortableBundleOptions(groupByShow: false, includeTranscripts: false)
        )
        XCTAssertFalse(flat.items[0].audioPath.contains("/"))
        XCTAssertNil(flat.items[0].transcriptSource)
    }

    func testUnavailableFilesRequireExplicitSkipping() throws {
        let good = try makeSource("good.mp3")
        let missing = try makeSource("missing.mp3", content: nil)
        let empty = try makeSource("empty.mp3", content: "")
        let unsupported = try makeSource("text.txt")
        let folder = try makeSource("folder.mp3", content: nil)
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let sources = [good, missing, empty, unsupported, folder]
        let blocked = try PortableAudioBundle.plan(sources: sources, options: PortableBundleOptions())
        XCTAssertEqual(blocked.unavailable.count, 4)
        XCTAssertThrowsError(try PortableAudioBundle.export(plan: blocked, to: destination)) {
            XCTAssertEqual($0 as? PortableBundleError, .unavailableFiles(4))
        }
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)

        let skipped = try PortableAudioBundle.plan(sources: sources, options: PortableBundleOptions(skipUnavailable: true))
        let record = try PortableAudioBundle.export(plan: skipped, to: destination)
        XCTAssertEqual(record.trackCount, 1)
        XCTAssertEqual(record.skippedCount, 4)

        let none = try PortableAudioBundle.plan(sources: [missing], options: PortableBundleOptions(skipUnavailable: true))
        XCTAssertEqual(none.blockingError, .noAvailableFiles)
    }

    func testInvalidSettingsAndSizeLimitAreRejected() throws {
        let source = try makeSource("a.mp3")
        for name in ["", "   ", "..", ".hidden", "a/b", "a:b", "a\\b", String(repeating: "x", count: 81)] {
            XCTAssertThrowsError(try PortableAudioBundle.plan(sources: [source], options: PortableBundleOptions(folderName: name))) {
                XCTAssertEqual($0 as? PortableBundleError, .invalidFolderName)
            }
        }
        XCTAssertThrowsError(try PortableAudioBundle.plan(sources: [], options: PortableBundleOptions())) {
            XCTAssertEqual($0 as? PortableBundleError, .noSelection)
        }
        XCTAssertThrowsError(try PortableAudioBundle.plan(sources: [source], options: PortableBundleOptions(maximumMegabytes: -1))) {
            XCTAssertEqual($0 as? PortableBundleError, .invalidSizeLimit)
        }
        let large = try makeSource("large.wav", content: String(repeating: "a", count: 1_048_577))
        let limited = try PortableAudioBundle.plan(sources: [large], options: PortableBundleOptions(maximumMegabytes: 1))
        XCTAssertTrue(limited.exceedsSizeLimit)
        XCTAssertThrowsError(try PortableAudioBundle.export(plan: limited, to: destination)) {
            XCTAssertEqual($0 as? PortableBundleError, .sizeLimitExceeded)
        }
        let safe = PortableAudioBundle.safeComponent("../" + String(repeating: "가", count: 100), fallback: "Untitled")
        XCTAssertLessThanOrEqual(safe.utf8.count, 120)
        XCTAssertFalse(safe.hasPrefix("."))
        XCTAssertEqual(PortableAudioBundle.safeComponent("...", fallback: "Untitled"), "Untitled")
    }

    func testExistingDestinationIsNeverOverwritten() throws {
        let source = try makeSource("a.mp3")
        let plan = try PortableAudioBundle.plan(sources: [source], options: PortableBundleOptions(folderName: "Trip"))
        let existing = destination.appendingPathComponent("Trip", isDirectory: true)
        try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: true)
        let marker = existing.appendingPathComponent("keep.txt")
        try Data("keep".utf8).write(to: marker)
        XCTAssertThrowsError(try PortableAudioBundle.export(plan: plan, to: destination)) {
            XCTAssertEqual($0 as? PortableBundleError, .destinationExists("Trip"))
        }
        XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "keep")
        XCTAssertThrowsError(try PortableAudioBundle.export(plan: plan, to: directory.appendingPathComponent("absent"))) {
            XCTAssertEqual($0 as? PortableBundleError, .invalidDestination)
        }
    }

    func testFailureAndCancellationRemovePartialBundle() throws {
        let first = try makeSource("a.mp3")
        let second = try makeSource("b.mp3")
        let plan = try PortableAudioBundle.plan(sources: [first, second], options: PortableBundleOptions())
        try FileManager.default.removeItem(at: second.url)
        XCTAssertThrowsError(try PortableAudioBundle.export(plan: plan, to: destination))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)

        try Data("abc".utf8).write(to: second.url)
        var checks = 0
        XCTAssertThrowsError(try PortableAudioBundle.export(plan: plan, to: destination, isCancelled: {
            checks += 1
            return checks > 5
        })) {
            XCTAssertTrue($0 is CancellationError)
        }
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)
    }

    func testVerificationReportsMissingChangedAndUnreadableFiles() throws {
        let first = try makeSource("a.mp3")
        let second = try makeSource("b.mp3")
        let plan = try PortableAudioBundle.plan(sources: [first, second], options: PortableBundleOptions(groupByShow: false))
        let record = try PortableAudioBundle.export(plan: plan, to: destination)
        try Data("xyz".utf8).write(to: record.folder.appendingPathComponent(plan.items[0].audioPath))
        try FileManager.default.removeItem(at: record.folder.appendingPathComponent(plan.items[1].audioPath))
        let playlist = record.folder.appendingPathComponent(PortableAudioBundle.playlistName)
        try FileManager.default.removeItem(at: playlist)
        try FileManager.default.createDirectory(at: playlist, withIntermediateDirectories: false)
        let report = try PortableAudioBundle.verify(folder: record.folder)
        XCTAssertFalse(report.isIntact)
        XCTAssertEqual(report.problemCount, 3)
        XCTAssertEqual(report.entries.map(\.status), [.changed, .missing, .unreadable])
    }

    func testVerificationRejectsUnsafeManifestPathsAndSymbolicLinks() throws {
        let source = try makeSource("a.mp3")
        let plan = try PortableAudioBundle.plan(sources: [source], options: PortableBundleOptions(groupByShow: false))
        let record = try PortableAudioBundle.export(plan: plan, to: destination)
        let copied = record.folder.appendingPathComponent(plan.items[0].audioPath)
        try FileManager.default.removeItem(at: copied)
        try FileManager.default.createSymbolicLink(at: copied, withDestinationURL: source.url)
        XCTAssertThrowsError(try PortableAudioBundle.verify(folder: record.folder)) {
            XCTAssertEqual($0 as? PortableBundleError, .unsafePath(plan.items[0].audioPath))
        }

        let manifest = PortableBundleManifest(
            version: 1,
            name: "Bad",
            createdAt: Date(),
            trackCount: 1,
            files: [PortableBundleFile(path: "../source/a.mp3", fingerprint: AudioContentFingerprint(sha256: "", byteCount: 0))]
        )
        try JSONEncoder().encode(manifest).write(to: record.folder.appendingPathComponent(PortableAudioBundle.manifestName))
        XCTAssertThrowsError(try PortableAudioBundle.verify(folder: record.folder)) {
            XCTAssertEqual($0 as? PortableBundleError, .unsafePath("../source/a.mp3"))
        }
        XCTAssertThrowsError(try PortableAudioBundle.verify(folder: destination)) {
            XCTAssertEqual($0 as? PortableBundleError, .invalidManifest)
        }
    }
}
