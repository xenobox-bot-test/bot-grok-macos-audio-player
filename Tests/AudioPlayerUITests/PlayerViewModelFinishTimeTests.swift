import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class FinishTimeStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var loadedDurations: [String: TimeInterval] = [:]

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = loadedDurations[url.lastPathComponent] ?? 600
        currentTime = 0
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelFinishTimeTests: XCTestCase {
    private var engine: FinishTimeStubEngine!
    private var dailyA: AudioTrack!
    private var dailyB: AudioTrack!
    private var evening: AudioTrack!
    private var model: PlayerViewModel!
    private let now = Date(timeIntervalSince1970: 1_798_200_000)

    override func setUp() async throws {
        engine = FinishTimeStubEngine()
        dailyA = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-a.m4a"), title: "Daily A", album: "Daily Tech", duration: 3600, kind: .podcast)
        dailyB = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-b.m4a"), title: "Daily B", album: "Daily Tech", duration: 1800, kind: .podcast)
        evening = AudioTrack(url: URL(fileURLWithPath: "/lib/evening.m4a"), title: "Evening", album: "Evening News", duration: 1200, kind: .podcast)
        engine.loadedDurations = ["daily-a.m4a": 3600, "daily-b.m4a": 1800, "evening.m4a": 1200]
        let tracks = [dailyA!, dailyB!, evening!]
        let controller = PlaybackController(playlist: Playlist(tracks: tracks), engine: engine)
        controller.analyzesSilenceOnLoad = false
        model = PlayerViewModel(
            library: tracks,
            controller: controller,
            libraryStore: InMemoryLibraryStore(tracks: tracks),
            preferencesStore: InMemoryPlaybackPreferencesStore()
        )
    }

    private func clock(_ date: Date) -> String {
        FinishTimeFormatting.clockText(for: date, relativeTo: now)
    }

    func testNothingLoadedShowsNoFinishTime() {
        XCTAssertNil(model.currentTrackFinishTimeText(at: now))
        XCTAssertNil(model.queueFinishTimeText(at: now))
        XCTAssertNil(model.finishTimeDetailText(at: now))
    }

    func testPausedTrackShowsFinishTimeIfResumedFromNow() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        model.controller.pause()
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.currentTrackFinishTimeText(at: now), "Ends \(clock(now.addingTimeInterval(3600))) if resumed")
    }

    func testPlayingTrackShowsFinishTimeWithoutResumeHint() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTrackFinishTimeText(at: now), "Ends \(clock(now.addingTimeInterval(3600)))")
    }

    func testDoubleSpeedMovesFinishTimeEarlier() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        model.setRate(2)
        XCTAssertEqual(model.finishTimeEstimate.currentTrackListeningSeconds ?? -1, 1800, accuracy: 0.001)
    }

    func testSeekingForwardMovesFinishTimeEarlier() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        XCTAssertTrue(model.controller.seek(to: 3000))
        XCTAssertEqual(model.finishTimeEstimate.currentTrackListeningSeconds ?? -1, 600, accuracy: 0.001)
    }

    func testQueueFinishUsesUpcomingTracksAndTheirRememberedShowSpeeds() {
        XCTAssertTrue(model.playFromLibrary(trackID: evening.id))
        model.setRate(2)
        XCTAssertTrue(model.rememberCurrentSpeedForCurrentShow())
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        model.setRate(1)
        let estimate = model.finishTimeEstimate
        XCTAssertEqual(estimate.currentTrackListeningSeconds ?? -1, 3600, accuracy: 0.001)
        XCTAssertEqual(estimate.upcomingTrackCount, 2)
        XCTAssertEqual(estimate.queueListeningSeconds, 3600 + 600 + 1800, accuracy: 0.001)
        let expected = "Queue ends \(clock(now.addingTimeInterval(6000)))" + (model.isPlaying ? "" : " if resumed")
        XCTAssertEqual(model.queueFinishTimeText(at: now), expected)
    }

    func testOutroSkipOfCurrentShowEndsTheEstimateAtTheOutroStart() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        XCTAssertTrue(model.setOutroSkipForCurrentShow(300))
        XCTAssertEqual(model.finishTimeEstimate.currentTrackListeningSeconds ?? -1, 3300, accuracy: 0.001)
    }

    func testChoosingAPositionInsideTheOutroEstimatesToTheFileEnd() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        XCTAssertTrue(model.setOutroSkipForCurrentShow(300))
        XCTAssertTrue(model.controller.seek(to: 3500))
        XCTAssertEqual(model.finishTimeEstimate.currentTrackListeningSeconds ?? -1, 100, accuracy: 0.001)
    }

    func testIntroSkipOfUpcomingShowShortensItsShareOfTheQueue() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyB.id))
        XCTAssertTrue(model.setIntroSkipForCurrentShow(120))
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        let upcoming = model.finishTimeUpcomingTrack(dailyB)
        XCTAssertEqual(upcoming.listeningSeconds, 1680, accuracy: 0.001)
    }

    func testRepeatOneHidesQueueFinishTime() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        model.setRepeatMode(.one)
        XCTAssertNil(model.queueFinishTimeText(at: now))
        XCTAssertTrue(model.finishTimeDetailText(at: now)?.contains("Repeat One keeps replaying this track") ?? false)
    }

    func testDetailTextListsCurrentTrackAndQueueListeningTime() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        let detail = model.finishTimeDetailText(at: now) ?? ""
        XCTAssertTrue(detail.contains("1 hr of listening left in this track"), detail)
        XCTAssertTrue(detail.contains("2 upcoming tracks finish"), detail)
    }

    func testLastTrackInQueueShowsNoQueueFinishTime() {
        XCTAssertTrue(model.playFromLibrary(trackID: evening.id))
        XCTAssertNil(model.queueFinishTimeText(at: now))
        XCTAssertNotNil(model.currentTrackFinishTimeText(at: now))
    }
}
