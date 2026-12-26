import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class MiniPlayerSleepStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 300
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }

    func seek(to time: TimeInterval) {
        currentTime = min(max(time, 0), duration)
    }
}

@MainActor
final class PlayerViewModelMiniPlayerSleepTests: XCTestCase {
    private var track: AudioTrack!
    private var nextTrack: AudioTrack!
    private var model: PlayerViewModel!

    private func makeModel(withChapters: Bool = true, withCurrentTrack: Bool = true) {
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300, kind: .podcast)
        nextTrack = AudioTrack(url: URL(fileURLWithPath: "/lib/next.m4a"), title: "Next", duration: 300, kind: .podcast)
        let chapters = withChapters ? [
            Chapter(trackID: track.id, title: "Intro", startTime: 0),
            Chapter(trackID: track.id, title: "Main Topic", startTime: 60)
        ] : []
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, nextTrack], currentTrackID: withCurrentTrack ? track.id : nil),
            engine: MiniPlayerSleepStubEngine()
        )
        model = PlayerViewModel(library: [track, nextTrack], controller: controller, chapters: chapters)
        if withCurrentTrack {
            model.selectQueueTrack(id: track.id)
        }
    }

    override func setUp() async throws {
        makeModel()
    }

    func testMinuteChoiceStartsACountdownAndShowsItInTheMiniPlayer() {
        XCTAssertFalse(model.isMiniPlayerSleepActive)
        XCTAssertNil(model.miniPlayerSleepRemainingText)
        XCTAssertTrue(model.startMiniPlayerSleep(.thirtyMinutes))
        XCTAssertTrue(model.isMiniPlayerSleepActive)
        XCTAssertEqual(model.sleepTimer.mode, .countdown)
        XCTAssertEqual(model.sleepTimer.remaining, 1800)
        XCTAssertEqual(model.miniPlayerSleepRemainingText, "30:00")
        XCTAssertEqual(model.miniPlayerSleepStatusText, "Sleep timer set to 30 minutes from the Mini Player")
        XCTAssertEqual(model.miniPlayerSleepButtonHelp, "Sleep Timer, 30:00")
        XCTAssertTrue(model.isMiniPlayerSleepChoiceSelected(.thirtyMinutes))
        XCTAssertFalse(model.isMiniPlayerSleepChoiceSelected(.fifteenMinutes))
    }

    func testEndOfTrackAndEndOfQueueChoicesUseTheirSleepModes() {
        XCTAssertTrue(model.startMiniPlayerSleep(.endOfTrack))
        XCTAssertEqual(model.sleepTimer.mode, .endOfTrack)
        XCTAssertTrue(model.isMiniPlayerSleepChoiceSelected(.endOfTrack))
        XCTAssertEqual(model.miniPlayerSleepStatusText, "Sleep timer stops at the end of this track")
        XCTAssertTrue(model.startMiniPlayerSleep(.endOfQueue))
        XCTAssertEqual(model.sleepTimer.mode, .endOfQueue)
        XCTAssertTrue(model.isMiniPlayerSleepChoiceSelected(.endOfQueue))
        XCTAssertFalse(model.isMiniPlayerSleepChoiceSelected(.endOfTrack))
    }

    func testEndOfChapterChoiceStopsAtTheChapterWhenTheTrackHasChapters() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.canStartMiniPlayerSleep(.endOfChapter))
        XCTAssertTrue(model.startMiniPlayerSleep(.endOfChapter))
        XCTAssertEqual(model.sleepTimer.mode, .endOfChapter)
        XCTAssertTrue(model.isSleepTimerWaitingForChapterEnd)
        XCTAssertTrue(model.isMiniPlayerSleepChoiceSelected(.endOfChapter))
    }

    func testEndOfChapterChoiceIsRefusedWithoutChapters() {
        makeModel(withChapters: false)
        XCTAssertFalse(model.canStartMiniPlayerSleep(.endOfChapter))
        XCTAssertFalse(model.startMiniPlayerSleep(.endOfChapter))
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertEqual(model.miniPlayerSleepStatusText, "This track has no chapter to stop at")
        XCTAssertTrue(model.canStartMiniPlayerSleep(.fifteenMinutes))
    }

    func testNothingStartsWhenNoTrackIsLoaded() {
        makeModel(withCurrentTrack: false)
        XCTAssertNil(model.currentTrack)
        XCTAssertFalse(model.canStartMiniPlayerSleep(.fifteenMinutes))
        XCTAssertFalse(model.startMiniPlayerSleep(.fifteenMinutes))
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertEqual(model.miniPlayerSleepStatusText, "Play a track before starting the sleep timer from the Mini Player")
    }

    func testAddingFiveMinutesExtendsACountdownStartedInTheMiniPlayer() {
        XCTAssertFalse(model.canExtendMiniPlayerSleep)
        XCTAssertTrue(model.startMiniPlayerSleep(.fifteenMinutes))
        XCTAssertTrue(model.canExtendMiniPlayerSleep)
        XCTAssertTrue(model.extendMiniPlayerSleep())
        XCTAssertEqual(model.sleepTimer.remaining, 1200)
        XCTAssertEqual(model.miniPlayerSleepStatusText, "Added 5 minutes to the sleep timer, 20:00 left")
        XCTAssertFalse(model.isMiniPlayerSleepChoiceSelected(.fifteenMinutes))
    }

    func testAddingFiveMinutesIsRefusedForAnEndOfTrackTimer() {
        XCTAssertTrue(model.startMiniPlayerSleep(.endOfTrack))
        XCTAssertFalse(model.canExtendMiniPlayerSleep)
        XCTAssertFalse(model.extendMiniPlayerSleep())
        XCTAssertEqual(model.sleepTimer.mode, .endOfTrack)
        XCTAssertEqual(model.miniPlayerSleepStatusText, "Only a countdown sleep timer can be extended")
    }

    func testTurningOffTheSleepTimerFromTheMiniPlayerCancelsIt() {
        XCTAssertFalse(model.canCancelMiniPlayerSleep)
        XCTAssertFalse(model.cancelMiniPlayerSleep())
        XCTAssertEqual(model.miniPlayerSleepStatusText, "No sleep timer is running")
        XCTAssertTrue(model.startMiniPlayerSleep(.fortyFiveMinutes))
        XCTAssertTrue(model.canCancelMiniPlayerSleep)
        XCTAssertTrue(model.cancelMiniPlayerSleep())
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertNil(model.miniPlayerSleepRemainingText)
        XCTAssertEqual(model.miniPlayerSleepStatusText, "Sleep timer turned off from the Mini Player")
        XCTAssertEqual(model.miniPlayerSleepButtonHelp, "Sleep Timer")
    }

    func testDismissingTheStatusHidesItWithoutChangingTheTimer() {
        XCTAssertTrue(model.startMiniPlayerSleep(.sixtyMinutes))
        model.dismissMiniPlayerSleepStatus()
        XCTAssertNil(model.miniPlayerSleepStatusText)
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.sleepTimer.remaining, 3600)
    }

    func testATimerStartedInTheMainPlayerShowsAsSelectedInTheMiniPlayer() {
        model.startSleepTimer(minutes: 45)
        XCTAssertTrue(model.isMiniPlayerSleepChoiceSelected(.fortyFiveMinutes))
        XCTAssertEqual(model.miniPlayerSleepRemainingText, "45:00")
        model.cancelSleepTimer()
        XCTAssertFalse(model.isMiniPlayerSleepChoiceSelected(.fortyFiveMinutes))
    }
}
