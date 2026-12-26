import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerClipShareTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var other: AudioTrack!
    private var model: PlayerViewModel!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode 12", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        other = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Other", duration: 300, kind: .podcast)
        let chapters = [
            Chapter(trackID: track.id, title: "Intro", startTime: 0),
            Chapter(trackID: track.id, title: "Interview", startTime: 60),
            Chapter(trackID: track.id, title: "Outro", startTime: 180)
        ]
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, other], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track, other], controller: controller, chapters: chapters)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("mini-player-clip-share-tests"))
        pasteboard.clearContents()
    }

    private func play(at time: TimeInterval) {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: time))
    }

    func testClipButtonStartsIdleBeforeATrackPlays() {
        XCTAssertEqual(model.miniPlayerClipShareBadgeText, "Clip")
        XCTAssertFalse(model.miniPlayerClipShareIsHighlighted)
        XCTAssertNil(model.miniPlayerClipShareStatusText)
        XCTAssertNil(model.miniPlayerClipShareTimestampCitation)
        XCTAssertFalse(model.copyMiniPlayerTimestampCitation(to: pasteboard))
        XCTAssertEqual(model.miniPlayerClipShareStatusText, "Play a track to copy a timestamp or save a clip")
    }

    func testCopyingTheTimestampWritesTheShowEpisodeTimeAndChapter() {
        play(at: 83)
        XCTAssertEqual(model.miniPlayerClipShareTimestampCitation, "Daily Show — Episode 12 @ 1:23 (Interview)")
        XCTAssertTrue(model.copyMiniPlayerTimestampCitation(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "Daily Show — Episode 12 @ 1:23 (Interview)")
        XCTAssertEqual(model.miniPlayerClipShareStatusText, "Copied Daily Show — Episode 12 @ 1:23 (Interview)")
    }

    func testMarkdownStyleChangesTheCopiedTimestamp() {
        play(at: 83)
        XCTAssertTrue(model.selectMiniPlayerClipShareStyle(.markdown))
        XCTAssertTrue(model.copyMiniPlayerTimestampCitation(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "**Daily Show — Episode 12** @ `1:23` (Interview)")
        XCTAssertEqual(model.miniPlayerClipShareStatusText, "Copied **Daily Show — Episode 12** @ `1:23` (Interview) as Markdown")
        XCTAssertFalse(model.selectMiniPlayerClipShareStyle(.markdown))
    }

    func testLastThirtySecondsIsTheDefaultWindowAndFollowsPlayback() {
        play(at: 100)
        XCTAssertEqual(model.miniPlayerClipWindow, .last30Seconds)
        XCTAssertEqual(model.miniPlayerClipShareRange, MiniPlayerClipRange(start: 70, end: 100))
        XCTAssertEqual(model.miniPlayerClipSharePreviewText, "1:10–1:40, 30 sec")
        XCTAssertEqual(model.miniPlayerClipShareBadgeText, "1:10–1:40")
        XCTAssertTrue(model.seek(to: 130))
        XCTAssertEqual(model.miniPlayerClipShareRange, MiniPlayerClipRange(start: 100, end: 130))
    }

    func testAroundNowWindowCoversFifteenSecondsOnEachSide() {
        play(at: 100)
        XCTAssertTrue(model.selectMiniPlayerClipWindow(.around15Seconds))
        XCTAssertEqual(model.miniPlayerClipShareRange, MiniPlayerClipRange(start: 85, end: 115))
        XCTAssertEqual(model.miniPlayerClipShareClipCitation, "Daily Show — Episode 12 1:25–1:55")
        XCTAssertTrue(model.copyMiniPlayerClipCitation(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "Daily Show — Episode 12 1:25–1:55")
        XCTAssertEqual(model.miniPlayerClipShareStatusText, "Copied clip Daily Show — Episode 12 1:25–1:55")
    }

    func testLoopWindowExplainsWhenNoLoopIsSetAndUsesTheLoopOnceItIs() {
        play(at: 30)
        XCTAssertTrue(model.selectMiniPlayerClipWindow(.segmentLoop))
        XCTAssertNil(model.miniPlayerClipShareRange)
        XCTAssertEqual(model.miniPlayerClipSharePreviewText, "Set A and B in the A-B loop to use that range")
        XCTAssertFalse(model.copyMiniPlayerClipCitation(to: pasteboard))
        XCTAssertTrue(model.markMiniPlayerSegmentLoopStart())
        XCTAssertTrue(model.seek(to: 75))
        XCTAssertTrue(model.markMiniPlayerSegmentLoopEnd())
        XCTAssertEqual(model.miniPlayerClipShareRange, MiniPlayerClipRange(start: 30, end: 75))
        XCTAssertNil(model.miniPlayerClipShareStatusText)
    }

    func testChapterWindowUsesTheCurrentChapter() {
        play(at: 90)
        XCTAssertTrue(model.selectMiniPlayerClipWindow(.currentChapter))
        XCTAssertEqual(model.miniPlayerClipShareRange, MiniPlayerClipRange(start: 60, end: 180, label: "Interview"))
        XCTAssertEqual(model.miniPlayerClipSharePreviewText, "1:00–3:00, 2 min")
    }

    func testSavingTheChapterWindowStoresAClipNamedAfterTheChapter() {
        play(at: 90)
        XCTAssertTrue(model.selectMiniPlayerClipWindow(.currentChapter))
        let saved = model.saveMiniPlayerClip()
        XCTAssertNotNil(saved)
        XCTAssertEqual(model.currentTrackAudioClips.count, 1)
        XCTAssertEqual(model.currentTrackAudioClips.first?.title, "Interview 1:00–3:00")
        XCTAssertEqual(model.currentTrackAudioClips.first?.start ?? -1, 60, accuracy: 0.001)
        XCTAssertEqual(model.currentTrackAudioClips.first?.end ?? -1, 180, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerClipShareStatusText, "Saved clip Interview, 1:00–3:00")
        XCTAssertNil(model.saveMiniPlayerClip())
        XCTAssertEqual(model.miniPlayerClipShareStatusText, "This track already has a clip for that range named Interview 1:00–3:00")
        XCTAssertEqual(model.currentTrackAudioClips.count, 1)
    }

    func testPreviewJumpsToTheClipStartAndPlays() {
        play(at: 100)
        model.togglePlayPause()
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.previewMiniPlayerClipFromStart())
        XCTAssertEqual(model.currentTime, 70, accuracy: 0.001)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.miniPlayerClipShareStatusText, "Previewing the clip from 1:10")
    }

    func testStatusStaysWhilePlayingButClearsAfterSwitchingTracks() {
        play(at: 83)
        XCTAssertTrue(model.copyMiniPlayerTimestampCitation(to: pasteboard))
        XCTAssertTrue(model.seek(to: 120))
        XCTAssertNotNil(model.miniPlayerClipShareStatusText)
        model.dismissMiniPlayerClipShareStatus()
        XCTAssertNil(model.miniPlayerClipShareStatusText)
        XCTAssertTrue(model.copyMiniPlayerTimestampCitation(to: pasteboard))
        XCTAssertTrue(model.playFromLibrary(trackID: other.id))
        XCTAssertNil(model.miniPlayerClipShareStatusText)
    }

    func testSavedClipRowJumpsBackToTheClipStart() {
        play(at: 100)
        guard let saved = model.saveMiniPlayerClip() else {
            XCTFail("clip was not saved")
            return
        }
        XCTAssertTrue(model.seek(to: 200))
        XCTAssertTrue(model.jumpToMiniPlayerSavedClip(saved))
        XCTAssertEqual(model.currentTime, 70, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerClipShareSavedClipText(model.currentTrackAudioClips[0]), "Clip 1:10 to 1:40, 1:10–1:40")
    }
}
