import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTranscriptBookmarkTests: XCTestCase {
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
    """

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-bookmark-\(UUID().uuidString)", isDirectory: true)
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

    func testBookmarkingATranscriptLineCreatesABookmarkTitledWithTheLineAtItsStart() {
        let line = model.currentTrackTranscriptCues[1]
        let bookmark = model.bookmarkTranscriptCue(line)
        XCTAssertEqual(bookmark?.time, 6)
        XCTAssertEqual(bookmark?.title, "Today we talk about sleep")
        XCTAssertEqual(bookmark?.trackID, episode.id)
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertTrue(model.hasBookmark(forTranscriptCue: line))
        XCTAssertEqual(model.bookmarkedTranscriptCueIDs, [1])
    }

    func testBookmarkingTheSameLineTwiceKeepsASingleBookmark() {
        let line = model.currentTrackTranscriptCues[0]
        let first = model.bookmarkTranscriptCue(line)
        let second = model.bookmarkTranscriptCue(line)
        XCTAssertEqual(first?.id, second?.id)
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
    }

    func testTogglingABookmarkedLineRemovesItsBookmark() {
        let line = model.currentTrackTranscriptCues[2]
        XCTAssertEqual(model.transcriptCueBookmarkActionTitle(for: line), "Bookmark This Line")
        XCTAssertTrue(model.toggleBookmark(forTranscriptCue: line))
        XCTAssertEqual(model.transcriptCueBookmarkActionTitle(for: line), "Remove Bookmark from This Line")
        XCTAssertTrue(model.toggleBookmark(forTranscriptCue: line))
        XCTAssertFalse(model.hasBookmark(forTranscriptCue: line))
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
        XCTAssertTrue(model.bookmarkedTranscriptCueIDs.isEmpty)
    }

    func testRemovingTheBookmarkFromTheBookmarksPanelClearsTheTranscriptBadge() {
        let line = model.currentTrackTranscriptCues[1]
        let bookmark = model.bookmarkTranscriptCue(line)
        XCTAssertNotNil(bookmark)
        XCTAssertTrue(model.removeBookmark(id: bookmark!.id))
        XCTAssertFalse(model.bookmarkedTranscriptCueIDs.contains(line.id))
    }

    func testLineFromAnotherTranscriptCannotBeBookmarked() {
        let foreign = TranscriptCue(id: 42, startTime: 6, endTime: 7, text: "Foreign")
        XCTAssertNil(model.bookmarkTranscriptCue(foreign))
        XCTAssertFalse(model.toggleBookmark(forTranscriptCue: foreign))
        XCTAssertFalse(model.hasBookmark(forTranscriptCue: foreign))
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
    }

    func testCurrentLineBookmarkButtonFollowsTheSpokenLine() {
        XCTAssertTrue(model.seek(to: 0))
        XCTAssertFalse(model.canBookmarkCurrentTranscriptLine)
        XCTAssertFalse(model.toggleBookmarkForCurrentTranscriptLine())
        XCTAssertTrue(model.seek(to: 7))
        XCTAssertTrue(model.canBookmarkCurrentTranscriptLine)
        XCTAssertEqual(model.currentTranscriptLineBookmarkActionTitle, "Bookmark Current Line")
        XCTAssertTrue(model.toggleBookmarkForCurrentTranscriptLine())
        XCTAssertEqual(model.currentTrackBookmarks.map(\.time), [6])
        XCTAssertEqual(model.currentTranscriptLineBookmarkActionTitle, "Remove Bookmark from Current Line")
        XCTAssertTrue(model.toggleBookmarkForCurrentTranscriptLine())
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
    }

    func testTranscriptBookmarksStayWithTheirOwnTrack() {
        let line = model.currentTrackTranscriptCues[1]
        XCTAssertNotNil(model.bookmarkTranscriptCue(line))
        model.selectQueueTrack(id: other.id)
        XCTAssertTrue(model.bookmarkedTranscriptCueIDs.isEmpty)
        XCTAssertFalse(model.hasBookmark(forTranscriptCue: model.currentTrackTranscriptCues[1]))
        model.selectQueueTrack(id: episode.id)
        XCTAssertEqual(model.bookmarkedTranscriptCueIDs, [1])
    }

    func testBookmarkAddedAtTheCurrentTimeOnALineStartMarksThatLine() {
        XCTAssertTrue(model.seek(to: 12))
        XCTAssertNotNil(model.addBookmarkAtCurrentTime())
        XCTAssertEqual(model.bookmarkedTranscriptCueIDs, [2])
    }

    func testTranscriptViewBuildsWithBookmarkedLines() {
        XCTAssertNotNil(model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[0]))
        let view = TranscriptView(model: model)
        XCTAssertFalse(String(describing: type(of: view.body)).isEmpty)
    }
}
