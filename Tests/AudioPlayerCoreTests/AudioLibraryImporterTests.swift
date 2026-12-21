import XCTest
@testable import AudioPlayerCore

final class AudioLibraryImporterTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func wav(_ relative: String, seconds: Double = 1) throws -> URL {
        let url = directory.appendingPathComponent(relative).appendingPathExtension("wav")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SilentWAV.data(duration: seconds).write(to: url)
        return url
    }

    private func file(_ relative: String, contents: String) throws -> URL {
        let url = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    func testSupportedExtensionsAreCaseInsensitive() throws {
        XCTAssertTrue(AudioLibraryImporter.isSupportedAudioFile(URL(fileURLWithPath: "/a/song.WAV")))
        XCTAssertTrue(AudioLibraryImporter.isSupportedAudioFile(URL(fileURLWithPath: "/a/song.m4a")))
        XCTAssertFalse(AudioLibraryImporter.isSupportedAudioFile(URL(fileURLWithPath: "/a/notes.txt")))
        XCTAssertFalse(AudioLibraryImporter.isSupportedAudioFile(URL(fileURLWithPath: "/a/noextension")))
    }

    func testSingleValidWAVBecomesTrackWithDuration() throws {
        let url = try wav("Episode 1", seconds: 2)
        let result = AudioLibraryImporter.scan([url])
        XCTAssertEqual(result.tracks.count, 1)
        XCTAssertEqual(result.tracks[0].title, "Episode 1")
        XCTAssertEqual(result.tracks[0].duration, 2, accuracy: 0.05)
        XCTAssertEqual(result.tracks[0].url.standardizedFileURL, url.standardizedFileURL)
        XCTAssertTrue(result.rejections.isEmpty)
    }

    func testFolderScanFindsNestedAudioAndClassifiesBadFiles() throws {
        _ = try wav("a")
        _ = try wav("sub/b")
        _ = try wav("sub/deep/c")
        _ = try file("notes.txt", contents: "hello")
        _ = try file("broken.wav", contents: "not audio")
        _ = try file(".hidden.wav", contents: "x")
        let result = AudioLibraryImporter.scanFolder(directory)
        XCTAssertEqual(result.tracks.map(\.title), ["a", "b", "c"])
        XCTAssertEqual(result.rejections(for: .unsupportedFormat).map { $0.url.lastPathComponent }, ["notes.txt"])
        XCTAssertEqual(result.rejections(for: .corruptedFile).map { $0.url.lastPathComponent }, ["broken.wav"])
        XCTAssertFalse(result.rejections.contains { $0.url.lastPathComponent.hasPrefix(".") })
    }

    func testNonRecursiveScanIgnoresSubfolders() throws {
        _ = try wav("top")
        _ = try wav("sub/nested")
        let result = AudioLibraryImporter.scanFolder(directory, recursive: false)
        XCTAssertEqual(result.tracks.map(\.title), ["top"])
    }

    func testMissingFileIsRejectedAsMissing() {
        let missing = directory.appendingPathComponent("gone.mp3")
        let result = AudioLibraryImporter.scan([missing])
        XCTAssertTrue(result.tracks.isEmpty)
        XCTAssertEqual(result.rejections, [ImportRejection(url: missing, reason: .missingFile)])
        XCTAssertEqual(result.rejections[0].reason.errorKind, .missingFile)
    }

    func testUnsupportedFilePassedDirectlyIsRejected() throws {
        let txt = try file("readme.md", contents: "x")
        let result = AudioLibraryImporter.scan([txt])
        XCTAssertEqual(result.rejections.first?.reason, .unsupportedFormat)
        XCTAssertEqual(ImportRejectionReason.unsupportedFormat.errorKind, .unsupportedFormat)
        XCTAssertEqual(ImportRejectionReason.corruptedFile.errorKind, .corruptedFile)
        XCTAssertEqual(ImportRejectionReason.unreadableFolder.errorKind, .corruptedFile)
    }

    func testZeroByteAndTruncatedWAVAreCorrupted() throws {
        let zero = try file("zero.wav", contents: "")
        let truncatedURL = directory.appendingPathComponent("truncated.wav")
        try SilentWAV.data(duration: 1).prefix(20).write(to: truncatedURL)
        let result = AudioLibraryImporter.scan([zero, truncatedURL])
        XCTAssertTrue(result.tracks.isEmpty)
        XCTAssertEqual(result.rejections.map(\.reason), [.corruptedFile, .corruptedFile])
        XCTAssertNil(AudioLibraryImporter.readMetadata(at: zero))
    }

    func testDuplicatesAreCountedOnceAcrossInputsAndExistingLibrary() throws {
        let a = try wav("a")
        let existing = AudioTrack(url: a)
        let first = AudioLibraryImporter.scan([a, a, directory])
        XCTAssertEqual(first.tracks.count, 1)
        XCTAssertEqual(first.duplicateCount, 2)
        let second = AudioLibraryImporter.scan([a], existing: [existing])
        XCTAssertTrue(second.tracks.isEmpty)
        XCTAssertEqual(second.duplicateCount, 1)
    }

    func testTracksAreSortedNaturallyByPath() throws {
        _ = try wav("track10")
        _ = try wav("track2")
        _ = try wav("track1")
        let result = AudioLibraryImporter.scanFolder(directory)
        XCTAssertEqual(result.tracks.map(\.title), ["track1", "track2", "track10"])
    }

    func testEmptyFolderProducesEmptyResult() {
        let result = AudioLibraryImporter.scanFolder(directory)
        XCTAssertTrue(result.isEmpty)
        XCTAssertEqual(result.duplicateCount, 0)
    }

    func testMergeCombinesResults() throws {
        let a = try wav("a")
        var left = AudioLibraryImporter.scan([a])
        let right = AudioLibraryImporter.scan([directory.appendingPathComponent("missing.wav"), a])
        left.merge(right)
        XCTAssertEqual(left.tracks.count, 1)
        XCTAssertEqual(left.rejections.count, 1)
        XCTAssertEqual(left.duplicateCount, 1)
    }

    func testImportedTracksCanBePlayedByControllerWithRecovery() throws {
        _ = try wav("good", seconds: 2)
        _ = try file("bad.wav", contents: "junk")
        let imported = AudioLibraryImporter.scanFolder(directory)
        XCTAssertEqual(imported.tracks.count, 1)
        let bad = AudioTrack(url: directory.appendingPathComponent("bad.wav"))
        let queue = [bad] + imported.tracks
        let controller = PlaybackController(playlist: Playlist(tracks: queue, currentTrackID: bad.id), engine: AVFoundationAudioEngine())
        XCTAssertTrue(controller.playWithRecovery().didRecover)
        XCTAssertEqual(controller.currentTrack?.id, imported.tracks[0].id)
    }
}
