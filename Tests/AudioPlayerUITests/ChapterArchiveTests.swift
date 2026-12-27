import AVFoundation
import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ChapterArchiveTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var completed: AudioTrack!
    private var duplicate: AudioTrack!
    private var original: AudioTrack!
    private var missing: AudioTrack!
    private var model: ChapterArchiveModel!
    private var clock = Date().addingTimeInterval(120 * 86_400)

    private var url: URL { directory.appendingPathComponent("archive.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("chapter-archive-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        completed = AudioTrack(url: directory.appendingPathComponent("completed.wav"), title: "Completed", album: "Daily", duration: 300, kind: .podcast)
        original = AudioTrack(url: directory.appendingPathComponent("original.wav"), title: "Original", album: "Daily", duration: 300, kind: .podcast)
        duplicate = AudioTrack(url: directory.appendingPathComponent("duplicate.wav"), title: "Duplicate", album: "Daily", duration: 300, kind: .podcast)
        missing = AudioTrack(url: directory.appendingPathComponent("missing.wav"), title: "Missing", album: "Other", duration: 300, kind: .podcast)
        for track in [completed!, original!, duplicate!] {
            try Data(track.title.utf8).write(to: track.url)
        }
        player = PlayerViewModel(
            library: [completed, original, duplicate, missing],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: StubAudioEngine()),
            chapters: [
                Chapter(trackID: completed.id, title: "Completed Chapter", startTime: 0),
                Chapter(trackID: original.id, title: "Original Chapter", startTime: 0)
            ]
        )
        player.chapterPlaylists.automaticMonitoring = false
        XCTAssertTrue(player.markPlayed(trackID: completed.id))
        model = makeModel()
    }

    override func tearDown() async throws {
        model.cancelScan()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeModel() -> ChapterArchiveModel {
        let result = ChapterArchiveModel(
            now: { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) },
            inspector: { url in
                let name = url.lastPathComponent
                if name == "missing.wav" {
                    return ChapterArchiveFileInfo(problem: "The audio file is missing")
                }
                let fingerprint = name == "duplicate.wav" ? "original.wav" : name
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
                let modified = attributes?[.modificationDate] as? Date
                return ChapterArchiveFileInfo(size: 10, modifiedAt: modified, fingerprint: fingerprint)
            }
        )
        result.attach(StudyFileStore<ChapterArchiveState>(fileURL: url))
        result.connect(player: player)
        return result
    }

    private func saveNotes(_ notes: [ChapterNotebookNote]) throws {
        var state = ChapterNotebookState()
        state.notes = notes
        let store = StudyFileStore<ChapterNotebookState>(fileURL: directory.appendingPathComponent("notes.json"))
        try store.save(state)
        player.chapterPlaylists.notebook.attach(store)
    }

    func testScanFindsCompletedDuplicatesBrokenAndOldEpisodes() async throws {
        await model.scan()
        XCTAssertTrue(model.hasScanned)
        XCTAssertEqual(model.candidates.first(where: { $0.id == completed.id })?.reasons, [.completed])
        XCTAssertEqual(model.candidates.first(where: { $0.id == duplicate.id })?.duplicateOf, original.id)
        XCTAssertEqual(model.candidates.first(where: { $0.id == missing.id })?.reasons, [.broken])
        XCTAssertFalse(model.candidates.contains(where: { $0.id == original.id }))

        var rules = model.state.rules
        rules.includeOld = true
        XCTAssertTrue(model.saveRules(rules))
        XCTAssertEqual(model.candidates.first(where: { $0.id == original.id })?.reasons, [.old])
        XCTAssertFalse(model.selection.contains(original.id))
        model.selectAllEligible()
        XCTAssertEqual(model.selection.count, 4)
    }

    func testProtectionForCurrentEpisodesQuestionsShowsAndLatestEpisodes() async throws {
        try saveNotes([
            ChapterNotebookNote(trackID: completed.id, episodeTitle: completed.title, kind: .question, text: "What happened?")
        ])
        XCTAssertTrue(player.playFromLibrary(trackID: original.id))
        var initialRules = model.state.rules
        initialRules.includeOld = true
        XCTAssertTrue(model.saveRules(initialRules))
        await model.scan()

        XCTAssertTrue(try XCTUnwrap(model.candidates.first(where: { $0.id == completed.id })).isProtected)
        XCTAssertTrue(try XCTUnwrap(model.candidates.first(where: { $0.id == original.id })).isProtected)
        model.toggleSelection(completed.id)
        XCTAssertFalse(model.selection.contains(completed.id))

        let key = try XCTUnwrap(ShowIdentity.key(for: missing))
        XCTAssertTrue(model.saveShowRule(ChapterArchiveShowRule(id: key, name: "Other", keepAll: true)))
        XCTAssertTrue(try XCTUnwrap(model.candidates.first(where: { $0.id == missing.id })).isProtected)
        XCTAssertTrue(model.removeShowRule(key))
        XCTAssertFalse(try XCTUnwrap(model.candidates.first(where: { $0.id == missing.id })).isProtected)

        var rules = model.state.rules
        rules.protectOpenQuestions = false
        rules.protectAnnotated = true
        XCTAssertTrue(model.saveRules(rules))
        XCTAssertTrue(try XCTUnwrap(model.candidates.first(where: { $0.id == completed.id })).isProtected)

        rules.protectAnnotated = false
        rules.keepLatestPerShow = 1
        XCTAssertTrue(model.saveRules(rules))
        let latest = model.candidates.filter { $0.protection.contains("Among the latest episodes of this show") }
        XCTAssertTrue(latest.contains(where: { $0.id == missing.id }))
    }

    func testArchivePreservesNotesAndRestoresPlaylistEntriesAfterRestart() async throws {
        let note = ChapterNotebookNote(trackID: completed.id, episodeTitle: completed.title, position: 10, text: "Keep this note")
        try saveNotes([note])
        let candidates = player.chapterPlaylists.candidates(player: player)
        let playlistID = try XCTUnwrap(player.chapterPlaylists.create(name: "Saved Chapters", candidates: candidates))
        let before = try XCTUnwrap(player.chapterPlaylists.saved.playlists.first(where: { $0.id == playlistID }))

        await model.scan()
        model.selection = [completed.id]
        XCTAssertTrue(model.archiveSelected())
        XCTAssertTrue(player.isTrackHidden(completed.id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: completed.url.path))
        XCTAssertEqual(player.chapterPlaylists.notebook.state.notes, [note])
        XCTAssertEqual(model.state.archived.first?.notes, [note])
        XCTAssertEqual(model.state.archived.first?.chapters.count, 1)
        XCTAssertEqual(player.chapterPlaylists.saved.playlists.first(where: { $0.id == playlistID })?.entries.map { $0.trackID }, [original.id])

        let restored = makeModel()
        XCTAssertEqual(restored.state, model.state)
        XCTAssertTrue(restored.restore([completed.id]))
        XCTAssertFalse(player.isTrackHidden(completed.id))
        XCTAssertEqual(player.chapterPlaylists.saved.playlists.first(where: { $0.id == playlistID })?.entries, before.entries)
        XCTAssertTrue(restored.state.archived.isEmpty)
        XCTAssertEqual(restored.state.history.first?.restoredIDs, [completed.id])
        XCTAssertTrue(restored.state.keptIDs.contains(completed.id))

        await restored.scan()
        XCTAssertTrue(try XCTUnwrap(restored.candidates.first(where: { $0.id == completed.id })).isProtected)
        XCTAssertTrue(restored.clearRestoredHistory())
        XCTAssertTrue(restored.state.history.isEmpty)
    }

    func testRecoverDeletedNotesAndExportArchive() async throws {
        let note = ChapterNotebookNote(trackID: completed.id, episodeTitle: completed.title, text: "Preserved")
        try saveNotes([note])
        await model.scan()
        model.selection = [completed.id]
        XCTAssertTrue(model.archiveSelected())
        XCTAssertTrue(player.chapterPlaylists.notebook.delete(note.id))
        XCTAssertTrue(model.restoreMissingNotes(completed.id))
        XCTAssertEqual(player.chapterPlaylists.notebook.state.notes.map { $0.id }, [note.id])

        let output = directory.appendingPathComponent("archive.md")
        XCTAssertTrue(model.exportArchive(completed.id, to: output))
        XCTAssertTrue(try String(contentsOf: output, encoding: .utf8).contains("Preserved"))
        XCTAssertFalse(model.exportArchive(completed.id, to: completed.url))
        XCTAssertEqual(try Data(contentsOf: completed.url), Data(completed.title.utf8))
    }

    func testChangedLibraryAndFilesPreventStaleArchiving() async throws {
        await model.scan()
        model.selection = [completed.id]
        XCTAssertTrue(player.playFromLibrary(trackID: completed.id))
        XCTAssertFalse(model.archiveSelected())
        XCTAssertFalse(player.isTrackHidden(completed.id))
        XCTAssertTrue(model.state.archived.isEmpty)

        await model.scan()
        model.selection = [duplicate.id]
        try FileManager.default.removeItem(at: duplicate.url)
        XCTAssertFalse(model.archiveSelected())
        XCTAssertNotNil(model.errorText)
        XCTAssertTrue(model.state.history.isEmpty)
    }

    func testPlaylistSaveFailureRollsBackArchive() async throws {
        let candidates = player.chapterPlaylists.candidates(player: player)
        let playlistID = try XCTUnwrap(player.chapterPlaylists.create(name: "Rollback", candidates: candidates))
        let blocked = directory.appendingPathComponent("playlists.json")
        let store = StudyFileStore<ChapterPlaylistState>(fileURL: blocked)
        try store.save(player.chapterPlaylists.saved)
        player.chapterPlaylists.attach(store)

        let archive = player.chapterPlaylists.archive
        XCTAssertFalse(archive.loadFailed)
        await model.scan()
        model.selection = [completed.id]

        try FileManager.default.removeItem(at: blocked)
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
        XCTAssertFalse(model.archiveSelected())
        XCTAssertTrue(model.state.archived.isEmpty)
        XCTAssertTrue(model.state.history.isEmpty)
        XCTAssertFalse(player.isTrackHidden(completed.id))
        XCTAssertEqual(player.chapterPlaylists.saved.playlists.first(where: { $0.id == playlistID })?.entries.count, 2)
    }

    func testInvalidRulesAndStorageRecovery() async throws {
        var rules = model.state.rules
        rules.oldAfterDays = 0
        XCTAssertFalse(model.saveRules(rules))
        XCTAssertEqual(model.state.rules.oldAfterDays, 90)

        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        await model.scan()
        XCTAssertFalse(model.hasScanned)
        XCTAssertNotNil(model.errorText)
        try FileManager.default.removeItem(at: url)

        try Data("broken".utf8).write(to: url)
        let store = StudyFileStore<ChapterArchiveState>(fileURL: url)
        model.attach(store)
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.saveRules(ChapterArchiveRules()))
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(try String(contentsOf: store.backupURL, encoding: .utf8), "broken")
    }

    func testFileInspectorDetectsValidDamagedAndMissingAudio() throws {
        let valid = directory.appendingPathComponent("valid.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800))
        buffer.frameLength = 800
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        for index in 0..<800 { samples[index] = 0 }
        do {
            let file = try AVAudioFile(forWriting: valid, settings: format.settings)
            try file.write(from: buffer)
        }
        let info = try ChapterArchiveInspector.inspect(valid)
        XCTAssertNil(info.problem)
        XCTAssertNotNil(info.fingerprint)

        let copy = directory.appendingPathComponent("copy.wav")
        try FileManager.default.copyItem(at: valid, to: copy)
        XCTAssertEqual(try ChapterArchiveInspector.inspect(copy).fingerprint, info.fingerprint)

        let damaged = try ChapterArchiveInspector.inspect(completed.url)
        XCTAssertNotNil(damaged.problem)
        let absent = try ChapterArchiveInspector.inspect(missing.url)
        XCTAssertNotNil(absent.problem)
    }
}
