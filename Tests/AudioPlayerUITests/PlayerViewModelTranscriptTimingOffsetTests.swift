import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTranscriptTimingOffsetTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var sequel: AudioTrack!
    private var other: AudioTrack!
    private var plain: AudioTrack!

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
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-timing-vm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in ["Episode", "Sequel", "Other"] {
            try Data(vtt.utf8).write(to: directory.appendingPathComponent("\(name).vtt"))
        }
        episode = AudioTrack(url: directory.appendingPathComponent("Episode.mp3"), title: "Episode", album: "Daily Show", duration: 300, kind: .podcast)
        sequel = AudioTrack(url: directory.appendingPathComponent("Sequel.mp3"), title: "Sequel", album: "Daily Show", duration: 300, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("Other.mp3"), title: "Other", album: "Other Show", duration: 300, kind: .podcast)
        plain = AudioTrack(url: directory.appendingPathComponent("Plain.mp3"), title: "Plain", album: "Daily Show", duration: 300, kind: .podcast)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeModel(store: InMemoryTranscriptTimingOffsetStore? = nil) -> PlayerViewModel {
        let list = [episode!, sequel!, other!, plain!]
        let controller = PlaybackController(
            playlist: Playlist(tracks: list, currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: list, controller: controller, transcriptTimingOffsetStore: store)
        model.selectQueueTrack(id: episode.id)
        return model
    }

    func testDefaultsAreInSyncAndFollowTheFileTimes() {
        let model = makeModel()
        XCTAssertEqual(model.currentTranscriptTimingOffset, 0)
        XCTAssertEqual(model.transcriptTimingOffsetText, "In sync")
        XCTAssertTrue(model.canAdjustTranscriptTiming)
        XCTAssertFalse(model.canResetTranscriptTimingOffset)
        XCTAssertTrue(model.seek(to: 2))
        XCTAssertEqual(model.activeTranscriptCue?.text, "Welcome back to the show")
        XCTAssertEqual(model.transcriptDisplayTime(for: model.currentTrackTranscriptCues[1]), 6)
    }

    func testEarlierOffsetHighlightsTheLineBeforeItsFileTime() {
        let model = makeModel()
        XCTAssertTrue(model.seek(to: 5))
        XCTAssertNil(model.activeTranscriptCue)
        XCTAssertTrue(model.makeTranscriptEarlier())
        XCTAssertEqual(model.currentTranscriptTimingOffset, 0.5)
        XCTAssertTrue(model.makeTranscriptEarlier())
        XCTAssertEqual(model.currentTranscriptTimingOffset, 1)
        XCTAssertEqual(model.activeTranscriptCue?.text, "Today we talk about sleep")
        XCTAssertEqual(model.liveTranscriptCaptionText, "Today we talk about sleep")
        XCTAssertEqual(model.transcriptTimingOffsetText, "1.0 s earlier")
        XCTAssertEqual(model.transcriptTimingStatusText, "Transcript lines show 1.0 s earlier")
        XCTAssertEqual(model.transcriptDisplayTime(for: model.currentTrackTranscriptCues[1]), 5)
    }

    func testLaterOffsetKeepsTheEarlierLineHighlighted() {
        let model = makeModel()
        XCTAssertTrue(model.seek(to: 6.5))
        XCTAssertEqual(model.activeTranscriptCue?.text, "Today we talk about sleep")
        XCTAssertTrue(model.setTranscriptTimingOffset(-1))
        XCTAssertNil(model.activeTranscriptCue)
        XCTAssertEqual(model.followedTranscriptCueID, model.currentTrackTranscriptCues[0].id)
        XCTAssertEqual(model.transcriptTimingOffsetText, "1.0 s later")
    }

    func testTappingALineSeeksToWhereThatLinePlays() {
        let model = makeModel()
        XCTAssertTrue(model.setTranscriptTimingOffset(2))
        let line = model.currentTrackTranscriptCues[2]
        XCTAssertTrue(model.seek(toTranscriptCue: line))
        XCTAssertEqual(model.currentTime, 10)
        XCTAssertEqual(model.activeTranscriptCue?.id, line.id)
        XCTAssertTrue(model.setTranscriptTimingOffset(-3))
        XCTAssertTrue(model.seek(toTranscriptCue: line))
        XCTAssertEqual(model.currentTime, 15)
        XCTAssertEqual(model.activeTranscriptCue?.id, line.id)
    }

    func testNextAndPreviousLineButtonsRespectTheOffset() {
        let model = makeModel()
        XCTAssertTrue(model.setTranscriptTimingOffset(2))
        XCTAssertTrue(model.seek(to: 0))
        XCTAssertTrue(model.jumpToNextTranscriptCue())
        XCTAssertEqual(model.currentTime, 4)
        XCTAssertTrue(model.jumpToNextTranscriptCue())
        XCTAssertEqual(model.currentTime, 10)
        XCTAssertTrue(model.jumpToPreviousTranscriptCue())
        XCTAssertEqual(model.currentTime, 4)
        XCTAssertTrue(model.jumpToPreviousTranscriptCue())
        XCTAssertEqual(model.currentTime, 0)
    }

    func testSearchMatchJumpLandsOnTheShiftedLine() {
        let model = makeModel()
        XCTAssertTrue(model.setTranscriptTimingOffset(2))
        model.transcriptSearchText = "memory"
        XCTAssertTrue(model.jumpToNextTranscriptMatch())
        XCTAssertEqual(model.currentTime, 10)
        XCTAssertEqual(model.activeTranscriptCue?.text, "Sleep helps memory")
    }

    func testAligningALineWithPlaybackSetsTheOffset() {
        let model = makeModel()
        XCTAssertTrue(model.seek(to: 10))
        let line = model.currentTrackTranscriptCues[2]
        XCTAssertTrue(model.alignTranscriptCueWithPlayback(line))
        XCTAssertEqual(model.currentTranscriptTimingOffset, 2)
        XCTAssertEqual(model.activeTranscriptCue?.id, line.id)
        XCTAssertEqual(model.transcriptTimingStatusText, "Synced this line to 0:10, 2.0 s earlier")
        XCTAssertFalse(model.alignTranscriptCueWithPlayback(line))
        XCTAssertEqual(model.transcriptTimingStatusText, "This line already matches the playback position")
        XCTAssertFalse(model.alignTranscriptCueWithPlayback(TranscriptCue(id: 50, startTime: 1, endTime: 2, text: "Foreign")))
    }

    func testStepChoiceChangesHowFarButtonsMove() {
        let model = makeModel()
        XCTAssertTrue(model.setTranscriptTimingStep(2))
        XCTAssertFalse(model.setTranscriptTimingStep(2))
        XCTAssertFalse(model.setTranscriptTimingStep(0.3))
        XCTAssertEqual(model.transcriptTimingErrorText, "Choose a step of 0.1, 0.25, 0.5, 1 or 2 seconds")
        XCTAssertTrue(model.makeTranscriptLater())
        XCTAssertEqual(model.currentTranscriptTimingOffset, -2)
        XCTAssertTrue(model.setTranscriptTimingStep(0.25))
        XCTAssertTrue(model.makeTranscriptEarlier())
        XCTAssertEqual(model.currentTranscriptTimingOffset, -1.75)
        XCTAssertNil(model.transcriptTimingErrorText)
    }

    func testOffsetIsLimitedToThirtySeconds() {
        let model = makeModel()
        XCTAssertTrue(model.setTranscriptTimingOffset(30))
        XCTAssertFalse(model.canMakeTranscriptEarlier)
        XCTAssertFalse(model.setTranscriptTimingOffset(31))
        XCTAssertEqual(model.transcriptTimingErrorText, "Choose a timing offset between -30 and 30 seconds")
        XCTAssertFalse(model.setTranscriptTimingOffset(.nan))
        XCTAssertEqual(model.transcriptTimingErrorText, "Enter a timing offset in seconds")
        XCTAssertEqual(model.currentTranscriptTimingOffset, 30)
    }

    func testOffsetsAreRememberedPerTrackAndPersisted() {
        let store = InMemoryTranscriptTimingOffsetStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.setTranscriptTimingOffset(1.5))
        XCTAssertEqual(store.saveCount, 1)
        model.selectQueueTrack(id: sequel.id)
        XCTAssertEqual(model.currentTranscriptTimingOffset, 0)
        XCTAssertTrue(model.setTranscriptTimingOffset(-1))
        model.selectQueueTrack(id: episode.id)
        XCTAssertEqual(model.currentTranscriptTimingOffset, 1.5)
        let reloaded = makeModel(store: store)
        XCTAssertEqual(reloaded.currentTranscriptTimingOffset, 1.5)
        XCTAssertEqual(reloaded.adjustedTranscriptTimingTrackCount, 2)
    }

    func testApplyingToTheShowCopiesTheOffsetToSiblingEpisodesOnly() {
        let store = InMemoryTranscriptTimingOffsetStore()
        let model = makeModel(store: store)
        XCTAssertEqual(model.currentShowTranscriptTrackCount, 3)
        XCTAssertTrue(model.canApplyTranscriptTimingOffsetToShow)
        XCTAssertEqual(model.applyTranscriptTimingOffsetToShowTitle, "Apply to 3 Tracks of This Show")
        XCTAssertTrue(model.setTranscriptTimingOffset(3))
        XCTAssertTrue(model.applyTranscriptTimingOffsetToCurrentShow())
        XCTAssertEqual(model.transcriptTimingStatusText, "Applied 3.0 s earlier to 3 tracks of Daily Show")
        XCTAssertFalse(model.applyTranscriptTimingOffsetToCurrentShow())
        model.selectQueueTrack(id: sequel.id)
        XCTAssertEqual(model.currentTranscriptTimingOffset, 3)
        model.selectQueueTrack(id: plain.id)
        XCTAssertEqual(model.currentTranscriptTimingOffset, 3)
        model.selectQueueTrack(id: other.id)
        XCTAssertEqual(model.currentTranscriptTimingOffset, 0)
        XCTAssertEqual(store.savedSettings.adjustedTrackCount, 3)
    }

    func testResetAndClearAllRemoveSavedOffsets() {
        let model = makeModel()
        XCTAssertTrue(model.setTranscriptTimingOffset(1))
        XCTAssertTrue(model.applyTranscriptTimingOffsetToCurrentShow())
        XCTAssertTrue(model.resetTranscriptTimingOffset())
        XCTAssertEqual(model.currentTranscriptTimingOffset, 0)
        XCTAssertEqual(model.transcriptTimingStatusText, "Transcript timing is back in sync")
        XCTAssertEqual(model.adjustedTranscriptTimingTrackCount, 2)
        XCTAssertTrue(model.clearAllTranscriptTimingOffsets())
        XCTAssertEqual(model.adjustedTranscriptTimingTrackCount, 0)
        XCTAssertEqual(model.transcriptTimingStatusText, "Cleared transcript timing for 2 tracks")
        XCTAssertFalse(model.clearAllTranscriptTimingOffsets())
    }

    func testShiftedTimestampToggleShowsFileTimes() {
        let model = makeModel()
        XCTAssertTrue(model.setTranscriptTimingOffset(2))
        let line = model.currentTrackTranscriptCues[2]
        XCTAssertEqual(model.transcriptDisplayTime(for: line), 10)
        XCTAssertTrue(model.setShowsShiftedTranscriptTimestamps(false))
        XCTAssertEqual(model.transcriptDisplayTime(for: line), 12)
        XCTAssertFalse(model.setShowsShiftedTranscriptTimestamps(false))
    }

    func testTrackWithoutTranscriptCannotBeAdjustedAndRecoveryWarningLoads() {
        let store = InMemoryTranscriptTimingOffsetStore(simulatedRecoveryWarning: "Transcript timing settings were corrupted and reset.")
        let model = makeModel(store: store)
        XCTAssertEqual(model.transcriptTimingRecoveryWarningText, "Transcript timing settings were corrupted and reset.")
        model.dismissTranscriptTimingRecoveryWarning()
        XCTAssertNil(model.transcriptTimingRecoveryWarningText)
        model.selectQueueTrack(id: plain.id)
        XCTAssertFalse(model.canAdjustTranscriptTiming)
        XCTAssertFalse(model.makeTranscriptEarlier())
        XCTAssertEqual(model.transcriptTimingErrorText, "Play a track with a transcript to adjust its timing")
    }
}
