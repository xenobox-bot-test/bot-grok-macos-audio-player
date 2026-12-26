import XCTest
@testable import AudioPlayerCore

final class LibraryFolderWatchTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("folder-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func folder(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    private func wav(_ relative: String, duration: TimeInterval = 1) throws -> URL {
        let url = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SilentWAV.data(duration: duration).write(to: url)
        return url
    }

    private func stamp(_ path: String, bytes: Int64 = 100, modified: TimeInterval = 1) -> LibraryFolderFileStamp {
        LibraryFolderFileStamp(path: path, byteCount: bytes, modifiedAt: modified)
    }

    func testSnapshotListsSupportedAudioRecursivelyAndSkipsHiddenAndUnsupportedFiles() throws {
        let music = try folder("music")
        try wav("music/one.wav")
        try wav("music/nested/two.mp3")
        try wav("music/.hidden.wav")
        try Data("notes".utf8).write(to: music.appendingPathComponent("notes.txt"))
        let snapshot = LibraryFolderSnapshotReader.snapshot(sourceFolders: [music])
        XCTAssertEqual(snapshot.files.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["two.mp3", "one.wav"])
        XCTAssertTrue(snapshot.missingFolderKeys.isEmpty)
        XCTAssertTrue(snapshot.files.allSatisfy { $0.byteCount > 0 })
    }

    func testSnapshotWithoutRecursionIgnoresSubfolders() throws {
        let music = try folder("music")
        try wav("music/one.wav")
        try wav("music/nested/two.wav")
        let snapshot = LibraryFolderSnapshotReader.snapshot(sourceFolders: [music], recursive: false)
        XCTAssertEqual(snapshot.files.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["one.wav"])
    }

    func testSnapshotRecordsMissingSourceFolders() throws {
        let music = try folder("music")
        let gone = directory.appendingPathComponent("gone")
        let snapshot = LibraryFolderSnapshotReader.snapshot(sourceFolders: [music, gone])
        XCTAssertEqual(snapshot.missingFolderKeys, [LibrarySourceFolders.normalizedKey(gone)])
        XCTAssertEqual(snapshot.sourceFolderKeys.count, 2)
    }

    func testSnapshotChangesWhenAFileIsStillBeingCopied() throws {
        let music = try folder("music")
        let file = try wav("music/one.wav", duration: 1)
        let before = LibraryFolderSnapshotReader.snapshot(sourceFolders: [music])
        try SilentWAV.data(duration: 3).write(to: file)
        let after = LibraryFolderSnapshotReader.snapshot(sourceFolders: [music])
        XCTAssertNotEqual(before, after)
        XCTAssertEqual(before.filePaths, after.filePaths)
    }

    func testNewFilePathsOnlyIncludeFilesAbsentFromThePreviousSnapshot() {
        let previous = LibraryFolderSnapshot(files: [stamp("/a.wav")])
        let current = LibraryFolderSnapshot(files: [stamp("/a.wav", bytes: 200), stamp("/b.wav")])
        XCTAssertEqual(current.newFilePaths(comparedTo: previous), ["/b.wav"])
    }

    func testFirstObservationRecordsBaselineWithoutReportingChange() {
        var tracker = LibraryFolderWatchTracker()
        let snapshot = LibraryFolderSnapshot(files: [stamp("/a.wav")])
        XCTAssertEqual(tracker.observe(snapshot), .baselineRecorded)
        XCTAssertEqual(tracker.baseline, snapshot)
        XCTAssertEqual(tracker.observe(snapshot), .unchanged)
    }

    func testChangedSnapshotWaitsUntilItRepeatsBeforeSettling() {
        var tracker = LibraryFolderWatchTracker(baseline: LibraryFolderSnapshot(files: [stamp("/a.wav")]))
        let changed = LibraryFolderSnapshot(files: [stamp("/a.wav"), stamp("/b.wav")])
        XCTAssertEqual(tracker.observe(changed), .waitingForFilesToSettle)
        XCTAssertTrue(tracker.isWaitingForFilesToSettle)
        XCTAssertEqual(tracker.observe(changed), .settledChange(newFilePaths: ["/b.wav"]))
        XCTAssertFalse(tracker.isWaitingForFilesToSettle)
        XCTAssertEqual(tracker.baseline, changed)
    }

    func testFileGrowingBetweenObservationsKeepsWaiting() {
        var tracker = LibraryFolderWatchTracker(baseline: LibraryFolderSnapshot(files: [stamp("/a.wav")]))
        let partial = LibraryFolderSnapshot(files: [stamp("/a.wav"), stamp("/b.wav", bytes: 10)])
        let grown = LibraryFolderSnapshot(files: [stamp("/a.wav"), stamp("/b.wav", bytes: 50)])
        let complete = LibraryFolderSnapshot(files: [stamp("/a.wav"), stamp("/b.wav", bytes: 90)])
        XCTAssertEqual(tracker.observe(partial), .waitingForFilesToSettle)
        XCTAssertEqual(tracker.observe(grown), .waitingForFilesToSettle)
        XCTAssertEqual(tracker.observe(complete), .waitingForFilesToSettle)
        XCTAssertEqual(tracker.observe(complete), .settledChange(newFilePaths: ["/b.wav"]))
    }

    func testChangeThatReturnsToBaselineIsUnchanged() {
        let baseline = LibraryFolderSnapshot(files: [stamp("/a.wav")])
        var tracker = LibraryFolderWatchTracker(baseline: baseline)
        XCTAssertEqual(tracker.observe(LibraryFolderSnapshot(files: [stamp("/a.wav"), stamp("/tmp.wav")])), .waitingForFilesToSettle)
        XCTAssertEqual(tracker.observe(baseline), .unchanged)
        XCTAssertFalse(tracker.isWaitingForFilesToSettle)
    }

    func testRemovedFileSettlesWithoutNewFilePaths() {
        var tracker = LibraryFolderWatchTracker(baseline: LibraryFolderSnapshot(files: [stamp("/a.wav"), stamp("/b.wav")]))
        let removed = LibraryFolderSnapshot(files: [stamp("/a.wav")])
        XCTAssertEqual(tracker.observe(removed), .waitingForFilesToSettle)
        XCTAssertEqual(tracker.observe(removed), .settledChange(newFilePaths: []))
    }

    func testFilePreferencesRoundTripEnabledFlagAndBaseline() {
        let url = directory.appendingPathComponent("prefs/folder-watch-preferences.json")
        let store = FileLibraryFolderWatchPreferencesStore(fileURL: url)
        XCTAssertEqual(store.loadLibraryFolderWatchPreferences(), LibraryFolderWatchPreferences())
        let baseline = LibraryFolderSnapshot(sourceFolderKeys: ["/music"], files: [stamp("/music/a.wav")])
        store.saveLibraryFolderWatchPreferences(LibraryFolderWatchPreferences(isEnabled: false, baseline: baseline))
        let loaded = FileLibraryFolderWatchPreferencesStore(fileURL: url).loadLibraryFolderWatchPreferences()
        XCTAssertFalse(loaded.isEnabled)
        XCTAssertEqual(loaded.baseline, baseline)
    }

    func testPreferencesDecodeMissingAndDamagedFieldsWithWatchingOn() throws {
        XCTAssertTrue(try JSONDecoder().decode(LibraryFolderWatchPreferences.self, from: Data("{}".utf8)).isEnabled)
        let damaged = try JSONDecoder().decode(LibraryFolderWatchPreferences.self, from: Data("{\"baseline\": 3}".utf8))
        XCTAssertNil(damaged.baseline)
        let url = directory.appendingPathComponent("broken.json")
        try Data("not json".utf8).write(to: url)
        XCTAssertEqual(FileLibraryFolderWatchPreferencesStore(fileURL: url).loadLibraryFolderWatchPreferences(), LibraryFolderWatchPreferences())
    }

    func testStatusTextDescribesWatchingWaitingAddedAndOffStates() {
        XCTAssertEqual(LibraryFolderWatchText.status(isEnabled: false, hasSourceFolders: true, isWaiting: false, lastAddedCount: nil, lastRejectedCount: 0), "Folder watching is off")
        XCTAssertEqual(LibraryFolderWatchText.status(isEnabled: true, hasSourceFolders: false, isWaiting: false, lastAddedCount: nil, lastRejectedCount: 0), "Add a source folder to watch for new files")
        XCTAssertEqual(LibraryFolderWatchText.status(isEnabled: true, hasSourceFolders: true, isWaiting: true, lastAddedCount: nil, lastRejectedCount: 0), "Waiting for new files to finish copying")
        XCTAssertEqual(LibraryFolderWatchText.status(isEnabled: true, hasSourceFolders: true, isWaiting: false, lastAddedCount: nil, lastRejectedCount: 0), "Watching source folders for new files")
        XCTAssertEqual(LibraryFolderWatchText.status(isEnabled: true, hasSourceFolders: true, isWaiting: false, lastAddedCount: 1, lastRejectedCount: 0), "Added 1 new file")
        XCTAssertEqual(LibraryFolderWatchText.status(isEnabled: true, hasSourceFolders: true, isWaiting: false, lastAddedCount: 3, lastRejectedCount: 2), "Added 3 new files, 2 unreadable files skipped")
    }
}
