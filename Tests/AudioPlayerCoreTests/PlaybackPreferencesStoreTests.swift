import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackPreferencesStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("preferences-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: preferencesURL.path)
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
    }

    private var backupURL: URL {
        CorruptStoreBackup.backupURL(for: preferencesURL)
    }

    func testDefaultsAreNormalRateAndSilenceSkippingOff() {
        let defaults = PlaybackPreferences.defaults
        XCTAssertEqual(defaults.rate, 1.0)
        XCTAssertFalse(defaults.silenceSkippingEnabled)
        XCTAssertEqual(defaults.silenceThresholdDBFS, -40)
    }

    func testPreferencesClampRateAndThreshold() {
        XCTAssertEqual(PlaybackPreferences(rate: 9).rate, PlaybackRate.maximum)
        XCTAssertEqual(PlaybackPreferences(rate: 0.1).rate, PlaybackRate.minimum)
        XCTAssertEqual(PlaybackPreferences(rate: .nan).rate, 1.0)
        XCTAssertEqual(PlaybackPreferences(silenceThresholdDBFS: 12).silenceThresholdDBFS, 0)
        XCTAssertEqual(PlaybackPreferences(silenceThresholdDBFS: .infinity).silenceThresholdDBFS, -40)
    }

    func testMissingFileLoadsDefaultsWithoutCorruption() {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.corruptionBackupURL)
    }

    func testSavedPreferencesRoundTripThroughNewStore() {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let saved = PlaybackPreferences(rate: 1.5, silenceSkippingEnabled: true, silenceThresholdDBFS: -32)
        store.savePreferences(saved)
        XCTAssertNil(store.lastError)
        XCTAssertEqual(FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences(), saved)
    }

    func testSaveCreatesMissingParentDirectory() {
        let nested = directory.appendingPathComponent("nested/deeper/preferences.json")
        let store = FilePlaybackPreferencesStore(fileURL: nested)
        store.savePreferences(PlaybackPreferences(rate: 0.75))
        XCTAssertNil(store.lastError)
        XCTAssertEqual(store.loadPreferences().rate, 0.75)
    }

    func testPartialJSONUsesDefaultsForMissingKeys() throws {
        try Data(#"{"rate": 1.25}"#.utf8).write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded.rate, 1.25)
        XCTAssertFalse(loaded.silenceSkippingEnabled)
        XCTAssertEqual(loaded.silenceThresholdDBFS, -40)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testOutOfRangeStoredValuesAreClampedOnLoad() throws {
        try Data(#"{"rate": 4, "silenceSkippingEnabled": true, "silenceThresholdDBFS": 3}"#.utf8).write(to: preferencesURL)
        let loaded = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertEqual(loaded.rate, PlaybackRate.maximum)
        XCTAssertTrue(loaded.silenceSkippingEnabled)
        XCTAssertEqual(loaded.silenceThresholdDBFS, 0)
    }

    func testCorruptedFileLoadsDefaultsAndBacksUpBytes() throws {
        let corrupted = Data("{broken preferences".utf8)
        try corrupted.write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(store.corruptionBackupURL?.lastPathComponent, "preferences.json.corrupt")
        XCTAssertEqual(try Data(contentsOf: backupURL), corrupted)
    }

    func testZeroByteFileIsTreatedAsCorruption() throws {
        try Data().write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: backupURL).count, 0)
    }

    func testWrongValueTypeIsTreatedAsCorruption() throws {
        try Data(#"{"rate": "fast"}"#.utf8).write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertTrue(store.recoveredFromCorruption)
    }

    func testSavingAfterCorruptionKeepsBackupAndWritesReadableFile() throws {
        let corrupted = Data("[1, 2".utf8)
        try corrupted.write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        _ = store.loadPreferences()
        store.savePreferences(PlaybackPreferences(rate: 1.75, silenceSkippingEnabled: true))
        XCTAssertEqual(try Data(contentsOf: backupURL), corrupted)
        let reloaded = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(reloaded.loadPreferences(), PlaybackPreferences(rate: 1.75, silenceSkippingEnabled: true))
        XCTAssertFalse(reloaded.recoveredFromCorruption)
        XCTAssertNil(reloaded.corruptionBackupURL)
    }

    func testDanglingSymlinkLoadsDefaultsWithoutCorruption() throws {
        try FileManager.default.createSymbolicLink(
            at: preferencesURL,
            withDestinationURL: directory.appendingPathComponent("missing-target.json")
        )
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.corruptionBackupURL)
    }

    func testDirectoryAtPreferencesPathLoadsDefaultsWithoutCorruption() throws {
        try FileManager.default.createDirectory(at: preferencesURL, withIntermediateDirectories: true)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertEqual(store.lastError, "unreadable")
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testUnreadableFileLoadsDefaultsWithoutCorruption() throws {
        try Data(#"{"rate": 1.5}"#.utf8).write(to: preferencesURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: preferencesURL.path)
        try XCTSkipIf((try? Data(contentsOf: preferencesURL)) != nil, "permissions are not enforced")
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertEqual(store.lastError, "unreadable")
    }

    func testInMemoryStoreKeepsLastSavedPreferences() {
        let store = InMemoryPlaybackPreferencesStore()
        XCTAssertEqual(store.loadPreferences(), .defaults)
        store.savePreferences(PlaybackPreferences(rate: 2, silenceSkippingEnabled: true))
        store.savePreferences(PlaybackPreferences(rate: 1.25))
        XCTAssertEqual(store.loadPreferences(), PlaybackPreferences(rate: 1.25))
        XCTAssertEqual(store.saveCount, 2)
        XCTAssertNil(store.corruptionBackupURL)
    }
}
