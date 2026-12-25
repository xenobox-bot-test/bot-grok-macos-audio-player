import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelBookmarkTranscriptRevealTests: XCTestCase {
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
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("bookmark-transcript-reveal-\(UUID().uuidString)", isDirectory: true)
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

    func testBookmarkMadeFromATranscriptLineCanBeShownInTheTranscript() {
        let bookmark = model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[2])
        XCTAssertNotNil(bookmark)
        XCTAssertTrue(model.canShowBookmarkInTranscript(bookmark!))
        XCTAssertEqual(model.transcriptCue(forBookmark: bookmark!)?.id, 2)
    }

    func testManualBookmarkInsideALineMapsToThatLine() {
        let bookmark = model.addBookmark(forTrackID: episode.id, at: 7.5, title: "Middle")
        XCTAssertEqual(model.transcriptCue(forBookmark: bookmark!)?.id, 1)
    }

    func testBookmarkInAGapBetweenLinesCannotBeShownInTheTranscript() {
        let bookmark = model.addBookmark(forTrackID: episode.id, at: 10, title: "Gap")
        XCTAssertFalse(model.canShowBookmarkInTranscript(bookmark!))
        XCTAssertFalse(model.showBookmarkInTranscript(bookmark!))
        XCTAssertFalse(model.isTranscriptPanelPresented)
        XCTAssertNil(model.revealedTranscriptCueID)
    }

    func testShowingABookmarkOpensTheTranscriptAndHighlightsItsLineWithoutSeeking() {
        let bookmark = model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[3])!
        let timeBefore = model.currentTime
        XCTAssertTrue(model.showBookmarkInTranscript(bookmark))
        XCTAssertTrue(model.isTranscriptPanelPresented)
        XCTAssertEqual(model.revealedTranscriptCueID, 3)
        XCTAssertEqual(model.currentTime, timeBefore)
    }

    func testShowingABookmarkClearsASearchThatWouldHideItsLine() {
        let bookmark = model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[0])!
        model.transcriptSearchText = "sleep"
        XCTAssertTrue(model.showBookmarkInTranscript(bookmark))
        XCTAssertEqual(model.transcriptSearchText, "")
        XCTAssertEqual(model.revealedTranscriptCueID, 0)
    }

    func testShowingABookmarkKeepsASearchThatStillShowsItsLine() {
        let bookmark = model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[1])!
        model.transcriptSearchText = "sleep"
        XCTAssertTrue(model.showBookmarkInTranscript(bookmark))
        XCTAssertEqual(model.transcriptSearchText, "sleep")
        XCTAssertEqual(model.revealedTranscriptCueID, 1)
    }

    func testShowingAnUnbookmarkedLineTurnsOffTheBookmarkedLinesOnlyFilter() {
        _ = model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[1])
        let manual = model.addBookmark(forTrackID: episode.id, at: 13, title: "Manual")!
        model.showsBookmarkedTranscriptLinesOnly = true
        XCTAssertTrue(model.showBookmarkInTranscript(manual))
        XCTAssertFalse(model.showsBookmarkedTranscriptLinesOnly)
        XCTAssertEqual(model.revealedTranscriptCueID, 2)
    }

    func testShowingABookmarkedLineKeepsTheBookmarkedLinesOnlyFilter() {
        let bookmark = model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[1])!
        model.showsBookmarkedTranscriptLinesOnly = true
        XCTAssertTrue(model.showBookmarkInTranscript(bookmark))
        XCTAssertTrue(model.showsBookmarkedTranscriptLinesOnly)
        XCTAssertEqual(model.revealedTranscriptCueID, 1)
    }

    func testBookmarkOfAnotherTrackCannotBeShownInTheCurrentTranscript() {
        let foreign = model.addBookmark(forTrackID: other.id, at: 6, title: "Other track")!
        XCTAssertFalse(model.canShowBookmarkInTranscript(foreign))
        XCTAssertFalse(model.showBookmarkInTranscript(foreign))
    }

    func testRevealedLineIsForgottenAfterSwitchingTracks() {
        let bookmark = model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[1])!
        XCTAssertTrue(model.showBookmarkInTranscript(bookmark))
        model.selectQueueTrack(id: other.id)
        XCTAssertNil(model.revealedTranscriptCueID)
    }

    func testRevealedLineIsHiddenWhileALaterSearchFiltersItOut() {
        let bookmark = model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[0])!
        XCTAssertTrue(model.showBookmarkInTranscript(bookmark))
        model.transcriptSearchText = "sleep"
        XCTAssertNil(model.revealedTranscriptCueID)
    }

    func testShowingTheSameBookmarkAgainIssuesANewScrollRequest() {
        let bookmark = model.bookmarkTranscriptCue(model.currentTrackTranscriptCues[1])!
        XCTAssertTrue(model.showBookmarkInTranscript(bookmark))
        let first = model.transcriptRevealRequest
        XCTAssertTrue(model.showBookmarkInTranscript(bookmark))
        XCTAssertEqual(model.transcriptRevealRequest, first + 1)
    }

    func testTrackWithoutATranscriptOffersNoShowInTranscriptAction() {
        model.selectQueueTrack(id: other.id)
        let bookmark = model.addBookmark(forTrackID: other.id, at: 6, title: "No transcript")!
        XCTAssertFalse(model.canShowBookmarkInTranscript(bookmark))
    }
}
