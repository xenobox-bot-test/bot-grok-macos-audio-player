import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerTranscriptTests: XCTestCase {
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
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mini-player-transcript-\(UUID().uuidString)", isDirectory: true)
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

    private func pasteboard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("mini-player-transcript-\(UUID().uuidString)"))
    }

    func testLoadedTranscriptListsEveryLineAndHighlightsTheSpokenLine() {
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertTrue(model.miniPlayerTranscriptHasLines)
        XCTAssertTrue(model.miniPlayerTranscriptIsHighlighted)
        XCTAssertEqual(model.miniPlayerTranscriptEpisodeText, "Episode")
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.text), [
            "Welcome back to the show",
            "Today we talk about sleep",
            "Sleep helps memory",
            "Thanks for listening",
        ])
        XCTAssertEqual(model.miniPlayerTranscriptCountText, "4 lines")
        XCTAssertNil(model.miniPlayerTranscriptEmptyText)
        XCTAssertTrue(model.seek(to: 66))
        XCTAssertEqual(model.miniPlayerTranscriptRows.filter(\.isCurrent).map(\.cueID), [1])
        XCTAssertEqual(model.miniPlayerTranscriptCurrentLineText, "1:05  Today we talk about sleep")
    }

    func testBeforeTheFirstLineThereIsNoCurrentLine() {
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertNil(model.miniPlayerTranscriptCurrentLine)
        XCTAssertEqual(model.miniPlayerTranscriptCurrentLineText, MiniPlayerTranscriptText.noCurrentLine)
        XCTAssertFalse(model.canCopyCurrentMiniPlayerTranscriptLine)
        XCTAssertFalse(model.canJumpToCurrentMiniPlayerTranscriptLine)
    }

    func testSearchFiltersLinesAndReportsNoMatches() {
        model.miniPlayerTranscriptSearchText = "sleep"
        XCTAssertEqual(model.miniPlayerTranscriptRows.map(\.cueID), [1, 2])
        XCTAssertEqual(model.miniPlayerTranscriptCountText, "2 of 4 lines")
        model.miniPlayerTranscriptSearchText = "ocean"
        XCTAssertTrue(model.miniPlayerTranscriptRows.isEmpty)
        XCTAssertEqual(model.miniPlayerTranscriptEmptyText, "No transcript lines match \u{201C}ocean\u{201D}")
        XCTAssertFalse(model.canCopyVisibleMiniPlayerTranscriptLines)
        model.clearMiniPlayerTranscriptSearch()
        XCTAssertEqual(model.miniPlayerTranscriptRows.count, 4)
    }

    func testTappingALineJumpsPlaybackToItsStart() throws {
        let row = try XCTUnwrap(model.miniPlayerTranscriptRows.first { $0.cueID == 2 })
        XCTAssertTrue(model.canJumpToMiniPlayerTranscriptRow(row))
        XCTAssertTrue(model.jumpToMiniPlayerTranscriptRow(row))
        XCTAssertEqual(model.currentTime, 72, accuracy: 0.01)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Jumped to the transcript line at 1:12")
        XCTAssertEqual(model.miniPlayerTranscriptRows.filter(\.isCurrent).map(\.cueID), [2])
        model.dismissMiniPlayerTranscriptStatus()
        XCTAssertNil(model.miniPlayerTranscriptStatusText)
    }

    func testNextAndPreviousLineButtonsStepThroughTheTranscript() {
        XCTAssertFalse(model.canJumpToPreviousMiniPlayerTranscriptLine)
        XCTAssertTrue(model.canJumpToNextMiniPlayerTranscriptLine)
        XCTAssertTrue(model.jumpToNextMiniPlayerTranscriptLine())
        XCTAssertEqual(model.currentTime, 1, accuracy: 0.01)
        XCTAssertTrue(model.jumpToNextMiniPlayerTranscriptLine())
        XCTAssertEqual(model.currentTime, 65, accuracy: 0.01)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Jumped to the transcript line at 1:05")
        XCTAssertTrue(model.seek(to: 68))
        XCTAssertTrue(model.jumpToPreviousMiniPlayerTranscriptLine())
        XCTAssertEqual(model.currentTime, 65, accuracy: 0.01)
        XCTAssertTrue(model.jumpToPreviousMiniPlayerTranscriptLine())
        XCTAssertEqual(model.currentTime, 1, accuracy: 0.01)
        XCTAssertFalse(model.jumpToPreviousMiniPlayerTranscriptLine())
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.noPreviousLine)
    }

    func testJumpToCurrentLineReturnsToTheStartOfTheSpokenLine() {
        XCTAssertTrue(model.seek(to: 68))
        XCTAssertTrue(model.jumpToCurrentMiniPlayerTranscriptLine())
        XCTAssertEqual(model.currentTime, 65, accuracy: 0.01)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Jumped to the transcript line at 1:05")
    }

    func testCopyCurrentLineAndVisibleLinesWriteTimestampedText() {
        let board = pasteboard()
        XCTAssertTrue(model.seek(to: 66))
        XCTAssertTrue(model.copyCurrentMiniPlayerTranscriptLine(to: board))
        XCTAssertEqual(board.string(forType: .string), "[1:05] Today we talk about sleep")
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Copied the transcript line at 1:05")
        model.miniPlayerTranscriptSearchText = "sleep"
        XCTAssertTrue(model.copyVisibleMiniPlayerTranscriptLines(to: board))
        XCTAssertEqual(board.string(forType: .string), "[1:05] Today we talk about sleep\n[1:12] Sleep helps memory")
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Copied 2 transcript lines")
    }

    func testEpisodeWithoutATranscriptShowsTheMissingMessage() {
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertEqual(model.currentTrack?.id, plain.id)
        XCTAssertFalse(model.miniPlayerTranscriptHasLines)
        XCTAssertFalse(model.miniPlayerTranscriptIsHighlighted)
        XCTAssertTrue(model.miniPlayerTranscriptRows.isEmpty)
        XCTAssertEqual(model.miniPlayerTranscriptEmptyText, MiniPlayerTranscriptText.missing)
        XCTAssertEqual(model.miniPlayerTranscriptButtonHelp, MiniPlayerTranscriptText.missing)
        XCTAssertFalse(model.canJumpToNextMiniPlayerTranscriptLine)
        XCTAssertFalse(model.jumpToNextMiniPlayerTranscriptLine())
    }

    func testReloadPicksUpATranscriptAddedNextToTheEpisode() throws {
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertTrue(model.miniPlayerTranscriptRows.isEmpty)
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Plain.vtt"))
        XCTAssertTrue(model.miniPlayerTranscriptRows.isEmpty)
        XCTAssertTrue(model.reloadMiniPlayerTranscript())
        XCTAssertEqual(model.miniPlayerTranscriptRows.count, 4)
        XCTAssertEqual(model.miniPlayerTranscriptStatusText, "Reloaded the transcript with 4 lines")
    }

    func testNoTrackDisablesTranscriptActions() {
        let empty = PlayerViewModel(library: [], controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()))
        XCTAssertNil(empty.currentTrack)
        XCTAssertEqual(empty.miniPlayerTranscriptEmptyText, MiniPlayerTranscriptText.noTrack)
        XCTAssertEqual(empty.miniPlayerTranscriptEpisodeText, MiniPlayerTranscriptText.noTrack)
        XCTAssertFalse(empty.canReloadMiniPlayerTranscript)
        XCTAssertFalse(empty.reloadMiniPlayerTranscript())
        XCTAssertEqual(empty.miniPlayerTranscriptStatusText, MiniPlayerTranscriptText.noTrack)
    }

    private func stoppedTranscriptModel(resumeStore: InMemoryResumePositionStore?) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id),
            engine: StubAudioEngine(),
            resumeStore: resumeStore
        )
        let stopped = PlayerViewModel(library: [episode, plain], controller: controller)
        stopped.playFromLibrary(trackID: episode.id)
        return stopped
    }

    func testStoppedPlaybackFollowsTheSavedStoppedLineInsteadOfTheStart() {
        let resumeStore = InMemoryResumePositionStore()
        let stopped = stoppedTranscriptModel(resumeStore: resumeStore)
        XCTAssertTrue(stopped.seek(to: 73))
        XCTAssertTrue(stopped.stop())
        XCTAssertEqual(stopped.state, .stopped)
        XCTAssertEqual(stopped.currentTime, 0)
        XCTAssertEqual(resumeStore.position(for: episode.id), 73)
        XCTAssertEqual(stopped.miniPlayerTranscriptPlaybackTime, 73)
        XCTAssertEqual(stopped.miniPlayerFollowedTranscriptCueID, 2)
        XCTAssertEqual(stopped.miniPlayerTranscriptRows.filter(\.isCurrent).map(\.cueID), [2])
        XCTAssertEqual(stopped.miniPlayerTranscriptCurrentLineText, "1:12  Sleep helps memory")
        XCTAssertTrue(stopped.canCopyCurrentMiniPlayerTranscriptLine)
        XCTAssertTrue(stopped.canSaveCurrentMiniPlayerTranscriptLine)
    }

    func testNextAndPreviousLineWhileStoppedStepFromTheSavedStoppedLine() {
        let resumeStore = InMemoryResumePositionStore()
        let stopped = stoppedTranscriptModel(resumeStore: resumeStore)
        XCTAssertTrue(stopped.seek(to: 73))
        XCTAssertTrue(stopped.stop())
        XCTAssertTrue(stopped.canJumpToNextMiniPlayerTranscriptLine)
        XCTAssertTrue(stopped.jumpToNextMiniPlayerTranscriptLine())
        XCTAssertEqual(stopped.currentTime, 78, accuracy: 0.01)
        XCTAssertEqual(stopped.miniPlayerTranscriptStatusText, "Jumped to the transcript line at 1:18")
        XCTAssertEqual(stopped.miniPlayerTranscriptRows.filter(\.isCurrent).map(\.cueID), [3])
    }

    func testPreviousLineWhileStoppedStepsBackFromTheSavedStoppedLine() {
        let resumeStore = InMemoryResumePositionStore()
        let stopped = stoppedTranscriptModel(resumeStore: resumeStore)
        XCTAssertTrue(stopped.seek(to: 74.5))
        XCTAssertTrue(stopped.stop())
        XCTAssertTrue(stopped.canJumpToPreviousMiniPlayerTranscriptLine)
        XCTAssertTrue(stopped.jumpToPreviousMiniPlayerTranscriptLine())
        XCTAssertEqual(stopped.currentTime, 72, accuracy: 0.01)
        XCTAssertEqual(stopped.miniPlayerTranscriptRows.filter(\.isCurrent).map(\.cueID), [2])
    }

    func testSeekingWhileStoppedFollowsTheNewPlayheadInTheTranscript() {
        let resumeStore = InMemoryResumePositionStore()
        let stopped = stoppedTranscriptModel(resumeStore: resumeStore)
        XCTAssertTrue(stopped.seek(to: 73))
        XCTAssertTrue(stopped.stop())
        XCTAssertTrue(stopped.seek(to: 66))
        XCTAssertEqual(stopped.state, .stopped)
        XCTAssertEqual(stopped.miniPlayerTranscriptPlaybackTime, 66)
        XCTAssertEqual(stopped.miniPlayerTranscriptCurrentLineText, "1:05  Today we talk about sleep")
    }

    func testStoppedPlaybackWithoutASavedPositionFollowsThePlayhead() {
        let stopped = stoppedTranscriptModel(resumeStore: nil)
        XCTAssertTrue(stopped.seek(to: 73))
        XCTAssertTrue(stopped.stop())
        XCTAssertEqual(stopped.miniPlayerTranscriptPlaybackTime, 0)
        XCTAssertNil(stopped.miniPlayerTranscriptCurrentLine)
        XCTAssertEqual(stopped.miniPlayerTranscriptCurrentLineText, MiniPlayerTranscriptText.noCurrentLine)
    }

    func testPausedPlaybackKeepsFollowingThePausedLine() {
        let resumeStore = InMemoryResumePositionStore()
        let paused = stoppedTranscriptModel(resumeStore: resumeStore)
        XCTAssertTrue(paused.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(paused.seek(to: 66))
        XCTAssertTrue(paused.togglePlayPause())
        XCTAssertEqual(paused.state, .paused)
        XCTAssertEqual(paused.miniPlayerTranscriptPlaybackTime, 66)
        XCTAssertEqual(paused.miniPlayerTranscriptCurrentLineText, "1:05  Today we talk about sleep")
    }
}
