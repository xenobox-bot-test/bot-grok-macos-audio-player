import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTranscriptChapterHeaderTests: XCTestCase {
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
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-chapter-headers-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Episode.vtt"))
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

    @discardableResult
    private func addChapter(_ title: String, at time: TimeInterval) throws -> Chapter {
        XCTAssertTrue(model.seek(to: time))
        return try XCTUnwrap(model.addChapterAtCurrentTime(title: title))
    }

    private func headerTitlesBeforeEachVisibleLine() -> [[String]] {
        model.visibleTranscriptCues.map { model.transcriptChapterHeaders(before: $0).map(\.title) }
    }

    func testChapterHeadersAppearAboveTheTranscriptLinesWhereEachChapterStarts() throws {
        try addChapter("Intro", at: 0)
        try addChapter("Sleep Science", at: 9)
        XCTAssertTrue(model.showsTranscriptChapterHeaders)
        XCTAssertTrue(model.canToggleTranscriptChapterHeaders)
        XCTAssertEqual(headerTitlesBeforeEachVisibleLine(), [["Intro"], [], ["Sleep Science"], []])
        XCTAssertTrue(model.trailingTranscriptChapterHeaders.isEmpty)
        XCTAssertEqual(model.transcriptChapterTitle(for: model.currentTrackTranscriptCues[1]), "Intro")
        XCTAssertEqual(model.transcriptChapterTitle(for: model.currentTrackTranscriptCues[3]), "Sleep Science")
    }

    func testTogglingChapterHeadersHidesAndShowsThemInTheTranscript() throws {
        try addChapter("Intro", at: 0)
        XCTAssertEqual(model.transcriptChapterHeadersButtonTitle, "Hide Chapter Headers")
        model.toggleTranscriptChapterHeaders()
        XCTAssertFalse(model.showsTranscriptChapterHeaders)
        XCTAssertEqual(model.transcriptChapterHeadersButtonTitle, "Show Chapter Headers")
        XCTAssertEqual(model.transcriptChapterHeaderLayout, .empty)
        XCTAssertEqual(headerTitlesBeforeEachVisibleLine(), [[], [], [], []])
        model.toggleTranscriptChapterHeaders()
        XCTAssertEqual(headerTitlesBeforeEachVisibleLine(), [["Intro"], [], [], []])
    }

    func testChapterHeaderToggleIsUnavailableWithoutChaptersOrWithoutATranscript() throws {
        XCTAssertFalse(model.canToggleTranscriptChapterHeaders)
        try addChapter("Intro", at: 0)
        XCTAssertTrue(model.canToggleTranscriptChapterHeaders)
        model.selectQueueTrack(id: other.id)
        XCTAssertFalse(model.hasTranscriptForCurrentTrack)
        XCTAssertFalse(model.canToggleTranscriptChapterHeaders)
        XCTAssertEqual(model.transcriptChapterHeaderLayout, .empty)
    }

    func testClickingAChapterHeaderJumpsPlaybackToTheChapterStart() throws {
        try addChapter("Intro", at: 0)
        let sleep = try addChapter("Sleep Science", at: 9)
        XCTAssertTrue(model.seek(to: 19))
        let header = try XCTUnwrap(model.transcriptChapterHeaders(before: model.currentTrackTranscriptCues[2]).first)
        XCTAssertEqual(header.chapterID, sleep.id)
        XCTAssertEqual(model.transcriptChapterHeaderHelp(header), "Jump to chapter Sleep Science at 0:09")
        XCTAssertTrue(model.seek(toTranscriptChapterHeader: header))
        XCTAssertEqual(model.currentTime, 9, accuracy: 0.01)
    }

    func testChapterHeaderOfAChapterThatIsNoLongerOnTheTrackDoesNotSeek() throws {
        let intro = try addChapter("Intro", at: 0)
        let header = TranscriptChapterHeader(chapter: intro)
        XCTAssertTrue(model.seek(to: 15))
        XCTAssertTrue(model.removeUserChapter(id: intro.id))
        XCTAssertFalse(model.seek(toTranscriptChapterHeader: header))
        XCTAssertEqual(model.currentTime, 15, accuracy: 0.01)
    }

    func testCurrentChapterHeaderFollowsThePlayhead() throws {
        try addChapter("Intro", at: 0)
        try addChapter("Sleep Science", at: 9)
        let introHeader = try XCTUnwrap(model.transcriptChapterHeaders(before: model.currentTrackTranscriptCues[0]).first)
        let sleepHeader = try XCTUnwrap(model.transcriptChapterHeaders(before: model.currentTrackTranscriptCues[2]).first)
        XCTAssertTrue(model.seek(to: 2))
        XCTAssertTrue(model.isCurrentTranscriptChapterHeader(introHeader))
        XCTAssertFalse(model.isCurrentTranscriptChapterHeader(sleepHeader))
        XCTAssertTrue(model.seek(to: 13))
        XCTAssertFalse(model.isCurrentTranscriptChapterHeader(introHeader))
        XCTAssertTrue(model.isCurrentTranscriptChapterHeader(sleepHeader))
    }

    func testBookmarkedLinesOnlyKeepsChapterHeadersForTheChaptersThoseLinesBelongTo() throws {
        try addChapter("Intro", at: 0)
        try addChapter("Sleep Science", at: 9)
        XCTAssertNotNil(model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[3]))
        model.toggleBookmarkedTranscriptLinesOnly()
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [3])
        XCTAssertEqual(headerTitlesBeforeEachVisibleLine(), [["Intro", "Sleep Science"]])
    }

    func testChapterStartingAfterTheLastLineShowsBelowTheTranscript() throws {
        try addChapter("Outro", at: 25)
        XCTAssertEqual(headerTitlesBeforeEachVisibleLine(), [[], [], [], []])
        XCTAssertEqual(model.trailingTranscriptChapterHeaders.map(\.title), ["Outro"])
        model.transcriptSearchText = "nothing matches this"
        XCTAssertTrue(model.visibleTranscriptCues.isEmpty)
        XCTAssertTrue(model.trailingTranscriptChapterHeaders.isEmpty)
    }

    func testTranscriptChapterHeaderViewsBuildForTheCurrentTrack() throws {
        try addChapter("Intro", at: 0)
        let host = NSHostingView(rootView: TranscriptView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 400)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.transcriptChapterHeaderLayout.headerCount, 1)
    }

    func testSearchThatHidesTheLastLineDoesNotShowTrailingChapterHeadersBelowTheResults() throws {
        try addChapter("Intro", at: 0)
        try addChapter("Outro", at: 25)
        model.transcriptSearchText = "Welcome"
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [0])
        XCTAssertEqual(headerTitlesBeforeEachVisibleLine(), [["Intro"]])
        XCTAssertTrue(model.trailingTranscriptChapterHeaders.isEmpty)
    }

    func testBookmarkedLinesOnlyThatHidesTheLastLineDoesNotShowTrailingChapterHeaders() throws {
        try addChapter("Outro", at: 25)
        XCTAssertNotNil(model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[1]))
        model.toggleBookmarkedTranscriptLinesOnly()
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [1])
        XCTAssertTrue(model.trailingTranscriptChapterHeaders.isEmpty)
        model.showAllTranscriptLines()
        XCTAssertEqual(model.trailingTranscriptChapterHeaders.map(\.title), ["Outro"])
    }

    func testFilterThatKeepsTheLastLineStillShowsTrailingChapterHeadersBelowIt() throws {
        try addChapter("Outro", at: 25)
        model.transcriptSearchText = "Thanks"
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [3])
        XCTAssertEqual(model.trailingTranscriptChapterHeaders.map(\.title), ["Outro"])
    }
}
