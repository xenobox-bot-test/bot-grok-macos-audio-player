import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTranscriptTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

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
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-vm-\(UUID().uuidString)", isDirectory: true)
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

    func testSidecarTranscriptLoadsForThePlayingEpisode() {
        XCTAssertTrue(model.hasTranscriptForCurrentTrack)
        XCTAssertEqual(model.currentTrackTranscriptCues.map(\.text), [
            "Welcome back to the show",
            "Today we talk about sleep",
            "Sleep helps memory",
            "Thanks for listening"
        ])
        XCTAssertEqual(model.transcriptSourceText, "Episode.vtt, 4 lines")
        XCTAssertNil(model.transcriptPanelStatusText)
    }

    func testTrackWithoutSidecarExplainsWhereToPutTheTranscript() {
        model.selectQueueTrack(id: plain.id)
        XCTAssertFalse(model.hasTranscriptForCurrentTrack)
        XCTAssertEqual(
            model.transcriptPanelStatusText,
            "No transcript found. Put Plain.srt or Plain.vtt next to the audio file, then reload"
        )
        XCTAssertNil(model.liveTranscriptCaptionText)
    }

    func testLiveCaptionFollowsTheSpokenLineAndHidesInGaps() {
        XCTAssertTrue(model.seek(to: 2))
        XCTAssertEqual(model.liveTranscriptCaptionText, "Welcome back to the show")
        XCTAssertTrue(model.seek(to: 5))
        XCTAssertNil(model.liveTranscriptCaptionText)
        XCTAssertTrue(model.seek(to: 13))
        XCTAssertEqual(model.liveTranscriptCaptionText, "Sleep helps memory")
        XCTAssertEqual(model.followedTranscriptCueID, 2)
    }

    func testTappingATranscriptLineSeeksToItsStartAndCanReturn() {
        XCTAssertTrue(model.seek(to: 2))
        let line = model.currentTrackTranscriptCues[2]
        XCTAssertTrue(model.seek(toTranscriptCue: line))
        XCTAssertEqual(model.currentTime, 12)
        XCTAssertNotNil(model.returnToPreviousSeekPositionTitle)
        model.returnToPreviousSeekPosition()
        XCTAssertEqual(model.currentTime, 2)
    }

    func testSeekingToALineFromAnotherTrackIsRejected() {
        let foreign = TranscriptCue(id: 99, startTime: 50, endTime: 51, text: "Foreign")
        XCTAssertFalse(model.seek(toTranscriptCue: foreign))
    }

    func testNextAndPreviousLineButtonsMoveBetweenLines() {
        XCTAssertTrue(model.seek(to: 0))
        XCTAssertFalse(model.canJumpToPreviousTranscriptCue)
        XCTAssertTrue(model.jumpToNextTranscriptCue())
        XCTAssertEqual(model.currentTime, 1)
        XCTAssertTrue(model.jumpToNextTranscriptCue())
        XCTAssertEqual(model.currentTime, 6)
        XCTAssertTrue(model.seek(to: 8.5))
        XCTAssertTrue(model.jumpToPreviousTranscriptCue())
        XCTAssertEqual(model.currentTime, 6)
        XCTAssertTrue(model.jumpToPreviousTranscriptCue())
        XCTAssertEqual(model.currentTime, 1)
        XCTAssertFalse(model.jumpToPreviousTranscriptCue())
        XCTAssertTrue(model.seek(to: 21))
        XCTAssertFalse(model.canJumpToNextTranscriptCue)
    }

    func testSearchFiltersLinesAndCountsMatches() {
        model.transcriptSearchText = "SLEEP"
        XCTAssertTrue(model.isTranscriptSearchActive)
        XCTAssertEqual(model.visibleTranscriptCues.map(\.id), [1, 2])
        XCTAssertEqual(model.transcriptSearchSummaryText, "2 matching lines")
        model.transcriptSearchText = "dinosaur"
        XCTAssertTrue(model.visibleTranscriptCues.isEmpty)
        XCTAssertEqual(model.transcriptSearchSummaryText, "No lines match")
        model.clearTranscriptSearch()
        XCTAssertEqual(model.visibleTranscriptCues.count, 4)
        XCTAssertNil(model.transcriptSearchSummaryText)
    }

    func testSteppingThroughMatchesSeeksAndWrapsAround() {
        XCTAssertTrue(model.seek(to: 0))
        XCTAssertFalse(model.canStepThroughTranscriptMatches)
        model.transcriptSearchText = "sleep"
        XCTAssertTrue(model.canStepThroughTranscriptMatches)
        XCTAssertTrue(model.jumpToNextTranscriptMatch())
        XCTAssertEqual(model.currentTime, 6)
        XCTAssertEqual(model.transcriptSearchSummaryText, "Match 1 of 2")
        XCTAssertEqual(model.focusedTranscriptMatchCueID, 1)
        XCTAssertTrue(model.jumpToNextTranscriptMatch())
        XCTAssertEqual(model.currentTime, 12)
        XCTAssertEqual(model.transcriptSearchSummaryText, "Match 2 of 2")
        XCTAssertTrue(model.jumpToNextTranscriptMatch())
        XCTAssertEqual(model.currentTime, 6)
        XCTAssertTrue(model.jumpToPreviousTranscriptMatch())
        XCTAssertEqual(model.currentTime, 12)
    }

    func testReloadPicksUpATranscriptAddedAfterTheFirstLookup() throws {
        model.selectQueueTrack(id: plain.id)
        XCTAssertFalse(model.hasTranscriptForCurrentTrack)
        try Data("1\n00:00:02,000 --> 00:00:03,000\nAdded later\n".utf8)
            .write(to: directory.appendingPathComponent("Plain.srt"))
        XCTAssertFalse(model.hasTranscriptForCurrentTrack)
        XCTAssertEqual(model.reloadTranscriptForCurrentTrack().status, .loaded)
        XCTAssertEqual(model.currentTrackTranscriptCues.map(\.text), ["Added later"])
        XCTAssertEqual(model.transcriptSourceText, "Plain.srt, 1 line")
    }

    func testUnreadableTranscriptFileIsReported() throws {
        model.selectQueueTrack(id: plain.id)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Plain.srt"), withIntermediateDirectories: true)
        model.reloadTranscriptForCurrentTrack()
        XCTAssertEqual(model.currentTrackTranscript.status, .unreadable)
        XCTAssertEqual(model.transcriptPanelStatusText, "Could not read Plain.srt")
    }

    func testEmptyTranscriptFileIsReported() throws {
        model.selectQueueTrack(id: plain.id)
        try Data("WEBVTT\n".utf8).write(to: directory.appendingPathComponent("Plain.vtt"))
        model.reloadTranscriptForCurrentTrack()
        XCTAssertEqual(model.transcriptPanelStatusText, "Plain.vtt has no timed lines")
    }

    func testTranscriptPanelToggleShowsAndHidesThePanel() {
        XCTAssertFalse(model.isTranscriptPanelPresented)
        model.toggleTranscriptPanel()
        XCTAssertTrue(model.isTranscriptPanelPresented)
        model.toggleTranscriptPanel()
        XCTAssertFalse(model.isTranscriptPanelPresented)
    }

    func testTranscriptViewsBuildWithLoadedMissingAndSearchedTranscripts() {
        model.isTranscriptPanelPresented = true
        assertBuilds(AudioPlayerRootView(model: model))
        assertBuilds(TranscriptView(model: model))
        assertBuilds(PlayerControlBar(model: model))
        model.transcriptSearchText = "sleep"
        model.jumpToNextTranscriptMatch()
        assertBuilds(TranscriptView(model: model))
        model.selectQueueTrack(id: plain.id)
        assertBuilds(TranscriptView(model: model))
        assertBuilds(LiveTranscriptCaption(model: model))
    }

    private func assertBuilds<V: View>(_ view: V, file: StaticString = #filePath, line: UInt = #line) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1200, height: 700)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1200, file: file, line: line)
    }
}
