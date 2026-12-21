import XCTest
@testable import AudioPlayerCore

final class LibraryRefreshEdgeCaseTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-refresh-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func wav(_ relative: String) throws -> URL {
        let url = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SilentWAV.data(duration: 1).write(to: url)
        return url
    }

    private func names(_ tracks: [AudioTrack]) -> [String] {
        tracks.map { $0.url.resolvingSymlinksInPath().lastPathComponent }.sorted()
    }

    func testRefreshWithMissingSourceFolderKeepsPresentTracksAndReportsMissingFile() async throws {
        let keptURL = try wav("kept.wav")
        let kept = AudioTrack(url: keptURL, title: "kept")
        let gone = directory.appendingPathComponent("no-such-folder")
        let result = await LibraryRefresh.refresh(library: [kept], sourceFolders: [gone])
        XCTAssertEqual(result.library.map(\.id), [kept.id])
        XCTAssertTrue(result.removed.isEmpty)
        XCTAssertTrue(result.added.isEmpty)
        XCTAssertEqual(result.rejections.map(\.reason), [.missingFile])
    }

    func testRefreshWithDeletedSourceFolderStillRemovesMissingTracks() async throws {
        let keptURL = try wav("kept.wav")
        let removedURL = try wav("source/removed.wav")
        let kept = AudioTrack(url: keptURL, title: "kept")
        let removed = AudioTrack(url: removedURL, title: "removed")
        try FileManager.default.removeItem(at: directory.appendingPathComponent("source"))
        let result = await LibraryRefresh.refresh(
            library: [kept, removed],
            sourceFolders: [directory.appendingPathComponent("source")]
        )
        XCTAssertEqual(result.removed.map(\.title), ["removed"])
        XCTAssertEqual(result.library.map(\.title), ["kept"])
        XCTAssertEqual(result.rejections.map(\.reason), [.missingFile])
    }

    func testRefreshTreatsSymlinkToExistingTrackAsDuplicate() async throws {
        let target = try wav("target.wav")
        let link = directory.appendingPathComponent("alias.wav")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let track = AudioTrack(url: target, title: "target")
        let result = await LibraryRefresh.refresh(library: [track], sourceFolders: [directory])
        XCTAssertEqual(result.library.map(\.id), [track.id])
        XCTAssertTrue(result.added.isEmpty)
        XCTAssertTrue(result.removed.isEmpty)
    }

    func testRefreshKeepsTrackStoredThroughSymlinkPath() async throws {
        let target = try wav("target.wav")
        let link = directory.appendingPathComponent("alias.wav")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let track = AudioTrack(url: link, title: "alias")
        XCTAssertTrue(LibraryRefresh.fileIsPresent(link))
        let result = await LibraryRefresh.refresh(library: [track], sourceFolders: [directory])
        XCTAssertEqual(result.library.map(\.id), [track.id])
        XCTAssertTrue(result.added.isEmpty)
    }

    func testRefreshWithDanglingSymlinkInsideSourceFolderReportsCorruptedFile() async throws {
        let dangling = directory.appendingPathComponent("dangling.wav")
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: directory.appendingPathComponent("nowhere.wav"))
        let result = await LibraryRefresh.refresh(library: [], sourceFolders: [directory])
        XCTAssertTrue(result.library.isEmpty)
        XCTAssertEqual(result.rejections.map(\.reason), [.corruptedFile])
    }

    func testRefreshWithSameFolderListedTwiceAddsEachFileOnce() async throws {
        _ = try wav("one.wav")
        _ = try wav("two.wav")
        let result = await LibraryRefresh.refresh(library: [], sourceFolders: [directory, directory])
        XCTAssertEqual(names(result.added), ["one.wav", "two.wav"])
        XCTAssertEqual(result.library.count, 2)
    }

    func testNonRecursiveRefreshSkipsNestedNewFiles() async throws {
        _ = try wav("top.wav")
        _ = try wav("nested/deep.wav")
        let result = await LibraryRefresh.refresh(library: [], sourceFolders: [directory], recursive: false)
        XCTAssertEqual(result.added.map(\.title), ["top"])
    }

    func testRefreshRejectsUnsupportedAndCorruptedNewFilesWithoutAddingThem() async throws {
        _ = try wav("good.wav")
        try Data("text".utf8).write(to: directory.appendingPathComponent("notes.txt"))
        try Data("junk".utf8).write(to: directory.appendingPathComponent("broken.wav"))
        let result = await LibraryRefresh.refresh(library: [], sourceFolders: [directory])
        XCTAssertEqual(result.added.map(\.title), ["good"])
        XCTAssertEqual(Set(result.rejections.map(\.reason)), [.unsupportedFormat, .corruptedFile])
    }

    func testRefreshOfEmptyLibraryWithoutFoldersReturnsEmptyResult() async throws {
        let result = await LibraryRefresh.refresh(library: [], sourceFolders: [])
        XCTAssertEqual(result, LibraryRefreshResult(library: [], removed: [], added: []))
    }

    func testMissingTracksDetectsBrokenSymlinkTrack() throws {
        let dangling = directory.appendingPathComponent("dangling.wav")
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: directory.appendingPathComponent("nowhere.wav"))
        let track = AudioTrack(url: dangling, title: "dangling")
        XCTAssertEqual(LibraryRefresh.missingTracks(in: [track]).map(\.title), ["dangling"])
    }
}
