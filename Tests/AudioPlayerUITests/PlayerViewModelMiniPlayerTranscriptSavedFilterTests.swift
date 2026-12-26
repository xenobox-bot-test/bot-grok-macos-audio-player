import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerTranscriptSavedFilterTests: XCTestCase {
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
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mini-player-transcript-filter-\(UUID().uuidString)", isDirectory: true)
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

    private func pasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("mini-player-transcript-filter-\(UUID().uuidString)"))
    }

    private func saveSampleLines() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(2)))
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(3)))
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(3)))
    }

    func testAllFilterShowsEveryLineByDefault() {
        XCTAssertEqual(model.miniPlayerTranscriptSavedFilter, .all)
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [0, 1, 2, 3])
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.all), "All (4)")
        XCTAssertFalse(model.canShowAllMiniPlayerTranscriptLines)
    }

    func testSavedFilterShowsBookmarkedOrJournalLinesWithCounts() throws {
        try saveSampleLines()
        model.miniPlayerTranscriptSavedFilter = .saved
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [1, 2, 3])
        XCTAssertEqual(model.miniPlayerTranscriptCountText, "3 of 4 lines")
        model.miniPlayerTranscriptSavedFilter = .bookmarked
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [1, 3])
        model.miniPlayerTranscriptSavedFilter = .inJournal
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [2, 3])
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.all), "All (4)")
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.saved), "Saved (3)")
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.bookmarked), "Bookmarked (2)")
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.inJournal), "In Journal (2)")
    }

    func testFilterCombinesWithSearchAndCountsFollowTheSearch() throws {
        try saveSampleLines()
        model.miniPlayerTranscriptSearchText = "sleep"
        model.miniPlayerTranscriptSavedFilter = .saved
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [1, 2])
        XCTAssertEqual(model.miniPlayerTranscriptCountText, "2 of 4 lines")
        model.miniPlayerTranscriptSavedFilter = .bookmarked
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [1])
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.all), "All (2)")
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.inJournal), "In Journal (1)")
        model.miniPlayerTranscriptSavedFilter = .inJournal
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [2])
    }

    func testEmptyFilterExplainsItselfAndShowAllLinesResetsFilterAndSearch() throws {
        model.miniPlayerTranscriptSavedFilter = .bookmarked
        XCTAssertTrue(model.miniPlayerTranscriptRows.isEmpty)
        XCTAssertEqual(model.miniPlayerTranscriptEmptyText, "No bookmarked transcript lines")
        XCTAssertTrue(model.canShowAllMiniPlayerTranscriptLines)
        XCTAssertFalse(model.canCopyVisibleMiniPlayerTranscriptLines)
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        model.miniPlayerTranscriptSearchText = "memory"
        XCTAssertTrue(model.miniPlayerTranscriptRows.isEmpty)
        XCTAssertEqual(model.miniPlayerTranscriptEmptyText, "No bookmarked transcript lines match \u{201C}memory\u{201D}")
        model.miniPlayerTranscriptSearchText = "ocean"
        XCTAssertEqual(model.miniPlayerTranscriptEmptyText, "No transcript lines match \u{201C}ocean\u{201D}")
        model.showAllMiniPlayerTranscriptLines()
        XCTAssertEqual(model.miniPlayerTranscriptSavedFilter, .all)
        XCTAssertEqual(model.miniPlayerTranscriptSearchText, "")
        XCTAssertEqual(model.miniPlayerTranscriptRows.count, 4)
        XCTAssertNil(model.miniPlayerTranscriptEmptyText)
        XCTAssertFalse(model.canShowAllMiniPlayerTranscriptLines)
    }

    func testCopyVisibleLinesCopiesOnlyTheFilteredAndSearchedLines() throws {
        try saveSampleLines()
        let board = pasteboard()
        model.miniPlayerTranscriptSavedFilter = .inJournal
        XCTAssertTrue(model.copyVisibleMiniPlayerTranscriptLines(to: board))
        XCTAssertEqual(board.string(forType: .string), "[1:12] Sleep helps memory\n[1:18] Thanks for listening")
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Copied 2 transcript lines")
        model.miniPlayerTranscriptSearchText = "thanks"
        XCTAssertTrue(model.copyVisibleMiniPlayerTranscriptLines(to: board))
        XCTAssertEqual(board.string(forType: .string), "[1:18] Thanks for listening")
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Copied 1 transcript line")
        model.miniPlayerTranscriptSavedFilter = .bookmarked
        model.miniPlayerTranscriptSearchText = "welcome"
        XCTAssertFalse(model.copyVisibleMiniPlayerTranscriptLines(to: board))
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.noVisibleLines)
    }

    func testUndoRemovesTheBookmarkJustSavedFromTheTranscript() throws {
        XCTAssertFalse(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        XCTAssertTrue(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertEqual(model.miniPlayerTranscriptUndoableSave?.kind, .bookmark)
        XCTAssertEqual(model.miniPlayerTranscriptUndoableSave?.itemID, model.currentTrackBookmarks.first?.id)
        XCTAssertEqual(model.miniPlayerTranscriptUndoSaveHelp, "Undo the bookmark at 1:05")
        XCTAssertTrue(model.undoMiniPlayerTranscriptSave())
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
        XCTAssertFalse(model.isMiniPlayerTranscriptRowBookmarked(try row(1)))
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Removed the bookmark at 1:05")
        XCTAssertFalse(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertFalse(model.undoMiniPlayerTranscriptSave())
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.nothingToUndoSave)
    }

    func testUndoRemovesTheJournalEntryJustSavedFromTheTranscript() throws {
        XCTAssertTrue(model.saveCurrentMiniPlayerTranscriptLineToJournal() == false)
        XCTAssertTrue(model.seek(to: 73))
        XCTAssertTrue(model.saveCurrentMiniPlayerTranscriptLineToJournal())
        XCTAssertEqual(model.listeningJournal.count, 1)
        XCTAssertEqual(model.miniPlayerTranscriptUndoableSave?.kind, .journal)
        XCTAssertEqual(model.miniPlayerTranscriptUndoableSave?.itemID, model.listeningJournal.first?.id)
        XCTAssertTrue(model.undoMiniPlayerTranscriptSave())
        XCTAssertTrue(model.listeningJournal.isEmpty)
        XCTAssertFalse(model.isMiniPlayerTranscriptRowSavedToJournal(try row(2)))
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Removed the Journal entry at 1:12")
        XCTAssertFalse(model.canUndoMiniPlayerTranscriptSave)
    }

    func testUndoOnlyRevertsTheMostRecentSave() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(2)))
        XCTAssertEqual(model.miniPlayerTranscriptUndoableSave?.kind, .journal)
        XCTAssertTrue(model.undoMiniPlayerTranscriptSave())
        XCTAssertTrue(model.listeningJournal.isEmpty)
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertFalse(model.canUndoMiniPlayerTranscriptSave)
    }

    func testUndoUpdatesFilterCountsAndFilteredRows() throws {
        try saveSampleLines()
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(0)))
        model.miniPlayerTranscriptSavedFilter = .inJournal
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [0, 2, 3])
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.inJournal), "In Journal (3)")
        XCTAssertTrue(model.undoMiniPlayerTranscriptSave())
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [2, 3])
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.inJournal), "In Journal (2)")
        XCTAssertEqual(model.miniPlayerTranscriptFilterTitle(.saved), "Saved (3)")
    }

    func testUndoClearsWhenTheSavedItemWasDeletedElsewhere() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        let bookmarkID = try XCTUnwrap(model.currentTrackBookmarks.first?.id)
        XCTAssertTrue(model.removeBookmark(id: bookmarkID))
        XCTAssertFalse(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertNil(model.miniPlayerTranscriptUndoableSave)
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(2)))
        let entryID = try XCTUnwrap(model.listeningJournal.first?.id)
        XCTAssertTrue(model.deleteListeningJournalEntry(id: entryID))
        XCTAssertFalse(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertFalse(model.undoMiniPlayerTranscriptSave())
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.nothingToUndoSave)
    }

    func testUndoClearsWhenSwitchingEpisodesAndStaysClearedOnReturn() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        XCTAssertTrue(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertFalse(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertTrue(model.selectQueueTrack(id: episode.id))
        XCTAssertFalse(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
    }

    func testDuplicateSaveKeepsTheEarlierUndoAvailable() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        XCTAssertFalse(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        XCTAssertTrue(model.canUndoMiniPlayerTranscriptSave)
        XCTAssertTrue(model.undoMiniPlayerTranscriptSave())
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
    }
}
