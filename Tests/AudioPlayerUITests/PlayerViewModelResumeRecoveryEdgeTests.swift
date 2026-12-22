import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelResumeRecoveryEdgeTests: XCTestCase {
    private var directory: URL!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("resume-recovery-ui-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in ["one", "two"] {
            let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
            try SilentWAV.data(duration: 60).write(to: url)
            tracks.append(AudioTrack(url: url, title: name, duration: 60))
        }
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: resumeURL.path)
        try? FileManager.default.removeItem(at: directory)
    }

    private var resumeURL: URL {
        directory.appendingPathComponent("resume.json")
    }

    private var libraryURL: URL {
        directory.appendingPathComponent("library.json")
    }

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func makeModel(resumeStore: (any ResumePositionStore)?, libraryStore: (any LibraryStore)? = nil) -> PlayerViewModel {
        PlayerViewModel(
            library: libraryStore == nil ? tracks : [],
            controller: PlaybackController(engine: StubAudioEngine(), resumeStore: resumeStore),
            libraryStore: libraryStore
        )
    }

    func testZeroByteResumeFileShowsRecoveryWarning() throws {
        try Data().write(to: resumeURL)
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertEqual(
            model.resumeRecoveryWarningText,
            "Resume positions file was damaged and backed up as resume.json.corrupt"
        )
        XCTAssertEqual(try Data(contentsOf: CorruptStoreBackup.backupURL(for: resumeURL)).count, 0)
    }

    func testResumeWorksAfterRecoveryAndNewModelShowsNoWarning() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        let first = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertNotNil(first.resumeRecoveryWarningText)
        XCTAssertTrue(first.playFromLibrary(trackID: tracks[0].id))
        XCTAssertEqual(first.currentTime, 0, accuracy: 0.001)
        XCTAssertTrue(first.seek(to: 22))
        first.togglePlayPause()

        let restarted = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertNil(restarted.resumeRecoveryWarningText)
        XCTAssertTrue(restarted.playFromLibrary(trackID: tracks[0].id))
        XCTAssertEqual(restarted.currentTime, 22, accuracy: 0.001)
        XCTAssertEqual(try Data(contentsOf: CorruptStoreBackup.backupURL(for: resumeURL)), Data("{broken resume".utf8))
    }

    func testDismissedResumeWarningStaysDismissedWhileModelLives() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        model.dismissResumeRecoveryWarning()
        model.dismissResumeRecoveryWarning()
        XCTAssertTrue(model.isResumeRecoveryWarningDismissed)
        XCTAssertNotNil(model.resumeRecoveryWarningText)
        XCTAssertFalse(model.isLibraryRecoveryWarningDismissed)
        render(AudioPlayerRootView(model: model))
    }

    func testNewModelFromUnchangedCorruptedResumeFileShowsWarningAgain() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        let first = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        first.dismissResumeRecoveryWarning()
        let second = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertFalse(second.isResumeRecoveryWarningDismissed)
        XCTAssertNotNil(second.resumeRecoveryWarningText)
    }

    func testDismissingLibraryWarningKeepsResumeWarning() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        try Data("{broken library".utf8).write(to: libraryURL)
        let model = makeModel(
            resumeStore: FileResumePositionStore(fileURL: resumeURL),
            libraryStore: FileLibraryStore(fileURL: libraryURL)
        )
        XCTAssertNotNil(model.libraryRecoveryWarningText)
        XCTAssertNotNil(model.resumeRecoveryWarningText)
        model.dismissLibraryRecoveryWarning()
        XCTAssertTrue(model.isLibraryRecoveryWarningDismissed)
        XCTAssertFalse(model.isResumeRecoveryWarningDismissed)
        XCTAssertNotNil(model.resumeRecoveryWarningText)
        render(AudioPlayerRootView(model: model))
    }

    func testDismissingResumeWarningKeepsLibraryWarning() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        try Data("{broken library".utf8).write(to: libraryURL)
        let model = makeModel(
            resumeStore: FileResumePositionStore(fileURL: resumeURL),
            libraryStore: FileLibraryStore(fileURL: libraryURL)
        )
        model.dismissResumeRecoveryWarning()
        XCTAssertTrue(model.isResumeRecoveryWarningDismissed)
        XCTAssertFalse(model.isLibraryRecoveryWarningDismissed)
        XCTAssertNotNil(model.libraryRecoveryWarningText)
        render(AudioPlayerRootView(model: model))
    }

    func testBothWarningsAndImportSummaryRenderAtNarrowAndWideWidths() async throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        try Data("{broken library".utf8).write(to: libraryURL)
        let model = makeModel(
            resumeStore: FileResumePositionStore(fileURL: resumeURL),
            libraryStore: FileLibraryStore(fileURL: libraryURL)
        )
        let music = directory.appendingPathComponent("music")
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        try SilentWAV.data(duration: 1).write(to: music.appendingPathComponent("three.wav"))
        await model.importFolder(music)
        XCTAssertNotNil(model.importSummaryText)
        XCTAssertNotNil(model.libraryRecoveryWarningText)
        XCTAssertNotNil(model.resumeRecoveryWarningText)
        render(AudioPlayerRootView(model: model, onRequestImportFolder: {}, onRequestImportFiles: {}), width: 420, height: 360)
        render(AudioPlayerRootView(model: model), width: 1600, height: 900)
        let resumeWarning = try XCTUnwrap(model.resumeRecoveryWarningText)
        render(ResumeRecoveryWarningBanner(model: model, warning: resumeWarning), width: 200, height: 60)
    }

    func testDanglingSymlinkResumeFileShowsNoWarning() throws {
        try FileManager.default.createSymbolicLink(at: resumeURL, withDestinationURL: directory.appendingPathComponent("nowhere.json"))
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertNil(model.resumeRecoveryWarningText)
        XCTAssertNil(model.resumeCorruptionBackupURL)
    }

    func testSymlinkToCorruptedResumeFileShowsWarningAndBacksUpTargetBytes() throws {
        let target = directory.appendingPathComponent("target.json")
        let corrupted = Data("{linked broken".utf8)
        try corrupted.write(to: target)
        try FileManager.default.createSymbolicLink(at: resumeURL, withDestinationURL: target)
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertNotNil(model.resumeRecoveryWarningText)
        XCTAssertEqual(try Data(contentsOf: CorruptStoreBackup.backupURL(for: resumeURL)), corrupted)
    }

    func testDirectoryAtResumePathShowsNoWarning() throws {
        try FileManager.default.createDirectory(at: resumeURL, withIntermediateDirectories: true)
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertNil(model.resumeRecoveryWarningText)
    }

    func testUnreadableResumeFileShowsNoWarning() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: resumeURL.path)
        guard !FileManager.default.isReadableFile(atPath: resumeURL.path) else {
            throw XCTSkip("current user can read files without permission bits")
        }
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertNil(model.resumeRecoveryWarningText)
        XCTAssertFalse(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: resumeURL).path))
    }

    func testResumeFileWithOnlyInvalidEntriesShowsNoWarning() throws {
        try Data(#"{"not-a-uuid": 30}"#.utf8).write(to: resumeURL)
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertNil(model.resumeRecoveryWarningText)
    }
}
