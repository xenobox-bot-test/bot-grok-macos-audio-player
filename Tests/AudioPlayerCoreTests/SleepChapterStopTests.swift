import XCTest
@testable import AudioPlayerCore

@MainActor
final class SleepChapterStopTests: XCTestCase {
    private let trackID = UUID()

    private func chapters(_ starts: [(String, TimeInterval)], trackID: UUID? = nil) -> [Chapter] {
        starts.map { Chapter(trackID: trackID ?? self.trackID, title: $0.0, startTime: $0.1) }
    }

    private var threeChapters: [Chapter] {
        chapters([("Intro", 0), ("Main Topic", 60), ("Wrap Up", 240)])
    }

    func testEndOfChapterModeStartsRunningWithoutCountdown() {
        var timer = SleepTimer()
        timer.startAtEndOfChapter()
        XCTAssertTrue(timer.isActive)
        XCTAssertEqual(timer.mode, .endOfChapter)
        XCTAssertFalse(timer.advance(by: 600))
        XCTAssertTrue(timer.isActive)
    }

    func testChapterEndExpiresOnlyEndOfChapterMode() {
        var timer = SleepTimer()
        timer.start(minutes: 5)
        XCTAssertFalse(timer.chapterDidEnd())
        timer.startAtEndOfTrack()
        XCTAssertFalse(timer.chapterDidEnd())
        timer.startAtEndOfChapter()
        XCTAssertTrue(timer.chapterDidEnd())
        XCTAssertEqual(timer.state, .expired)
        XCTAssertFalse(timer.chapterDidEnd())
    }

    func testTrackFinishAlsoEndsEndOfChapterSleep() {
        var timer = SleepTimer()
        timer.startAtEndOfChapter()
        XCTAssertTrue(timer.trackDidFinish())
        XCTAssertEqual(timer.state, .expired)
    }

    func testStartingCountdownAfterEndOfChapterReturnsToCountdown() {
        var timer = SleepTimer()
        timer.startAtEndOfChapter()
        timer.start(minutes: 15)
        XCTAssertEqual(timer.mode, .countdown)
        XCTAssertEqual(timer.remaining, 900)
    }

    func testStopPointIsTheStartOfTheNextChapter() throws {
        let stop = try XCTUnwrap(SleepChapterStop.resolve(chapters: threeChapters, trackID: trackID, position: 20, duration: 300))
        XCTAssertEqual(stop.chapterStart, 0)
        XCTAssertEqual(stop.chapterEnd, 60)
        XCTAssertEqual(stop.chapterTitle, "Intro")
        XCTAssertFalse(stop.endsTrack)
    }

    func testPositionOnAChapterBoundaryBelongsToTheChapterThatStartsThere() throws {
        let stop = try XCTUnwrap(SleepChapterStop.resolve(chapters: threeChapters, trackID: trackID, position: 60, duration: 300))
        XCTAssertEqual(stop.chapterStart, 60)
        XCTAssertEqual(stop.chapterEnd, 240)
        XCTAssertEqual(stop.chapterTitle, "Main Topic")
    }

    func testLastChapterStopsAtTheTrackEnd() throws {
        let stop = try XCTUnwrap(SleepChapterStop.resolve(chapters: threeChapters, trackID: trackID, position: 250, duration: 300))
        XCTAssertEqual(stop.chapterEnd, 300)
        XCTAssertEqual(stop.chapterTitle, "Wrap Up")
        XCTAssertTrue(stop.endsTrack)
    }

    func testPositionBeforeTheFirstChapterStopsWhereTheFirstChapterStarts() throws {
        let later = chapters([("Opening", 30), ("Story", 120)])
        let stop = try XCTUnwrap(SleepChapterStop.resolve(chapters: later, trackID: trackID, position: 5, duration: 300))
        XCTAssertEqual(stop.chapterStart, 0)
        XCTAssertEqual(stop.chapterEnd, 30)
        XCTAssertNil(stop.chapterTitle)
    }

    func testTrackWithoutChaptersHasNoChapterStop() {
        XCTAssertNil(SleepChapterStop.resolve(chapters: [], trackID: trackID, position: 10, duration: 300))
        XCTAssertNil(SleepChapterStop.resolve(chapters: chapters([("Other", 0)], trackID: UUID()), trackID: trackID, position: 10, duration: 300))
    }

