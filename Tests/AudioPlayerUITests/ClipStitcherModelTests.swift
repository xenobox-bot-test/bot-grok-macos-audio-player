import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ClipStitcherModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("clip-stitcher-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let a = directory.appendingPathComponent("First.mp3")
        let b = directory.appendingPathComponent("Second.mp3")
        try Data([1, 2, 3]).write(to: a)
        try Data([1, 2, 3]).write(to: b)
        let vtt = """
        WEBVTT

        00:00:01.000 --> 00:00:04.000
        Welcome back to the show

        00:00:10.000 --> 00:00:14.000
        Today we talk about sleep
        """
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("First.vtt"))
        try Data(vtt.replacingOccurrences(of: "Today we talk about sleep", with: "A second episode quote").utf8)
            .write(to: directory.appendingPathComponent("Second.vtt"))
        first = AudioTrack(url: a, title: "First", duration: 120, kind: .podcast)
        second = AudioTrack(url: b, title: "Second", duration: 120, kind: .podcast)
        model = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        model.selectQueueTrack(id: first.id)
        model.clipStitcher.attach(store())
        model.clipStitcher.open(player: model)
    }

    override func tearDown() async throws {
        model.clipStitcher.stopPreview()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<ClipStitchState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("stitch.json"))
    }

    func testSelectAcrossEpisodesEditUndoAndPersist() throws {
        let stitcher = model.clipStitcher
        XCTAssertFalse(stitcher.createProject("  "))
        XCTAssertTrue(stitcher.createProject("Highlights"))
        XCTAssertTrue(model.selectQueueTrack(id: second.id))
        XCTAssertNotNil(model.addBookmark(forTrackID: second.id, at: 11, title: "Remember this"))
        XCTAssertTrue(model.selectQueueTrack(id: first.id))
        stitcher.reloadCandidates()

        stitcher.search = "sleep"
        XCTAssertEqual(stitcher.visibleCandidates.count, 1)
        let transcript = try XCTUnwrap(stitcher.visibleCandidates.first)
        let bookmark = try XCTUnwrap(stitcher.candidates.first { $0.clip.kind == .bookmark })
        XCTAssertEqual(bookmark.clip.start, 10)
        XCTAssertEqual(bookmark.clip.end, 14)
        stitcher.toggleCandidate(transcript.id)
        stitcher.toggleCandidate(bookmark.id)
        XCTAssertTrue(stitcher.addSelected())
        XCTAssertEqual(stitcher.project?.clips.count, 2)
        XCTAssertTrue(stitcher.selectedCandidates.isEmpty)

        let clips = try XCTUnwrap(stitcher.project?.clips)
        XCTAssertTrue(stitcher.moveClip(clips[1].id, by: -1))
        XCTAssertEqual(stitcher.project?.clips.first?.id, clips[1].id)
        XCTAssertTrue(stitcher.updateClip(clips[0].id, title: "Trimmed", start: "0:11", end: "0:13", gain: 0.5, transition: "1"))
        XCTAssertFalse(stitcher.updateClip(clips[0].id, title: "Bad", start: "20", end: "10", gain: 1, transition: ""))
        XCTAssertEqual(stitcher.project?.clips.last?.title, "Trimmed")

        let restored = ClipStitcherModel()
        restored.attach(store())
        restored.open(player: model)
        XCTAssertEqual(restored.saved, stitcher.saved)

        XCTAssertTrue(stitcher.undo())
        XCTAssertEqual(stitcher.project?.clips.last?.title, clips[0].title)
        XCTAssertTrue(stitcher.duplicateProject())
        XCTAssertEqual(stitcher.saved.projects.count, 2)
        XCTAssertTrue(stitcher.deleteProject())
        XCTAssertEqual(stitcher.saved.projects.count, 1)
    }

    func testExportImportAndRecoverMissingSource() throws {
        let stitcher = model.clipStitcher
        XCTAssertTrue(stitcher.createProject("Export"))
        let output = directory.appendingPathComponent("reel.json")
        XCTAssertFalse(stitcher.export(to: output, format: .manifest))
        XCTAssertTrue(stitcher.addCustom(trackID: first.id, title: "Opening", start: "0", end: "5"))
        XCTAssertFalse(stitcher.addCustom(trackID: first.id, title: "Too long", start: "0", end: "500"))
        XCTAssertTrue(stitcher.updateSettings(title: "Renamed", transition: .gap, seconds: 1, maximumMinutes: 5))
        XCTAssertTrue(stitcher.export(to: output, format: .manifest))
        XCTAssertEqual(stitcher.project?.lastExportPath, output.path)

        XCTAssertTrue(stitcher.importManifest(from: output))
        XCTAssertEqual(stitcher.saved.projects.count, 2)
        XCTAssertEqual(stitcher.project?.title, "Renamed")
        XCTAssertEqual(stitcher.project?.transition, .gap)

        try FileManager.default.removeItem(at: first.url)
        XCTAssertEqual(stitcher.issues.map(\.kind), [.missingFile])
        XCTAssertFalse(stitcher.export(to: directory.appendingPathComponent("chapters.txt"), format: .chapters))
        let clip = try XCTUnwrap(stitcher.project?.clips.first)
        XCTAssertTrue(stitcher.relinkClip(clip.id, to: second.id))
        XCTAssertTrue(stitcher.issues.isEmpty)
        XCTAssertTrue(stitcher.export(to: directory.appendingPathComponent("chapters.txt"), format: .chapters))

        let invalid = directory.appendingPathComponent("invalid.json")
        try Data("broken".utf8).write(to: invalid)
        XCTAssertFalse(stitcher.importManifest(from: invalid))
        XCTAssertEqual(stitcher.saved.projects.count, 2)
    }

    func testPreviewMovesBetweenEpisodesAndStops() throws {
        let stitcher = model.clipStitcher
        XCTAssertTrue(stitcher.createProject("Preview"))
        XCTAssertTrue(stitcher.addCustom(trackID: first.id, title: "One", start: "1", end: "3"))
        XCTAssertTrue(stitcher.addCustom(trackID: second.id, title: "Two", start: "10", end: "12"))
        let clips = try XCTUnwrap(stitcher.project?.clips)

        XCTAssertTrue(stitcher.preview(startMonitoring: false))
        XCTAssertEqual(stitcher.previewClipID, clips[0].id)
        XCTAssertEqual(model.currentTime, 1, accuracy: 0.01)
        XCTAssertTrue(model.seek(to: 3))
        stitcher.checkPreview()
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertEqual(stitcher.previewClipID, clips[1].id)
        XCTAssertTrue(model.seek(to: 12))
        stitcher.checkPreview()
        XCTAssertNil(stitcher.previewClipID)
        XCTAssertFalse(model.isPlaying)
    }

    func testPersistenceFailuresPreserveEditsAndRecoverCorruption() throws {
        let stitcher = model.clipStitcher
        let folder = directory.appendingPathComponent("folder", isDirectory: true)
        let storage = StudyFileStore<ClipStitchState>(fileURL: folder.appendingPathComponent("state.json"))
        stitcher.attach(storage)
        XCTAssertTrue(stitcher.createProject("Saved"))
        XCTAssertTrue(stitcher.addCustom(trackID: first.id, title: "One", start: "1", end: "3"))
        let before = stitcher.saved

        try FileManager.default.removeItem(at: folder)
        try Data("blocker".utf8).write(to: folder)
        let id = try XCTUnwrap(stitcher.project?.clips.first?.id)
        XCTAssertFalse(stitcher.removeClip(id))
        XCTAssertEqual(stitcher.saved, before)
        XCTAssertNotNil(stitcher.errorText)

        let corrupt = store()
        try Data("broken".utf8).write(to: corrupt.fileURL)
        stitcher.attach(corrupt)
        XCTAssertTrue(stitcher.loadFailed)
        XCTAssertFalse(stitcher.createProject("Blocked"))
        XCTAssertTrue(stitcher.recover())
        XCTAssertEqual(try String(contentsOf: corrupt.backupURL, encoding: .utf8), "broken")
        XCTAssertTrue(stitcher.createProject("Recovered"))
    }
}
