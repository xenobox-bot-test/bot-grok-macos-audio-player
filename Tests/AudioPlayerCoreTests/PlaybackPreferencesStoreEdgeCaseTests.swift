import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackPreferencesStoreEdgeCaseTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("preferences-store-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
    }

    private var backupURL: URL {
        CorruptStoreBackup.backupURL(for: preferencesURL)
    }

    func testNegativeStoredRateIsClampedToMinimumOnLoad() throws {
        try Data(#"{"rate": -3, "silenceSkippingEnabled": true}"#.utf8).write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded.rate, PlaybackRate.minimum)
        XCTAssertTrue(loaded.silenceSkippingEnabled)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testNegativeInfinityThresholdInitFallsBackToDefault() {
        XCTAssertEqual(PlaybackPreferences(silenceThresholdDBFS: -.infinity).silenceThresholdDBFS, -40)
        XCTAssertEqual(PlaybackPreferences(silenceThresholdDBFS: .nan).silenceThresholdDBFS, -40)
    }

    func testVeryLowNegativeThresholdIsKept() {
        XCTAssertEqual(PlaybackPreferences(silenceThresholdDBFS: -120).silenceThresholdDBFS, -120)
    }

    func testUnknownExtraKeysAreIgnored() throws {
        try Data(#"{"rate": 1.25, "silenceSkippingEnabled": true, "silenceThresholdDBFS": -30, "futureOption": {"nested": [1, 2]}, "futureVolumeCurve": 0.4}"#.utf8).write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(
            store.loadPreferences(),
            PlaybackPreferences(rate: 1.25, silenceSkippingEnabled: true, silenceThresholdDBFS: -30)
        )
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.corruptionBackupURL)
    }

    func testEmptyJSONObjectLoadsDefaultsWithoutCorruption() throws {
        try Data("{}".utf8).write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.corruptionBackupURL)
    }

    func testUTF8ByteOrderMarkKeepsPreferencesOrIsBackedUpConsistently() throws {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(#"{"rate": 1.5, "silenceSkippingEnabled": true, "silenceThresholdDBFS": -30}"#.utf8))
        try data.write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let loaded = store.loadPreferences()
        if store.recoveredFromCorruption {
            XCTAssertEqual(loaded, .defaults)
            XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.corruptionBackupURL)), data)
        } else {
            XCTAssertEqual(loaded, PlaybackPreferences(rate: 1.5, silenceSkippingEnabled: true, silenceThresholdDBFS: -30))
            XCTAssertNil(store.corruptionBackupURL)
            XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
        }
    }

    func testJSONArrayInsteadOfObjectIsBackedUp() throws {
        let array = Data(#"[{"rate": 1.5}]"#.utf8)
        try array.write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: backupURL), array)
    }

    func testNullValueIsTreatedAsMissingKeyAndUsesDefault() throws {
        try Data(#"{"rate": null, "silenceSkippingEnabled": true}"#.utf8).write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), PlaybackPreferences(rate: 1.0, silenceSkippingEnabled: true))
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.corruptionBackupURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testBinaryGarbageIsBackedUpByteForByte() throws {
        let garbage = Data((0..<256).map { UInt8($0) })
        try garbage.write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: backupURL), garbage)
    }

    func testSymlinkToCorruptedPreferencesBacksUpTargetBytes() throws {
        let target = directory.appendingPathComponent("target.json")
        let corrupted = Data("{linked broken preferences".utf8)
        try corrupted.write(to: target)
        try FileManager.default.createSymbolicLink(at: preferencesURL, withDestinationURL: target)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(store.corruptionBackupURL?.lastPathComponent, "preferences.json.corrupt")
        XCTAssertEqual(try Data(contentsOf: backupURL), corrupted)
        XCTAssertEqual(try Data(contentsOf: target), corrupted)
    }

    func testSymlinkToHealthyPreferencesLoadsTargetValues() throws {
        let target = directory.appendingPathComponent("target.json")
        try Data(#"{"rate": 1.75}"#.utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: preferencesURL, withDestinationURL: target)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences().rate, 1.75)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.corruptionBackupURL)
    }

    func testBackupPathOccupiedByDirectoryIsReplacedWithCorruptedFileCopy() throws {
        let corrupted = Data("{broken".utf8)
        try corrupted.write(to: preferencesURL)
        try FileManager.default.createDirectory(at: backupURL, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: backupURL.appendingPathComponent("stale.txt"))
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertTrue(store.recoveredFromCorruption)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path, isDirectory: &isDirectory))
        XCTAssertFalse(isDirectory.boolValue)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(store.corruptionBackupURL)), corrupted)
    }

    func testRepeatedCorruptionReplacesBackupWithLatestBytes() throws {
        try Data("{first broken".utf8).write(to: preferencesURL)
        _ = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        let second = Data("[second broken".utf8)
        try second.write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: backupURL), second)
    }

    func testBackupURLStaysOnStoreAfterLaterSuccessfulLoad() throws {
        try Data("{broken".utf8).write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        _ = store.loadPreferences()
        XCTAssertNotNil(store.corruptionBackupURL)
        store.savePreferences(PlaybackPreferences(rate: 1.25))
        XCTAssertEqual(store.loadPreferences(), PlaybackPreferences(rate: 1.25))
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertEqual(store.corruptionBackupURL?.lastPathComponent, "preferences.json.corrupt")
    }

    func testLoadingCorruptedFileTwiceKeepsSameBackup() throws {
        let corrupted = Data("{broken twice".utf8)
        try corrupted.write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        _ = store.loadPreferences()
        XCTAssertEqual(store.loadPreferences(), .defaults)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: backupURL), corrupted)
        XCTAssertEqual(try Data(contentsOf: preferencesURL), corrupted)
    }
}
