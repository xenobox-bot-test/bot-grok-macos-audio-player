import XCTest
@testable import AudioPlayerCore

final class NowPlayingTests: XCTestCase {
    private let trackA = UUID()
    private let trackB = UUID()

    private func info(
        trackID: UUID? = nil,
        title: String = "Episode 12",
        elapsed: TimeInterval = 30,
        rate: Double = 1,
        isPlaying: Bool = true,
        artwork: Data? = nil
    ) -> NowPlayingInfo {
        NowPlayingInfo(
            trackID: trackID ?? trackA,
            title: title,
            artist: "Daily Show",
            album: "Season 2",
            duration: 600,
            elapsed: elapsed,
            playbackRate: rate,
            isPlaying: isPlaying,
            artworkData: artwork
        )
    }

    func testInfoClampsElapsedAndReportsZeroRateWhilePaused() {
        XCTAssertEqual(info(elapsed: 900).elapsed, 600)
        XCTAssertEqual(info(elapsed: -5).elapsed, 0)
        XCTAssertEqual(info(elapsed: .nan).elapsed, 0)
        XCTAssertEqual(info(rate: 1.5, isPlaying: false).playbackRate, 0)
        XCTAssertEqual(info(rate: 1.5).playbackRate, 1.5)
    }

    func testSteadyPlaybackDoesNotRepublishUntilElapsedDrifts() {
        let published = info(elapsed: 30)
        XCTAssertFalse(NowPlayingChange.shouldPublish(previous: published, next: info(elapsed: 30.25)))
        XCTAssertFalse(NowPlayingChange.shouldPublish(previous: published, next: info(elapsed: 31.5)))
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: published, next: info(elapsed: 45)))
    }

    func testSeekingBackwardOrWhilePausedRepublishes() {
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: info(elapsed: 30), next: info(elapsed: 15)))
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: info(elapsed: 30, isPlaying: false), next: info(elapsed: 31, isPlaying: false)))
        XCTAssertFalse(NowPlayingChange.shouldPublish(previous: info(elapsed: 30, isPlaying: false), next: info(elapsed: 30, isPlaying: false)))
    }

    func testTrackPauseSpeedTitleAndArtworkChangesRepublish() {
        let published = info()
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: published, next: info(trackID: trackB)))
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: published, next: info(isPlaying: false)))
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: published, next: info(rate: 1.5)))
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: published, next: info(title: "Renamed")))
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: published, next: info(artwork: Data([1, 2, 3]))))
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: published, next: nil))
        XCTAssertTrue(NowPlayingChange.shouldPublish(previous: nil, next: published))
        XCTAssertFalse(NowPlayingChange.shouldPublish(previous: nil, next: nil))
    }

    func testStatusTextExplainsEachCombination() {
        XCTAssertEqual(
            NowPlayingText.status(isAvailable: true, preferences: NowPlayingPreferences(), info: info()),
            "Now Playing shows Episode 12 as playing, media keys and headphone controls work"
        )
        XCTAssertEqual(
            NowPlayingText.status(isAvailable: true, preferences: NowPlayingPreferences(), info: info(isPlaying: false)),
            "Now Playing shows Episode 12 as paused, media keys and headphone controls work"
        )
        XCTAssertEqual(
            NowPlayingText.status(isAvailable: true, preferences: NowPlayingPreferences(), info: nil),
            "Now Playing is cleared until a track is loaded, media keys and headphone controls work"
        )
        XCTAssertEqual(
            NowPlayingText.status(isAvailable: true, preferences: NowPlayingPreferences(showsInNowPlaying: false), info: info()),
            "This player is hidden from Now Playing, media keys and headphone controls work"
        )
        XCTAssertEqual(
            NowPlayingText.status(isAvailable: true, preferences: NowPlayingPreferences(acceptsRemoteCommands: false), info: info()),
            "Now Playing shows Episode 12 as playing, media keys are off"
        )
        XCTAssertEqual(
            NowPlayingText.status(isAvailable: true, preferences: NowPlayingPreferences(showsInNowPlaying: false, acceptsRemoteCommands: false), info: info()),
            "Now Playing and media keys are both off"
        )
        XCTAssertEqual(
            NowPlayingText.status(isAvailable: false, preferences: NowPlayingPreferences(), info: info()),
            "Now Playing is unavailable in this player"
        )
        XCTAssertEqual(NowPlayingText.buttonTitle(preferences: NowPlayingPreferences(showsInNowPlaying: false)), "Now Playing: Keys Only")
        XCTAssertEqual(NowPlayingText.buttonTitle(preferences: NowPlayingPreferences(acceptsRemoteCommands: false)), "Now Playing: No Media Keys")
    }

    func testPreferencesRoundTripThroughFileAndDefaultWhenMissingOrPartial() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileNowPlayingPreferencesStore(fileURL: directory.appendingPathComponent("now-playing-preferences.json"))
        XCTAssertEqual(store.loadNowPlayingPreferences(), NowPlayingPreferences())
        store.saveNowPlayingPreferences(NowPlayingPreferences(showsInNowPlaying: false, acceptsRemoteCommands: true))
        XCTAssertEqual(store.loadNowPlayingPreferences(), NowPlayingPreferences(showsInNowPlaying: false, acceptsRemoteCommands: true))
        try Data(#"{"showsInNowPlaying": false}"#.utf8).write(to: store.fileURL)
        XCTAssertEqual(store.loadNowPlayingPreferences(), NowPlayingPreferences(showsInNowPlaying: false, acceptsRemoteCommands: true))
        try Data("not json".utf8).write(to: store.fileURL)
        XCTAssertEqual(store.loadNowPlayingPreferences(), NowPlayingPreferences())
    }
}
