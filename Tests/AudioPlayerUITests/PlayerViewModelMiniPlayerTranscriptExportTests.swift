import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerTranscriptExportTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    private let vtt = """
    WEBVTT

    00:00:01.000 --> 00:00:04.000
    Welcome back to the show

    00:01:05.000 --> 00:01:09.000
    Today we talk about sleep

    00:01:12.000 --> 00:01:15.000
    Sleep helps memory

    00:01:18.000 --> 00:01:21.000
    Thanks for listening
    """

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mini-player-transcript-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Episode.vtt"))
        episode = AudioTrack(url: directory.appendingPathComponent("Episode.mp3"), title: "Episode", duration: 300, kind: .podcast)
        plain = AudioTrack(url: directory.appendingPathComponent("Plain.mp3"), title: "Plain", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        model = PlayerViewModel(library: [episode, plain], controller: controller)
        model.selectQueueTrack(id: episode.id)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func row(_ cueID: Int) throws -> MiniPlayerTranscriptRow {
        try XCTUnwrap(MiniPlayerTranscriptList.rows(cues: model.currentTrackTranscriptCues, search: "", currentCueID: nil).first { $0.cueID == cueID })
    }

    private func output(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    private func contents(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    func testSwitchingEpisodesClearsSearchFilterAndStatus() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        model.miniPlayerTranscriptSearchText = "sleep"
        model.miniPlayerTranscriptSavedFilter = .bookmarked
        XCTAssertNotNil(model.miniPlayerTranscriptStatusText)
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Plain.vtt"))
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertEqual(model.miniPlayerTranscriptSearchText, "")
        XCTAssertEqual(model.miniPlayerTranscriptSavedFilter, .all)
        XCTAssertNil(model.miniPlayerTranscriptStatusText)
        XCTAssertFalse(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertEqual(model.miniPlayerTranscriptRows.count, 4)
        XCTAssertTrue(model.selectQueueTrack(id: episode.id))
        XCTAssertEqual(model.miniPlayerTranscriptSavedFilter, .all)
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
    }

    func testSameEpisodeKeepsSearchFilterAndStatus() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        model.miniPlayerTranscriptSearchText = "sleep"
        model.miniPlayerTranscriptSavedFilter = .bookmarked
        let status = model.miniPlayerTranscriptStatusText
        XCTAssertTrue(model.seek(to: 70))
        XCTAssertTrue(model.selectQueueTrack(id: episode.id))
        model.reconcileMiniPlayerTranscriptEpisode()
        XCTAssertEqual(model.miniPlayerTranscriptSearchText, "sleep")
        XCTAssertEqual(model.miniPlayerTranscriptSavedFilter, .bookmarked)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, status)
        XCTAssertTrue(model.canUndoMiniPlayerTranscriptSave)
    }

    func testReloadKeepsTheCurrentFilterAndNewEpisodeKeepsItsOwnInput() throws {
        model.miniPlayerTranscriptSearchText = "sleep"
        model.miniPlayerTranscriptSavedFilter = .saved
        XCTAssertTrue(model.reloadMiniPlayerTranscript())
        XCTAssertEqual(model.miniPlayerTranscriptSearchText, "sleep")
        XCTAssertEqual(model.miniPlayerTranscriptSavedFilter, .saved)
        XCTAssertTrue(model.playFromLibrary(trackID: plain.id))
        model.miniPlayerTranscriptSearchText = "new"
        model.miniPlayerTranscriptSavedFilter = .inJournal
        XCTAssertTrue(model.seek(to: 10))
        XCTAssertEqual(model.miniPlayerTranscriptSearchText, "new")
        XCTAssertEqual(model.miniPlayerTranscriptSavedFilter, .inJournal)
    }

    func testExportUsesTheCombinedSearchAndFilterInEveryFormat() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(2)))
        model.miniPlayerTranscriptSearchText = "sleep"
        model.miniPlayerTranscriptSavedFilter = .bookmarked
        for format in MiniPlayerTranscriptExportFormat.allCases {
            let url = output("export.\(format.fileExtension)")
            XCTAssertTrue(model.exportMiniPlayerTranscript(format: format, to: url))
            let text = try contents(url)
            XCTAssertTrue(text.contains("Today we talk about sleep"))
            XCTAssertFalse(text.contains("Sleep helps memory"))
            XCTAssertFalse(text.contains("Welcome back to the show"))
            XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Exported 1 transcript line to export.\(format.fileExtension)")
            XCTAssertNil(model.miniPlayerTranscriptExportErrorText)
        }
        XCTAssertEqual(model.miniPlayerTranscriptSavedFilter, .bookmarked)
        XCTAssertEqual(model.miniPlayerTranscriptSearchText, "sleep")
    }

    func testEntireTranscriptScopeIgnoresSearchAndFilter() throws {
        model.miniPlayerTranscriptSearchText = "ocean"
        model.miniPlayerTranscriptSavedFilter = .inJournal
        XCTAssertFalse(model.canExportMiniPlayerTranscript)
        model.setMiniPlayerTranscriptExportScope(.entireTranscript)
        XCTAssertTrue(model.canExportMiniPlayerTranscript)
        XCTAssertEqual(model.miniPlayerTranscriptExportSummary, "Export will include 4 lines from the entire transcript")
        let url = output("all.md")
        XCTAssertTrue(model.exportMiniPlayerTranscript(format: .markdown, to: url))
        let text = try contents(url)
        XCTAssertTrue(text.contains("Welcome back to the show"))
        XCTAssertTrue(text.contains("Thanks for listening"))
        XCTAssertFalse(text.contains("Filter:"))
        XCTAssertFalse(text.contains("Search:"))
    }

    func testTimingOffsetIsAppliedOnlyWhenRequested() throws {
        XCTAssertTrue(model.setTranscriptTimingOffset(-2))
        let original = try XCTUnwrap(model.prepareMiniPlayerTranscriptExport(format: .webVTT))
        XCTAssertTrue(original.document.content.contains("00:00:01.000 --> 00:00:04.000"))
        model.setMiniPlayerTranscriptExportAppliesTimingOffset(true)
        let adjusted = try XCTUnwrap(model.prepareMiniPlayerTranscriptExport(format: .webVTT))
        XCTAssertTrue(adjusted.document.content.contains("00:00:03.000 --> 00:00:06.000"))
    }

    func testPreferencesPersistAcrossViewModelsAndEpisodeChanges() throws {
        let store = MiniPlayerJSONFileStore<MiniPlayerTranscriptExportPreferences>(fileURL: output("preferences.json"))
        model.attachMiniPlayerTranscriptExportStore(store)
        model.setMiniPlayerTranscriptExportScope(.entireTranscript)
        model.setMiniPlayerTranscriptExportAppliesTimingOffset(true)
        XCTAssertTrue(model.exportMiniPlayerTranscript(format: .webVTT, to: output("saved.vtt")))
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertEqual(model.miniPlayerTranscriptExportPreferences.scope, .entireTranscript)

        let restored = PlayerViewModel(
            library: [episode, plain],
            controller: PlaybackController(playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        restored.attachMiniPlayerTranscriptExportStore(store)
        XCTAssertEqual(restored.miniPlayerTranscriptExportPreferences.format, .webVTT)
        XCTAssertEqual(restored.miniPlayerTranscriptExportPreferences.scope, .entireTranscript)
        XCTAssertTrue(restored.miniPlayerTranscriptExportPreferences.appliesTimingOffset)
        XCTAssertEqual(restored.miniPlayerTranscriptExportDirectory?.standardizedFileURL.path, directory.standardizedFileURL.path)
    }

    func testCorruptPreferencesShowAWarningAndRecoverOnNextSave() throws {
        let store = MiniPlayerJSONFileStore<MiniPlayerTranscriptExportPreferences>(fileURL: output("preferences.json"))
        try Data("not json".utf8).write(to: store.fileURL)
        model.attachMiniPlayerTranscriptExportStore(store)
        XCTAssertEqual(model.miniPlayerTranscriptExportPreferences, MiniPlayerTranscriptExportPreferences())
        XCTAssertNotNil(model.miniPlayerTranscriptExportPreferencesWarning)
        model.setMiniPlayerTranscriptExportScope(.entireTranscript)
        XCTAssertNil(model.miniPlayerTranscriptExportPreferencesWarning)
        XCTAssertEqual(try store.load()?.scope, .entireTranscript)
        XCTAssertEqual(try contents(store.backupURL), "not json")
    }

    func testEmptyExportAndMissingEpisodeReportErrorsWithoutWriting() {
        model.miniPlayerTranscriptSearchText = "ocean"
        let url = output("empty.txt")
        XCTAssertFalse(model.exportMiniPlayerTranscript(format: .plainText, to: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(model.miniPlayerTranscriptExportErrorText, MiniPlayerTranscriptExportError.noLines.localizedDescription)
        XCTAssertFalse(model.canRetryMiniPlayerTranscriptExport)

        let empty = PlayerViewModel(library: [], controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()))
        XCTAssertNil(empty.prepareMiniPlayerTranscriptExport())
        XCTAssertEqual(empty.miniPlayerTranscriptExportErrorText, MiniPlayerTranscriptText.noTrack)
        empty.dismissMiniPlayerTranscriptExportError()
        XCTAssertNil(empty.miniPlayerTranscriptExportErrorText)
    }

    func testExportDoesNotOverwriteTheOriginalTranscript() throws {
        let source = output("Episode.vtt")
        XCTAssertFalse(model.exportMiniPlayerTranscript(format: .webVTT, to: source))
        XCTAssertEqual(try contents(source), vtt)
        XCTAssertEqual(model.miniPlayerTranscriptExportErrorText, MiniPlayerTranscriptExportError.protectedFile.localizedDescription)
    }

    func testFailedWriteCanBeRetried() throws {
        let folder = directory.appendingPathComponent("later", isDirectory: true)
        let url = folder.appendingPathComponent("retry.md")
        XCTAssertFalse(model.exportMiniPlayerTranscript(format: .markdown, to: url))
        XCTAssertTrue(model.canRetryMiniPlayerTranscriptExport)
        XCTAssertNotNil(model.miniPlayerTranscriptExportErrorText)
        XCTAssertEqual(model.miniPlayerTranscriptExportPreferences.format, .markdown)
        XCTAssertNil(model.miniPlayerTranscriptExportPreferences.lastDirectoryPath)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertTrue(model.retryMiniPlayerTranscriptExport())
        XCTAssertTrue(try contents(url).contains("Welcome back to the show"))
        XCTAssertFalse(model.canRetryMiniPlayerTranscriptExport)
        XCTAssertNil(model.miniPlayerTranscriptExportErrorText)
    }

    func testSwitchingEpisodesCancelsPendingAndFailedExports() throws {
        let request = try XCTUnwrap(model.prepareMiniPlayerTranscriptExport(format: .plainText))
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertTrue(model.selectQueueTrack(id: episode.id))
        let url = output("stale.txt")
        XCTAssertFalse(model.completeMiniPlayerTranscriptExport(request, to: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(model.miniPlayerTranscriptExportErrorText, MiniPlayerTranscriptExportError.episodeChanged.localizedDescription)

        let failedURL = directory.appendingPathComponent("missing", isDirectory: true).appendingPathComponent("failed.md")
        XCTAssertFalse(model.exportMiniPlayerTranscript(format: .markdown, to: failedURL))
        XCTAssertTrue(model.canRetryMiniPlayerTranscriptExport)
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertFalse(model.canRetryMiniPlayerTranscriptExport)
        XCTAssertNil(model.miniPlayerTranscriptExportErrorText)
        XCTAssertFalse(model.retryMiniPlayerTranscriptExport())
    }
}
