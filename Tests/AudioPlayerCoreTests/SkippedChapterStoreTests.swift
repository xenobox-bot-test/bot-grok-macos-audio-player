import XCTest
@testable import AudioPlayerCore

@MainActor
final class SkippedChapterStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("skipped-chapter-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testFileStoreKeepsSkippedChaptersAcrossReloadAndOtherSaves() {
        let url = directory.appendingPathComponent("library.json")
        let trackID = UUID()
        let store = FileLibraryStore(fileURL: url)
        store.saveSkippedChapters([SkippedChapterMark(trackID: trackID, startTime: 60)])
        store.saveUserChapters([Chapter(trackID: trackID, title: "Sponsor Read", startTime: 60)])
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadSkippedChapters(), [SkippedChapterMark(trackID: trackID, startTime: 60)])
        XCTAssertEqual(reloaded.loadUserChapters().map(\.title), ["Sponsor Read"])
    }

    func testOlderLibraryFileWithoutSkippedChaptersLoadsNone() throws {
        let url = directory.appendingPathComponent("library.json")
        try Data("{\"version\":1,\"tracks\":[]}".utf8).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadSkippedChapters(), [])
    }

    func testInMemoryStoreKeepsSkippedChapters() {
        let mark = SkippedChapterMark(trackID: UUID(), startTime: 12)
        let store = InMemoryLibraryStore()
        store.saveSkippedChapters([mark])
        XCTAssertEqual(store.loadSkippedChapters(), [mark])
    }
}
