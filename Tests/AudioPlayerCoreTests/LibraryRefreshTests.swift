import XCTest
@testable import AudioPlayerCore

final class LibraryRefreshTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-refresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func wav(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: 1).write(to: url)
        return url
    }

    func testMissingTracksDetectsDeletedFiles() throws {
        let present = try wav("present")
        let gone = directory.appendingPathComponent("gone.wav")
        let tracks = [
            AudioTrack(url: present, title: "present"),
            AudioTrack(url: gone, title: "gone")
        ]
        XCTAssertEqual(LibraryRefresh.missingTracks(in: tracks).map(\.title), ["gone"])
        XCTAssertEqual(LibraryRefresh.removingMissingTracks(from: tracks).map(\.title), ["present"])
    }

    func testDirectoryPathIsTreatedAsMissingFile() throws {
        let folder = directory.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let track = AudioTrack(url: folder, title: "folder")
        XCTAssertEqual(LibraryRefresh.missingTracks(in: [track]).map(\.title), ["folder"])
    }

    func testRefreshRemovesMissingTracksAndAddsNewFilesFromSourceFolder() async throws {
        let keptURL = try wav("kept")
        let removedURL = try wav("removed")
        let kept = AudioTrack(url: keptURL, title: "kept")
        let removed = AudioTrack(url: removedURL, title: "removed")
        try FileManager.default.removeItem(at: removedURL)
        _ = try wav("added")

        let result = await LibraryRefresh.refresh(library: [kept, removed], sourceFolders: [directory])
        XCTAssertEqual(result.removed.map(\.title), ["removed"])
        XCTAssertEqual(result.added.map(\.title), ["added"])
        XCTAssertEqual(Set(result.library.map(\.title)), ["kept", "added"])
    }

    func testRefreshWithoutSourceFoldersOnlyRemovesMissingTracks() async throws {
        let keptURL = try wav("kept")
        let missing = AudioTrack(url: directory.appendingPathComponent("missing.wav"), title: "missing")
        let kept = AudioTrack(url: keptURL, title: "kept")
        let result = await LibraryRefresh.refresh(library: [kept, missing], sourceFolders: [])
        XCTAssertEqual(result.library.map(\.title), ["kept"])
        XCTAssertEqual(result.removed.map(\.title), ["missing"])
        XCTAssertTrue(result.added.isEmpty)
    }

    func testRefreshDoesNotDuplicateExistingTracks() async throws {
        let url = try wav("same")
        let track = AudioTrack(url: url, title: "same")
        let result = await LibraryRefresh.refresh(library: [track], sourceFolders: [directory])
        XCTAssertEqual(result.library.map(\.id), [track.id])
        XCTAssertTrue(result.added.isEmpty)
        XCTAssertTrue(result.removed.isEmpty)
    }
}
