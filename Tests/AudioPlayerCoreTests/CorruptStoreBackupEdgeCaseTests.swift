import XCTest
@testable import AudioPlayerCore

@MainActor
final class CorruptStoreBackupEdgeCaseTests: XCTestCase {
    private var directory: URL!
    private var sampleTracks: [AudioTrack] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("corrupt-backup-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        sampleTracks = [
            AudioTrack(url: directory.appendingPathComponent("a.wav"), title: "a", duration: 10),
            AudioTrack(url: directory.appendingPathComponent("b.mp3"), title: "b", artist: "Artist", duration: 20, kind: .podcast)
        ]
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: libraryURL.path)
        try? FileManager.default.removeItem(at: directory)
    }

    private var libraryURL: URL {
        directory.appendingPathComponent("library.json")
    }

    private var resumeURL: URL {
        directory.appendingPathComponent("resume.json")
    }

    private var libraryBackupURL: URL {
        CorruptStoreBackup.backupURL(for: libraryURL)
    }

    func testZeroByteLibraryFileIsBackedUpAsEmptyCorruptedFile() throws {
        try Data().write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        let backup = try XCTUnwrap(store.corruptionBackupURL)
        XCTAssertEqual(try Data(contentsOf: backup).count, 0)
    }

    func testTruncatedLibraryJSONIsBackedUpWithOriginalBytes() throws {
        var data = try JSONEncoder().encode(LibrarySnapshot(tracks: sampleTracks))
        data = data.prefix(data.count / 2)
        try data.write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.corruptionBackupURL)), data)
    }

    func testLibraryJSONWithUTF8ByteOrderMarkKeepsTracksOrIsBackedUpConsistently() throws {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(try JSONEncoder().encode(LibrarySnapshot(tracks: sampleTracks)))
        try data.write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        let loaded = store.loadLibrary()
        if store.recoveredFromCorruption {
            XCTAssertTrue(loaded.isEmpty)
            XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.corruptionBackupURL)), data)
        } else {
            XCTAssertEqual(loaded, sampleTracks)
            XCTAssertNil(store.corruptionBackupURL)
            XCTAssertFalse(FileManager.default.fileExists(atPath: libraryBackupURL.path))
        }
    }

    func testBinaryGarbageLibraryFileIsBackedUpByteForByte() throws {
        let garbage = Data((0..<256).map { UInt8($0) })
        try garbage.write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.corruptionBackupURL)), garbage)
    }

    func testDanglingSymlinkLibraryIsNotTreatedAsCorruption() throws {
        try FileManager.default.createSymbolicLink(at: libraryURL, withDestinationURL: directory.appendingPathComponent("nowhere.json"))
        let store = FileLibraryStore(fileURL: libraryURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertNil(store.corruptionBackupURL)
    }

    func testSymlinkToCorruptedLibraryPreservesTargetBytesInBackup() throws {
        let target = directory.appendingPathComponent("target.json")
        let corrupted = Data("{linked broken".utf8)
        try corrupted.write(to: target)
        try FileManager.default.createSymbolicLink(at: libraryURL, withDestinationURL: target)
        let store = FileLibraryStore(fileURL: libraryURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.corruptionBackupURL)), corrupted)
        XCTAssertEqual(try Data(contentsOf: target), corrupted)
    }

    func testUnreadableLibraryFileDoesNotCreateBackup() throws {
        try Data("{broken".utf8).write(to: libraryURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: libraryURL.path)
        guard !FileManager.default.isReadableFile(atPath: libraryURL.path) else {
            throw XCTSkip("current user can read files without permission bits")
        }
        let store = FileLibraryStore(fileURL: libraryURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertEqual(store.lastError, "unreadable")
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.corruptionBackupURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: libraryBackupURL.path))
    }

    func testBackupPathOccupiedByDirectoryIsReplacedWithCorruptedFileCopy() throws {
        let corrupted = Data("{broken".utf8)
        try corrupted.write(to: libraryURL)
        try FileManager.default.createDirectory(at: libraryBackupURL, withIntermediateDirectories: true)
        let store = FileLibraryStore(fileURL: libraryURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.corruptionBackupURL)), corrupted)
    }

    func testBackupURLPersistsOnStoreAfterLaterSuccessfulLoad() throws {
        try Data("{broken".utf8).write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        _ = store.loadLibrary()
        XCTAssertNotNil(store.corruptionBackupURL)
        store.saveLibrary(sampleTracks)
        XCTAssertEqual(store.loadLibrary(), sampleTracks)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNotNil(store.corruptionBackupURL)
    }

    func testNewStoreInstanceAfterRecoveryLoadsSavedLibraryWithoutBackupFlag() throws {
        try Data("{broken".utf8).write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        _ = store.loadLibrary()
        store.saveLibrary(sampleTracks)
        store.saveSourceFolders([directory])
        let reloaded = FileLibraryStore(fileURL: libraryURL)
        XCTAssertEqual(reloaded.loadLibrary(), sampleTracks)
        XCTAssertEqual(reloaded.loadSourceFolders().map { $0.lastPathComponent }, [directory.lastPathComponent])
        XCTAssertFalse(reloaded.recoveredFromCorruption)
        XCTAssertNil(reloaded.corruptionBackupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: libraryBackupURL.path))
    }

    func testSavingSourceFoldersOverCorruptedLibraryKeepsBackup() throws {
        let corrupted = Data("{broken".utf8)
        try corrupted.write(to: libraryURL)
        let store = FileLibraryStore(fileURL: libraryURL)
        _ = store.loadLibrary()
        store.saveSourceFolders([directory])
        XCTAssertEqual(try Data(contentsOf: libraryBackupURL), corrupted)
        XCTAssertEqual(FileLibraryStore(fileURL: libraryURL).loadSourceFolders().count, 1)
    }

    func testZeroByteResumeFileIsBackedUpAndMarkedCorrupted() throws {
        try Data().write(to: resumeURL)
        let store = FileResumePositionStore(fileURL: resumeURL)
        XCTAssertTrue(store.savedTrackIDs.isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try XCTUnwrap(store.corruptionBackupURL).lastPathComponent, "resume.json.corrupt")
    }

    func testResumeJSONArrayInsteadOfDictionaryIsBackedUp() throws {
        let wrongShape = Data("[1, 2, 3]".utf8)
        try wrongShape.write(to: resumeURL)
        let store = FileResumePositionStore(fileURL: resumeURL)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.corruptionBackupURL)), wrongShape)
    }

    func testResumeFileWithOnlyInvalidEntriesLoadsEmptyWithoutBackup() throws {
        try Data(#"{"not-a-uuid": 12, "\#(UUID().uuidString)": -4}"#.utf8).write(to: resumeURL)
        let store = FileResumePositionStore(fileURL: resumeURL)
        XCTAssertTrue(store.savedTrackIDs.isEmpty)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.corruptionBackupURL)
    }

    func testRepeatedResumeCorruptionReplacesBackupWithLatestBytes() throws {
        try Data("first".utf8).write(to: resumeURL)
        _ = FileResumePositionStore(fileURL: resumeURL)
        try Data("second resume".utf8).write(to: resumeURL)
        let store = FileResumePositionStore(fileURL: resumeURL)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.corruptionBackupURL)), Data("second resume".utf8))
    }

    func testPreserveCorruptedFileReturnsNilForMissingSource() {
        XCTAssertNil(CorruptStoreBackup.preserveCorruptedFile(at: directory.appendingPathComponent("absent.json")))
    }
}
