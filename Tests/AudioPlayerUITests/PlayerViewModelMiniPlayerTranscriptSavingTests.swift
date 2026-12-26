import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerTranscriptSavingTests: XCTestCase {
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
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mini-player-transcript-saving-\(UUID().uuidString)", isDirectory: true)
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
        try XCTUnwrap(model.miniPlayerTranscriptRows.first { $0.cueID == cueID })
    }

    func testBookmarkingALineSavesABookmarkAtItsStartWithTheLineAsLabel() throws {
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
        let line = try row(1)
        XCTAssertTrue(model.canSaveMiniPlayerTranscriptRow(line))
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(line))
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertEqual(model.currentTrackBookmarks.first?.time, 65)
        XCTAssertEqual(model.currentTrackBookmarks.first?.title, "Today we talk about sleep")
        XCTAssertEqual(model.currentTrackBookmarks.first?.trackID, episode.id)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Bookmarked at 1:05")
    }

    func testBookmarkingTheSameLineTwiceDoesNotDuplicateTheBookmark() throws {
        let line = try row(2)
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(line))
        XCTAssertFalse(model.bookmarkMiniPlayerTranscriptRow(line))
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Already bookmarked at 1:12")
    }

    func testBookmarkedLinesAreMarkedAndOtherLinesAreNot() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        XCTAssertTrue(model.isMiniPlayerTranscriptRowBookmarked(try row(1)))
        XCTAssertFalse(model.isMiniPlayerTranscriptRowBookmarked(try row(2)))
        XCTAssertEqual(model.miniPlayerTranscriptBookmarkedCueIDs, [1])
        XCTAssertEqual(model.miniPlayerTranscriptRowBookmarkTitle(try row(1)), "Bookmarked")
        XCTAssertEqual(model.miniPlayerTranscriptRowBookmarkTitle(try row(2)), MiniPlayerTranscriptText.bookmarkLineTitle)
    }

    func testSavingALineToTheJournalStoresAQuoteAtTheLineStartForThisEpisode() throws {
        XCTAssertTrue(model.listeningJournal.isEmpty)
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(1)))
        XCTAssertEqual(model.listeningJournal.count, 1)
        let entry = try XCTUnwrap(model.listeningJournal.first)
        XCTAssertEqual(entry.text, "\u{201C}Today we talk about sleep\u{201D}")
        XCTAssertEqual(entry.position, 65)
        XCTAssertEqual(entry.trackID, episode.id)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Saved to Journal at 1:05")
        XCTAssertEqual(model.miniPlayerListeningJournalCurrentEpisodeCount, 1)
    }

    func testSavingTheSameLineToTheJournalTwiceDoesNotDuplicateTheEntry() throws {
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(2)))
        XCTAssertFalse(model.saveMiniPlayerTranscriptRowToJournal(try row(2)))
        XCTAssertEqual(model.listeningJournal.count, 1)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Already in the Journal at 1:12")
    }

    func testJournalSavedLinesAreMarked() throws {
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(2)))
        XCTAssertTrue(model.isMiniPlayerTranscriptRowSavedToJournal(try row(2)))
        XCTAssertFalse(model.isMiniPlayerTranscriptRowSavedToJournal(try row(1)))
        XCTAssertFalse(model.isMiniPlayerTranscriptRowBookmarked(try row(2)))
        XCTAssertEqual(model.miniPlayerTranscriptRowJournalTitle(try row(2)), "In Journal")
    }

    func testCurrentLineButtonsSaveTheSpokenLine() throws {
        XCTAssertFalse(model.canSaveCurrentMiniPlayerTranscriptLine)
        XCTAssertFalse(model.bookmarkCurrentMiniPlayerTranscriptLine())
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.noCurrentLine)
        XCTAssertTrue(model.seek(to: 66))
        XCTAssertTrue(model.canSaveCurrentMiniPlayerTranscriptLine)
        XCTAssertTrue(model.bookmarkCurrentMiniPlayerTranscriptLine())
        XCTAssertEqual(model.currentTrackBookmarks.first?.time, 65)
        XCTAssertTrue(model.saveCurrentMiniPlayerTranscriptLineToJournal())
        XCTAssertEqual(model.listeningJournal.first?.position, 65)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Saved to Journal at 1:05")
    }

    func testLineFromAnotherEpisodeIsRejected() throws {
        let foreign = MiniPlayerTranscriptRow(cueID: 42, startTime: 10, timeText: "0:10", text: "Elsewhere", isCurrent: false)
        XCTAssertFalse(model.canSaveMiniPlayerTranscriptRow(foreign))
        XCTAssertFalse(model.bookmarkMiniPlayerTranscriptRow(foreign))
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.foreignLine)
        XCTAssertFalse(model.saveMiniPlayerTranscriptRowToJournal(foreign))
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.foreignLine)
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
        XCTAssertTrue(model.listeningJournal.isEmpty)
    }

    func testSwitchingEpisodesClearsSavedLineIndicators() throws {
        XCTAssertTrue(model.bookmarkMiniPlayerTranscriptRow(try row(1)))
        XCTAssertTrue(model.saveMiniPlayerTranscriptRowToJournal(try row(1)))
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertTrue(model.miniPlayerTranscriptBookmarkedCueIDs.isEmpty)
        XCTAssertTrue(model.miniPlayerTranscriptJournalSavedCueIDs.isEmpty)
        XCTAssertFalse(model.canSaveCurrentMiniPlayerTranscriptLine)
    }

    func testNoTrackRejectsSavingTheCurrentLine() {
        let empty = PlayerViewModel(library: [], controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()))
        XCTAssertNil(empty.currentTrack)
        XCTAssertFalse(empty.bookmarkCurrentMiniPlayerTranscriptLine())
        XCTAssertEqual(empty.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.noTrack)
        XCTAssertFalse(empty.saveCurrentMiniPlayerTranscriptLineToJournal())
        XCTAssertEqual(empty.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.noTrack)
        let foreign = MiniPlayerTranscriptRow(cueID: 0, startTime: 1, timeText: "0:01", text: "Welcome", isCurrent: false)
        XCTAssertFalse(empty.bookmarkMiniPlayerTranscriptRow(foreign))
        XCTAssertEqual(empty.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.noTrack)
    }

    func testSavingTheCurrentLineAfterStoppingUsesTheSavedStoppedLine() throws {
        let resumeStore = InMemoryResumePositionStore()
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id),
            engine: StubAudioEngine(),
            resumeStore: resumeStore
        )
        let stopped = PlayerViewModel(library: [episode, plain], controller: controller)
        XCTAssertTrue(stopped.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(stopped.seek(to: 66))
        XCTAssertTrue(stopped.stop())
        XCTAssertEqual(stopped.currentTime, 0)
        XCTAssertTrue(stopped.canSaveCurrentMiniPlayerTranscriptLine)
        XCTAssertTrue(stopped.bookmarkCurrentMiniPlayerTranscriptLine())
        XCTAssertEqual(stopped.currentTrackBookmarks.first?.time, 65)
        XCTAssertEqual(stopped.miniPlayerTranscriptStatusText, "Bookmarked at 1:05")
        XCTAssertTrue(stopped.saveCurrentMiniPlayerTranscriptLineToJournal())
        XCTAssertEqual(stopped.listeningJournal.first?.position, 65)
        XCTAssertEqual(stopped.listeningJournal.first?.text, "\u{201C}Today we talk about sleep\u{201D}")
        XCTAssertEqual(stopped.miniPlayerTranscriptStatusText, "Saved to Journal at 1:05")
    }
}