    func testUnknownDurationHasNoChapterStop() {
        XCTAssertNil(SleepChapterStop.resolve(chapters: threeChapters, trackID: trackID, position: 10, duration: 0))
    }

    func testPositionAtTheTrackEndHasNoChapterStop() {
        XCTAssertNil(SleepChapterStop.resolve(chapters: threeChapters, trackID: trackID, position: 300, duration: 300))
    }

    func testOutroSkipEndsTheLastChapterEarly() throws {
        let stop = try XCTUnwrap(SleepChapterStop.resolve(chapters: threeChapters, trackID: trackID, position: 250, duration: 300, outroSeconds: 20))
        XCTAssertEqual(stop.chapterEnd, 280)
        XCTAssertFalse(stop.endsTrack)
    }

    func testOutroSkipInsideAnEarlierChapterEndsThatChapter() throws {
        let stop = try XCTUnwrap(SleepChapterStop.resolve(chapters: threeChapters, trackID: trackID, position: 100, duration: 300, outroSeconds: 150))
        XCTAssertEqual(stop.chapterEnd, 150)
    }

    func testPositionChosenInsideTheOutroKeepsTheTrackEnd() throws {
        let stop = try XCTUnwrap(SleepChapterStop.resolve(chapters: threeChapters, trackID: trackID, position: 290, duration: 300, outroSeconds: 20, keepsPositionInsideOutro: true))
        XCTAssertEqual(stop.chapterEnd, 300)
    }

    func testKeepingAChapterFollowsItsStartAfterChaptersChange() throws {
        var edited = threeChapters
        edited.append(Chapter(trackID: trackID, title: "Interview", startTime: 150))
        let stop = try XCTUnwrap(SleepChapterStop.resolve(chapters: edited, keepingChapterStartingAt: 60, trackID: trackID, duration: 300))
        XCTAssertEqual(stop.chapterStart, 60)
        XCTAssertEqual(stop.chapterEnd, 150)
    }

    func testKeepingARemovedChapterHasNoStop() {
        let remaining = chapters([("Intro", 0), ("Wrap Up", 240)])
        XCTAssertNil(SleepChapterStop.resolve(chapters: remaining, keepingChapterStartingAt: 60, trackID: trackID, duration: 300))
    }

    func testKeepingTheRegionBeforeTheFirstChapter() throws {
        let later = chapters([("Opening", 30), ("Story", 120)])
        let stop = try XCTUnwrap(SleepChapterStop.resolve(chapters: later, keepingChapterStartingAt: 0, trackID: trackID, duration: 300))
        XCTAssertEqual(stop.chapterEnd, 30)
    }

    func testControllerCountsUserSeeksAndClearsChapterEndOnCancel() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300)
        let engine = MockAudioEngine()
        engine.durationsByURL[track.url] = 300
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertEqual(controller.userSeekCount, 0)
        XCTAssertTrue(controller.seek(to: 10))
        XCTAssertTrue(controller.skip(by: 5))
        XCTAssertEqual(controller.userSeekCount, 2)
        controller.startSleepTimerAtEndOfChapter()
        controller.sleepChapterEndTime = 60
        XCTAssertEqual(controller.sleepTimer.mode, .endOfChapter)
        controller.cancelSleepTimer()
        XCTAssertNil(controller.sleepChapterEndTime)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testControllerChapterEndExpiryPausesPlayback() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300)
        let engine = MockAudioEngine()
        engine.durationsByURL[track.url] = 300
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.play())
        controller.startSleepTimerAtEndOfChapter()
        XCTAssertTrue(controller.expireSleepTimerAtChapterEnd())
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
        XCTAssertFalse(controller.expireSleepTimerAtChapterEnd())
    }

    func testControllerFadeOutFollowsTheChapterEnd() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300)
        let engine = MockAudioEngine()
        engine.durationsByURL[track.url] = 300
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        XCTAssertTrue(controller.loadCurrentTrack())
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimerAtEndOfChapter()
        controller.sleepChapterEndTime = 60
        XCTAssertTrue(controller.seek(to: 55))
        controller.updateSleepFade()
        XCTAssertEqual(controller.sleepFadeRemainingTime, 5, accuracy: 0.001)
        XCTAssertTrue(controller.isSleepFadingOut)
    }
}
