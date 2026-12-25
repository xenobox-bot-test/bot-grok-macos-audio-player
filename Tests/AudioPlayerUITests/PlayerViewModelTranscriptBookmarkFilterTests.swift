import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTranscriptBookmarkFilterTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var other: AudioTrack!
    private var model: PlayerViewModel!

    private let vtt = """
    WEBVTT

    00:00:01.000 --> 00:00:04.000
    Welcome back to the show

    00:00:06.000 --> 00:00:09.000
    Today we talk about sleep

    00:00:12.000 --> 00:00:15.000
    Sleep helps memory

    00:00:18.000 --> 00:00:21.000
    Thanks for listening
    """

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-bookmark-filter-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Episode.vtt"))
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Other.vtt"))
        episode = AudioTrack(url: directory.appendingPathComponent("Episode.mp3"), title: "Episode", duration: 300, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("Other.mp3"), title: "Other", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, other], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        model = PlayerViewModel(library: [episode, other], controller: controller)
        model.selectQueueTrack(id: episode.id)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func bookmarkLines(_ ids: [Int]) {
        for id in ids {
            XCTAssertNotNil(model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[id]))
        }
    }

    func testBookmarkedLinesOnlyShowsOnlyTheLinesTheListenerBookmarked() {
        bookmarkLines([1, 3])
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [0, 1, 2, 3])
        model.toggleBookmarkedTranscriptLinesOnly()
        XCTAssertTrue(model.showsBookmarkedTranscriptLinesOnly)
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [1, 3])
        XCTAssertEqual(model.transcriptSearchSummaryText, "2 bookmarked lines")
        XCTAssertEqual(model.bookmarkedTranscriptLinesOnlyButtonTitle, "Show All Transcript Lines")
        model.toggleBookmarkedTranscriptLinesOnly()
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [0, 1, 2, 3])
        XCTAssertNil(model.transcriptSearchSummaryText)
        XCTAssertEqual(model.bookmarkedTranscriptLinesOnlyButtonTitle, "Show Bookmarked Lines Only")
    }

    func testBookmarkedLinesOnlyCombinesWithTranscriptSearch() {
        bookmarkLines([1, 2, 3])
        model.showsBookmarkedTranscriptLinesOnly = true
        model.transcriptSearchText = "sleep"
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [1, 2])
        XCTAssertEqual(model.transcriptSearchSummaryText, "2 matching bookmarked lines")
        model.transcriptSearchText = "welcome"
        XCTAssertTrue(model.visibleTranscriptCues.isEmpty)
        XCTAssertEqual(model.transcriptSearchSummaryText, "No bookmarked lines match")
        XCTAssertEqual(model.transcriptNoVisibleLinesText, "No bookmarked lines match this search")
    }

    func testBookmarkedLinesOnlyWithoutBookmarksShowsGuidanceAndCanShowAllLines() {
        model.toggleBookmarkedTranscriptLinesOnly()
        XCTAssertTrue(model.visibleTranscriptCues.isEmpty)
        XCTAssertEqual(model.transcriptSearchSummaryText, "No bookmarked lines")
        XCTAssertEqual(model.transcriptNoVisibleLinesText, "No bookmarked lines yet. Bookmark a transcript line to see it here")
        XCTAssertFalse(model.canCopyVisibleTranscriptLines)
        model.showAllTranscriptLines()
        XCTAssertFalse(model.showsBookmarkedTranscriptLinesOnly)
        XCTAssertEqual(model.visibleTranscriptCues.count, 4)
        XCTAssertEqual(model.transcriptNoVisibleLinesText, "No lines match")
    }

    func testRemovingABookmarkWhileFilteredDropsThatLineFromTheList() {
        bookmarkLines([0, 2])
        model.showsBookmarkedTranscriptLinesOnly = true
        XCTAssertTrue(model.toggleBookmark(forTranscriptCue: model.currentTrackTranscriptCues[0]))
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [2])
        XCTAssertEqual(model.transcriptSearchSummaryText, "1 bookmarked line")
    }

    func testSteppingThroughBookmarkedLinesJumpsBetweenThem() {
        bookmarkLines([1, 3])
        model.showsBookmarkedTranscriptLinesOnly = true
        XCTAssertTrue(model.canStepThroughTranscriptMatches)
        XCTAssertTrue(model.jumpToNextTranscriptMatch())
        XCTAssertEqual(model.currentTime, 6, accuracy: 0.01)
        XCTAssertEqual(model.focusedTranscriptMatchCueID, 1)
        XCTAssertEqual(model.transcriptSearchSummaryText, "Match 1 of 2")
        XCTAssertTrue(model.jumpToNextTranscriptMatch())
        XCTAssertEqual(model.currentTime, 18, accuracy: 0.01)
        XCTAssertTrue(model.jumpToNextTranscriptMatch())
        XCTAssertEqual(model.currentTime, 6, accuracy: 0.01)
        XCTAssertTrue(model.jumpToPreviousTranscriptMatch())
        XCTAssertEqual(model.currentTime, 18, accuracy: 0.01)
    }

    func testCopyingVisibleLinesWhileFilteredCopiesOnlyBookmarkedLines() {
        bookmarkLines([2])
        model.showsBookmarkedTranscriptLinesOnly = true
        XCTAssertEqual(model.copyVisibleTranscriptLinesTitle, "Copy Bookmarked Lines")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("transcript-bookmark-filter-\(UUID().uuidString)"))
        XCTAssertTrue(model.copyVisibleTranscriptLines(to: pasteboard))
        let copied = pasteboard.string(forType: .string) ?? ""
        XCTAssertTrue(copied.contains("Sleep helps memory"))
        XCTAssertFalse(copied.contains("Welcome back to the show"))
        XCTAssertEqual(model.transcriptCopyStatus, "Copied 1 matching line")
        model.transcriptSearchText = "sleep"
        XCTAssertEqual(model.copyVisibleTranscriptLinesTitle, "Copy Matching Bookmarked Lines")
    }

    func testBookmarkedLinesFilterFollowsTheCurrentTrackBookmarks() {
        bookmarkLines([1])
        model.showsBookmarkedTranscriptLinesOnly = true
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [1])
        model.selectQueueTrack(id: other.id)
        XCTAssertTrue(model.showsBookmarkedTranscriptLinesOnly)
        XCTAssertTrue(model.visibleTranscriptCues.isEmpty)
        XCTAssertEqual(model.transcriptNoVisibleLinesText, "No bookmarked lines yet. Bookmark a transcript line to see it here")
        model.selectQueueTrack(id: episode.id)
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [1])
    }

    func testBookmarkedLinesFilterButtonNeedsATranscript() {
        XCTAssertTrue(model.canShowBookmarkedTranscriptLinesOnly)
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("Other.vtt"))
        model.selectQueueTrack(id: other.id)
        model.reloadTranscriptForCurrentTrack()
        XCTAssertFalse(model.canShowBookmarkedTranscriptLinesOnly)
        XCTAssertNil(model.transcriptSearchSummaryText)
    }

    func testTranscriptViewBuildsWithBookmarkedLinesOnlyFilter() {
        bookmarkLines([0, 3])
        model.showsBookmarkedTranscriptLinesOnly = true
        assertBuilds(TranscriptView(model: model))
        model.transcriptSearchText = "nothing here"
        assertBuilds(TranscriptView(model: model))
        model.toggleBookmarkedTranscriptLinesOnly()
        assertBuilds(TranscriptView(model: model))
    }

    private func assertBuilds<V: View>(_ view: V, file: StaticString = #filePath, line: UInt = #line) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1200, height: 700)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1200, file: file, line: line)
    }
}
