import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTranscriptCopyTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!
    private var pasteboard: NSPasteboard!

    private let vtt = """
    WEBVTT

    00:00:01.000 --> 00:00:04.000
    Welcome back to the show

    00:00:06.000 --> 00:00:09.000
    Today we talk about sleep

    00:00:12.000 --> 00:00:15.000
    Sleep helps memory

    00:00:20.000 --> 00:00:24.000
    Thanks for listening
    """

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-copy-vm-\(UUID().uuidString)", isDirectory: true)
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
        pasteboard = NSPasteboard(name: NSPasteboard.Name("transcript-copy-\(UUID().uuidString)"))
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: directory)
    }

    func testCopyTranscriptPutsTitleAndEveryTimestampedLineOnPasteboard() {
        XCTAssertTrue(model.canCopyTranscript)
        XCTAssertTrue(model.copyTranscript(to: pasteboard))
        XCTAssertEqual(
            pasteboard.string(forType: .string),
            """
            Episode

            [0:01] Welcome back to the show
            [0:06] Today we talk about sleep
            [0:12] Sleep helps memory
            [0:20] Thanks for listening
            """
        )
        XCTAssertEqual(model.transcriptCopyStatus, "Copied 4 lines")
    }

    func testCopyTranscriptAsMarkdownQuotesEveryLine() {
        XCTAssertTrue(model.copyTranscript(style: .markdown, to: pasteboard))
        XCTAssertEqual(
            pasteboard.string(forType: .string),
            """
            **Episode**

            > [0:01] Welcome back to the show
            > [0:06] Today we talk about sleep
            > [0:12] Sleep helps memory
            > [0:20] Thanks for listening
            """
        )
        XCTAssertEqual(model.transcriptCopyStatus, "Copied 4 lines as Markdown")
    }

    func testCopyMatchingLinesCopiesOnlySearchResults() {
        model.transcriptSearchText = "sleep"
        XCTAssertEqual(model.copyVisibleTranscriptLinesTitle, "Copy Matching Lines")
        XCTAssertTrue(model.copyVisibleTranscriptLines(to: pasteboard))
        XCTAssertEqual(
            pasteboard.string(forType: .string),
            """
            Episode

            [0:06] Today we talk about sleep
            [0:12] Sleep helps memory
            """
        )
        XCTAssertEqual(model.transcriptCopyStatus, "Copied 2 matching lines")
    }

    func testCopyMatchingLinesAsMarkdownKeepsSearchScope() {
        model.transcriptSearchText = "memory"
        XCTAssertTrue(model.copyVisibleTranscriptLines(style: .markdown, to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "**Episode**\n\n> [0:12] Sleep helps memory")
        XCTAssertEqual(model.transcriptCopyStatus, "Copied 1 matching line as Markdown")
    }

    func testCopyVisibleLinesWithoutSearchCopiesWholeTranscript() {
        XCTAssertEqual(model.copyVisibleTranscriptLinesTitle, "Copy Transcript")
        XCTAssertTrue(model.copyVisibleTranscriptLines(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.transcriptExportText(style: .plain))
        XCTAssertEqual(model.transcriptCopyStatus, "Copied 4 lines")
    }

    func testSearchWithNoMatchesCannotCopyMatchingLinesAndKeepsPasteboard() {
        pasteboard.clearContents()
        pasteboard.setString("keep me", forType: .string)
        model.transcriptSearchText = "zebra"
        XCTAssertFalse(model.canCopyVisibleTranscriptLines)
        XCTAssertFalse(model.copyVisibleTranscriptLines(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "keep me")
        XCTAssertNil(model.transcriptCopyStatus)
        XCTAssertTrue(model.canCopyTranscript)
    }

    func testCopyLineAddsTimestampAndEpisodeTitle() {
        let cue = model.currentTrackTranscriptCues[2]
        XCTAssertTrue(model.copyTranscriptLine(cue, to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "[0:12] Sleep helps memory — Episode")
        XCTAssertEqual(model.transcriptCopyStatus, "Copied line")
        XCTAssertTrue(model.copyTranscriptLine(cue, style: .markdown, to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "> [0:12] Sleep helps memory\n> — Episode")
        XCTAssertEqual(model.transcriptCopyStatus, "Copied line as Markdown")
    }

    func testCopyLineFromAnotherTranscriptIsRejected() {
        let foreign = TranscriptCue(id: 99, startTime: 1, endTime: 2, text: "Not in this transcript")
        XCTAssertFalse(model.copyTranscriptLine(foreign, to: pasteboard))
        XCTAssertNil(pasteboard.string(forType: .string))
    }

    func testCopyCurrentLineFollowsTheSpokenLineAndFailsInGaps() {
        XCTAssertTrue(model.seek(to: 7))
        XCTAssertTrue(model.canCopyCurrentTranscriptLine)
        XCTAssertTrue(model.copyCurrentTranscriptLine(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "[0:06] Today we talk about sleep — Episode")
        XCTAssertTrue(model.seek(to: 10))
        XCTAssertFalse(model.canCopyCurrentTranscriptLine)
        XCTAssertFalse(model.copyCurrentTranscriptLine(to: pasteboard))
    }

    func testTrackWithoutTranscriptCannotCopyAnything() {
        model.selectQueueTrack(id: plain.id)
        XCTAssertFalse(model.canCopyTranscript)
        XCTAssertFalse(model.canCopyVisibleTranscriptLines)
        XCTAssertFalse(model.copyTranscript(to: pasteboard))
        XCTAssertFalse(model.copyVisibleTranscriptLines(style: .markdown, to: pasteboard))
        XCTAssertFalse(model.copyCurrentTranscriptLine(to: pasteboard))
        XCTAssertNil(pasteboard.string(forType: .string))
    }

    func testCopyStatusDisappearsWhenSwitchingToAnotherTrack() {
        XCTAssertTrue(model.copyTranscript(to: pasteboard))
        XCTAssertEqual(model.transcriptCopyStatus, "Copied 4 lines")
        model.selectQueueTrack(id: plain.id)
        XCTAssertNil(model.transcriptCopyStatus)
    }

    func testCopyStatusOfPreviousTrackDoesNotReappearAfterFailedCopyOnAnotherTrack() {
        XCTAssertTrue(model.copyTranscript(to: pasteboard))
        model.selectQueueTrack(id: plain.id)
        XCTAssertFalse(model.copyTranscript(to: pasteboard))
        model.selectQueueTrack(id: episode.id)
        XCTAssertNil(model.transcriptCopyStatus)
    }

    func testCopyStatusStaysWhileTheSameTrackRemainsCurrent() {
        XCTAssertTrue(model.seek(to: 7))
        XCTAssertTrue(model.copyCurrentTranscriptLine(to: pasteboard))
        XCTAssertTrue(model.seek(to: 13))
        XCTAssertEqual(model.transcriptCopyStatus, "Copied line")
    }

    func testReloadingTranscriptClearsTheCopyStatus() throws {
        XCTAssertTrue(model.copyTranscript(style: .markdown, to: pasteboard))
        XCTAssertEqual(model.transcriptCopyStatus, "Copied 4 lines as Markdown")
        try FileManager.default.removeItem(at: directory.appendingPathComponent("Episode.vtt"))
        model.reloadTranscriptForCurrentTrack()
        XCTAssertFalse(model.hasTranscriptForCurrentTrack)
        XCTAssertNil(model.transcriptCopyStatus)
    }

    func testClearTranscriptCopyStatusRemovesTheMessage() {
        XCTAssertTrue(model.copyTranscript(to: pasteboard))
        XCTAssertNotNil(model.transcriptCopyStatus)
        model.clearTranscriptCopyStatus()
        XCTAssertNil(model.transcriptCopyStatus)
    }

    func testTranscriptPanelBuildsWithCopyMenuAndStatus() {
        model.isTranscriptPanelPresented = true
        XCTAssertTrue(model.seek(to: 2))
        XCTAssertTrue(model.copyTranscript(to: pasteboard))
        assertBuilds(TranscriptView(model: model))
        assertBuilds(LiveTranscriptCaption(model: model))
        model.transcriptSearchText = "sleep"
        assertBuilds(TranscriptView(model: model))
    }

    private func assertBuilds<V: View>(_ view: V, file: StaticString = #filePath, line: UInt = #line) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1200, height: 700)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1200, file: file, line: line)
    }
}
