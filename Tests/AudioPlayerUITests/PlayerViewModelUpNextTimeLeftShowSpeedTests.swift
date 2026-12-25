import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class UpNextShowSpeedStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = 0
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
final class PlayerViewModelUpNextTimeLeftShowSpeedTests: XCTestCase {
    private var dailyA: AudioTrack!
    private var dailyB: AudioTrack!
    private var evening: AudioTrack!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        dailyA = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-a.m4a"), title: "Daily A", album: "Daily Tech", duration: 3600, kind: .podcast)
        dailyB = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-b.m4a"), title: "Daily B", album: "Daily Tech", duration: 3600, kind: .podcast)
        evening = AudioTrack(url: URL(fileURLWithPath: "/lib/evening.m4a"), title: "Evening", album: "Evening News", duration: 3600, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [dailyA, dailyB, evening])
        let controller = PlaybackController(
            playlist: Playlist(tracks: [dailyA, dailyB, evening], currentTrackID: dailyA.id),
            engine: UpNextShowSpeedStubEngine()
        )
        model = PlayerViewModel(library: [dailyA, dailyB, evening], controller: controller, libraryStore: store, preferencesStore: InMemoryPlaybackPreferencesStore())
    }

    func testUpcomingShowRememberedAtDoubleSpeedHalvesItsListeningTime() {
        XCTAssertTrue(model.playFromLibrary(trackID: evening.id))
        model.setRate(2)
        XCTAssertTrue(model.rememberCurrentSpeedForCurrentShow())
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        model.setRate(1)
        XCTAssertEqual(model.currentTrack?.id, dailyA.id)
        XCTAssertEqual(model.playbackRateWhenPlayed(evening), PlaybackRate(2))
        XCTAssertEqual(model.playbackRateWhenPlayed(dailyB), PlaybackRate(1))
        XCTAssertEqual(model.upNextTimeLeft.listeningSeconds, 3600 + 3600 + 1800)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "2 tracks up next, 2 hr 30 min left at show speeds")
    }

    func testShowRememberedAtItsOwnSpeedAppliesToEveryUpcomingEpisodeOfThatShow() {
        XCTAssertTrue(model.playFromLibrary(trackID: dailyA.id))
        model.setRate(1.5)
        XCTAssertTrue(model.rememberCurrentSpeedForCurrentShow())
        XCTAssertEqual(model.playbackRateWhenPlayed(dailyB), PlaybackRate(1.5))
        XCTAssertEqual(model.upNextTimeLeft.upcomingListeningSeconds, 2400 + 3600)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "2 tracks up next, 2 hr 20 min left at show speeds")
    }

    func testWithoutRememberedShowSpeedsTheTimeLeftStillUsesTheCurrentSpeed() {
        model.setRate(2)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "2 tracks up next, 1 hr 30 min left at 2.0x")
    }
}
