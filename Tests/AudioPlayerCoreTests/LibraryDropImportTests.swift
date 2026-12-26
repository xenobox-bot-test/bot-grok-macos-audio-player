import XCTest
@testable import AudioPlayerCore

final class LibraryDropImportTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("drop-core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func file(_ name: String, contents: String = "x") throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    func testClassifiesAudioFoldersPlaylistsUnsupportedAndMissingItems() throws {
        let audio = try file("episode.MP3")
        let playlist = try file("show.m3u8")
        let notes = try file("notes.txt")
        let folder = directory.appendingPathComponent("Season 1", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let missing = directory.appendingPathComponent("gone.wav")
        XCTAssertEqual(LibraryDropImport.kind(of: audio), .audioFile)
        XCTAssertEqual(LibraryDropImport.kind(of: folder), .folder)
        XCTAssertEqual(LibraryDropImport.kind(of: playlist), .playlistFile)
        XCTAssertEqual(LibraryDropImport.kind(of: notes), .unsupportedFile)
        XCTAssertEqual(LibraryDropImport.kind(of: missing), .missing)
        XCTAssertEqual(LibraryDropImport.kind(of: URL(string: "https://example.com/a.mp3")!), .unsupportedFile)
    }

    func testPlanSeparatesKindsAndKeepsDropOrder() throws {
        let second = try file("b.wav")
        let first = try file("a.m4a")
        let notes = try file("readme.txt")
        let playlist = try file("list.m3u")
        let missing = directory.appendingPathComponent("missing.flac")
        let plan = LibraryDropImport.plan(for: [second, notes, first, playlist, missing, directory])
        XCTAssertEqual(plan.mediaURLs, [second, first, directory])
        XCTAssertEqual(plan.playlistURLs, [playlist])
        XCTAssertEqual(plan.unsupportedURLs, [notes])
        XCTAssertEqual(plan.missingURLs, [missing])
        XCTAssertEqual(plan.repeatedDropCount, 0)
        XCTAssertEqual(plan.importableURLs, [second, first, directory, notes, missing])
    }

    func testPlanCountsTheSameItemDroppedTwiceOnlyOnce() throws {
        let audio = try file("same.wav")
        let alias = directory.appendingPathComponent(".").appendingPathComponent("same.wav")
        let plan = LibraryDropImport.plan(for: [audio, audio, alias])
        XCTAssertEqual(plan.mediaURLs, [audio])
        XCTAssertEqual(plan.repeatedDropCount, 2)
    }

    func testEmptyDropProducesEmptyPlan() {
        let plan = LibraryDropImport.plan(for: [])
        XCTAssertTrue(plan.isEmpty)
        XCTAssertTrue(plan.importableURLs.isEmpty)
    }

    func testReferencedLocalFilesResolvesRelativeAbsoluteAndSkipsRemoteEntries() throws {
        let playlist = try file("mix.m3u", contents: """
        #EXTM3U
        #EXTINF:10,One
        one.wav
        \(directory.appendingPathComponent("two.mp3").path)
        https://example.com/remote.mp3
        sub/three.m4a
        """)
        let files = LibraryDropImport.referencedLocalFiles(inPlaylistAt: playlist)
        XCTAssertEqual(files.map(\.lastPathComponent), ["one.wav", "two.mp3", "three.m4a"])
        XCTAssertEqual(files[0].deletingLastPathComponent().standardizedFileURL.path, directory.standardizedFileURL.path)
    }

    func testReferencedLocalFilesIsEmptyWhenPlaylistCannotBeRead() {
        XCTAssertEqual(LibraryDropImport.referencedLocalFiles(inPlaylistAt: directory.appendingPathComponent("nope.m3u")), [])
    }

    func testSummaryTextDescribesImportedDuplicatesRejectedAndPlaylists() {
        XCTAssertEqual(LibraryDropSummary().text, "Nothing was dropped")
        XCTAssertEqual(LibraryDropSummary(importedCount: 3).text, "Imported 3 from the drop")
        XCTAssertEqual(
            LibraryDropSummary(importedCount: 2, duplicateCount: 1, rejectedCount: 4, createdPlaylistCount: 1).text,
            "Imported 2 from the drop, duplicates skipped 1, rejected 4, 1 playlist added"
        )
        XCTAssertEqual(
            LibraryDropSummary(createdPlaylistCount: 2, failedPlaylistCount: 2).text,
            "Imported 0 from the drop, 2 playlists added, 2 playlists not added"
        )
        XCTAssertEqual(LibraryDropSummary(failedPlaylistCount: 1).text, "Imported 0 from the drop, 1 playlist not added")
    }
}
