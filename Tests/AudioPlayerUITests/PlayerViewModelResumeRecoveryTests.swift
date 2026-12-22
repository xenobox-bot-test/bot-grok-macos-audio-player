import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelResumeRecoveryTests: XCTestCase {
    private var directory: URL!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("resume-recovery-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in ["one", "two"] {
            let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
            try SilentWAV.data(duration: 60).write(to: url)
            tracks.append(AudioTrack(url: url, title: name, duration: 60))
        }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var resumeURL: URL {
        directory.appendingPathComponent("resume.json")
    }

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func makeModel(resumeStore: (any ResumePositionStore)?) -> PlayerViewModel {
        PlayerViewModel(
            library: tracks,
            controller: PlaybackController(engine: StubAudioEngine(), resumeStore: resumeStore),
            libraryStore: nil
        )
    }

    func testControllerWithFileResumeStoreSavesPositionOnPause() throws {
        let store = FileResumePositionStore(fileURL: resumeURL)
        let model = makeModel(resumeStore: store)
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.seek(to: 20))
        model.togglePlayPause()
        XCTAssertEqual(FileResumePositionStore(fileURL: resumeURL).position(for: tracks[0].id) ?? 0, 20, accuracy: 0.001)
    }

    func testRestartedControllerResumesSavedPosition() throws {
        let first = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertTrue(first.playFromLibrary(trackID: tracks[1].id))
        XCTAssertTrue(first.seek(to: 25))
        first.togglePlayPause()

        let restarted = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertTrue(restarted.playFromLibrary(trackID: tracks[1].id))
        XCTAssertEqual(restarted.currentTime, 25, accuracy: 0.001)
    }

    func testCorruptedResumeStoreExposesRecoveryWarning() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertEqual(model.resumeCorruptionBackupURL?.lastPathComponent, "resume.json.corrupt")
        XCTAssertEqual(
            model.resumeRecoveryWarningText,
            "Resume positions file was damaged and backed up as resume.json.corrupt"
        )
        XCTAssertFalse(model.isResumeRecoveryWarningDismissed)
        XCTAssertNil(model.libraryRecoveryWarningText)
    }

    func testHealthyResumeStoreHasNoRecoveryWarning() {
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertNil(model.resumeRecoveryWarningText)
        XCTAssertNil(model.resumeCorruptionBackupURL)
    }

    func testModelWithoutResumeStoreHasNoRecoveryWarning() {
        let model = makeModel(resumeStore: nil)
        XCTAssertNil(model.resumeRecoveryWarningText)
        let memory = makeModel(resumeStore: InMemoryResumePositionStore())
        XCTAssertNil(memory.resumeRecoveryWarningText)
    }

    func testDismissingResumeWarningKeepsBackupFile() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        model.dismissResumeRecoveryWarning()
        XCTAssertTrue(model.isResumeRecoveryWarningDismissed)
        XCTAssertNotNil(model.resumeCorruptionBackupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: resumeURL).path))
    }

    func testSavingResumePositionAfterCorruptionKeepsBackup() throws {
        let corrupted = Data("{broken resume".utf8)
        try corrupted.write(to: resumeURL)
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.seek(to: 15))
        model.togglePlayPause()
        XCTAssertEqual(try Data(contentsOf: CorruptStoreBackup.backupURL(for: resumeURL)), corrupted)
        XCTAssertEqual(FileResumePositionStore(fileURL: resumeURL).position(for: tracks[0].id) ?? 0, 15, accuracy: 0.001)
    }

    func testRootViewRendersResumeRecoveryWarningAndDismissedState() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        let model = makeModel(resumeStore: FileResumePositionStore(fileURL: resumeURL))
        render(AudioPlayerRootView(model: model))
        let warning = try XCTUnwrap(model.resumeRecoveryWarningText)
        render(ResumeRecoveryWarningBanner(model: model, warning: warning), width: 260, height: 80)
        model.dismissResumeRecoveryWarning()
        render(AudioPlayerRootView(model: model))
    }

    func testRootViewRendersLibraryAndResumeWarningsTogether() throws {
        try Data("{broken resume".utf8).write(to: resumeURL)
        let libraryURL = directory.appendingPathComponent("library.json")
        try Data("{broken library".utf8).write(to: libraryURL)
        let model = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(
                engine: StubAudioEngine(),
                resumeStore: FileResumePositionStore(fileURL: resumeURL)
            ),
            libraryStore: FileLibraryStore(fileURL: libraryURL)
        )
        XCTAssertNotNil(model.libraryRecoveryWarningText)
        XCTAssertNotNil(model.resumeRecoveryWarningText)
        render(AudioPlayerRootView(model: model))
        model.dismissLibraryRecoveryWarning()
        render(AudioPlayerRootView(model: model))
    }
}
