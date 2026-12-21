import XCTest
@testable import AudioPlayerCore

@MainActor
final class CorruptStoreBackupTests: XCTestCase {
    private var directory: URL!
    private var sampleTracks: [AudioTrack] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("corrupt-backup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        sampleTracks = [
            AudioTrack(url: directory.appendingPathComponent("a.wav"), title: "a", duration: 10),
            AudioTrack(url: directory.appendingPathComponent("b.mp3"), title: "b", artist: "Artist", duration: 20, kind: .podcast)
        ]
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var libraryURL: URL {
        directory.appendingPathComponent("library.json")
    }

    private var resumeURL: URL {
        directory.appendingPathComponent("resume.json")
    }

    func testBackupURLAppendsCorruptExtension() {
        XCTAssertEqual(
            CorruptStoreBackup.backupURL(for: libraryURL).lastPathComponent,
            "library.json.corrupt"
        )
    }

    func testCorruptedLibraryLoadPreservesOriginalBytesInBackup() throws {
        let corrupted = Data("{broken library".utf8)
        try corrupted.write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        let backup = try XCTUnwrap(store.corruptionBackupURL)
        XCTAssertEqual(backup.lastPathComponent, "library.json.corrupt")
        XCTAssertEqual(try Data(contentsOf: backup), corrupted)
        XCTAssertEqual(try Data(contentsOf: libraryURL), corrupted)
    }

    func testBackupSurvivesNextSaveThatOverwritesCorruptedLibrary() throws {
        let corrupted = Data("not json".utf8)
        try corrupted.write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        _ = store.loadLibrary()
        store.saveLibrary(sampleTracks)
        let backup = try XCTUnwrap(store.corruptionBackupURL)
        XCTAssertEqual(try Data(contentsOf: backup), corrupted)
        XCTAssertEqual(FileLibraryStore(fileURL: libraryURL).loadLibrary(), sampleTracks)
    }

    func testCorruptedSourceFolderLoadAlsoCreatesBackup() throws {
        let corrupted = Data("[1, 2".utf8)
        try corrupted.write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        XCTAssertTrue(store.loadSourceFolders().isEmpty)
        _ = store.loadLibrary()
        let backup = CorruptStoreBackup.backupURL(for: libraryURL)
        XCTAssertEqual(try Data(contentsOf: backup), corrupted)
    }

    func testValidLibraryLoadDoesNotCreateBackup() {
        let store = FileLibraryStore(fileURL: libraryURL)
        store.saveLibrary(sampleTracks)
        let reloaded = FileLibraryStore(fileURL: libraryURL)
        XCTAssertEqual(reloaded.loadLibrary(), sampleTracks)
        XCTAssertNil(reloaded.corruptionBackupURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: libraryURL).path))
    }

    func testMissingAndUnreadableLibraryDoNotCreateBackup() throws {
        let missing = FileLibraryStore(fileURL: directory.appendingPathComponent("missing.json"))
        XCTAssertTrue(missing.loadLibrary().isEmpty)
        XCTAssertNil(missing.corruptionBackupURL)

        let folder = directory.appendingPathComponent("asDirectory")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let unreadable = FileLibraryStore(fileURL: folder)
        XCTAssertTrue(unreadable.loadLibrary().isEmpty)
        XCTAssertEqual(unreadable.lastError, "unreadable")
        XCTAssertNil(unreadable.corruptionBackupURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: folder).path))
    }

    func testRepeatedCorruptedLoadsReplaceBackupWithLatestBytes() throws {
        try Data("first".utf8).write(to: libraryURL)
        _ = FileLibraryStore(fileURL: libraryURL).loadLibrary()
        try Data("second".utf8).write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        _ = store.loadLibrary()
        let backup = try XCTUnwrap(store.corruptionBackupURL)
        XCTAssertEqual(try Data(contentsOf: backup), Data("second".utf8))
    }

    func testLegacyAndCurrentLibraryFormatsAreNotTreatedAsCorrupted() throws {
        try JSONEncoder().encode(sampleTracks.map(StoredTrack.init)).write(to: libraryURL)
        let legacy = FileLibraryStore(fileURL: libraryURL)
        XCTAssertEqual(legacy.loadLibrary(), sampleTracks)
        XCTAssertNil(legacy.corruptionBackupURL)

        let current = directory.appendingPathComponent("current.json")
        try JSONEncoder().encode(LibrarySnapshot(tracks: sampleTracks, sourceFolders: [directory])).write(to: current)
        let store = FileLibraryStore(fileURL: current)
        XCTAssertEqual(store.loadLibrary(), sampleTracks)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.corruptionBackupURL)
    }

    func testCorruptedResumeStorePreservesBackupAndStartsEmpty() throws {
        let corrupted = Data("{resume broken".utf8)
        try corrupted.write(to: resumeURL)
        let store = FileResumePositionStore(fileURL: resumeURL)
        XCTAssertTrue(store.savedTrackIDs.isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        let backup = try XCTUnwrap(store.corruptionBackupURL)
        XCTAssertEqual(backup.lastPathComponent, "resume.json.corrupt")
        XCTAssertEqual(try Data(contentsOf: backup), corrupted)
    }

    func testResumeStoreCanSaveAfterCorruptionWithoutLosingBackup() throws {
        let corrupted = Data("garbage".utf8)
        try corrupted.write(to: resumeURL)
        let store = FileResumePositionStore(fileURL: resumeURL)
        let id = UUID()
        store.save(position: 42, duration: 300, for: id)
        XCTAssertEqual(try Data(contentsOf: CorruptStoreBackup.backupURL(for: resumeURL)), corrupted)
        XCTAssertEqual(FileResumePositionStore(fileURL: resumeURL).position(for: id), 42)
    }

    func testValidAndMissingResumeStoresAreNotMarkedCorrupted() throws {
        let id = UUID()
        let valid = FileResumePositionStore(fileURL: resumeURL)
        valid.save(position: 30, duration: 300, for: id)
        let reloaded = FileResumePositionStore(fileURL: resumeURL)
        XCTAssertEqual(reloaded.position(for: id), 30)
        XCTAssertFalse(reloaded.recoveredFromCorruption)
        XCTAssertNil(reloaded.corruptionBackupURL)

        let missing = FileResumePositionStore(fileURL: directory.appendingPathComponent("none.json"))
        XCTAssertFalse(missing.recoveredFromCorruption)
        XCTAssertNil(missing.corruptionBackupURL)
    }

    func testInMemoryLibraryStoreHasNoCorruptionBackup() {
        let store: any LibraryStore = InMemoryLibraryStore(tracks: sampleTracks)
        XCTAssertNil(store.corruptionBackupURL)
    }
}
