import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelEpisodeSpeedOverrideTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var daily: AudioTrack!
    private var tech: AudioTrack!

    override func setUp() async throws {
        daily = AudioTrack(url: URL(fileURLWithPath: "/lib/daily.mp3"), title: "Daily 2", album: "Daily News", duration: 300, kind: .podcast)
        tech = AudioTrack(url: URL(fileURLWithPath: "/lib/tech.mp3"), title: "Tech 1", album: "Tech Talk", duration: 300, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [daily, tech])
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [daily, tech], controller: controller, libraryStore: store)
    }

    func testSavingCurrentSpeedForEpisodePersistsAndAppliesWhenItPlays() {
        let model = makeModel()
        XCTAssertFalse(model.saveCurrentSpeedForCurrentEpisode())
        XCTAssertEqual(model.episodeSpeedOverrideErrorText, EpisodeSpeedOverrideError.noTrackLoaded.message)

        XCTAssertTrue(model.playFromLibrary(trackID: daily.id))
        model.setRate(1.5)
        XCTAssertTrue(model.canSaveCurrentSpeedForCurrentEpisode)
        XCTAssertTrue(model.saveCurrentSpeedForCurrentEpisode())
        XCTAssertEqual(store.loadEpisodeSpeedOverrides(), [EpisodeSpeedOverride(trackID: daily.id, rate: 1.5)])
        XCTAssertEqual(model.episodeSpeedOverrideStatusText, "Saved 1.5x for Daily 2 only")
        XCTAssertEqual(model.episodeSpeedOverrideBadgeText, "Episode 1.5x")
        XCTAssertEqual(model.episodeSpeedStatusText, "Daily 2 plays at its own speed 1.5x")
        XCTAssertEqual(model.episodeSpeedOverridesButtonTitle, "Episode Speeds (1)")
        XCTAssertFalse(model.saveCurrentSpeedForCurrentEpisode())

        XCTAssertTrue(model.playFromLibrary(trackID: tech.id))
        XCTAssertEqual(model.rate, PlaybackRate(1.0))
        XCTAssertNil(model.episodeSpeedOverrideBadgeText)

        XCTAssertTrue(model.playFromLibrary(trackID: daily.id))
        XCTAssertEqual(model.rate, PlaybackRate(1.5))

        let relaunched = makeModel()
        XCTAssertEqual(relaunched.episodeSpeedOverride(for: daily.id), PlaybackRate(1.5))
        XCTAssertTrue(relaunched.playFromLibrary(trackID: daily.id))
        XCTAssertEqual(relaunched.rate, PlaybackRate(1.5))
    }

    func testEpisodeSpeedWinsOverShowSpeedAndManualChangesUpdateIt() {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: daily.id))
        model.setRate(1.25)
        XCTAssertTrue(model.rememberCurrentSpeedForCurrentShow())
        model.setRate(1.75)
        XCTAssertTrue(model.saveCurrentSpeedForCurrentEpisode())

        XCTAssertTrue(model.playFromLibrary(trackID: tech.id))
        XCTAssertTrue(model.playFromLibrary(trackID: daily.id))
        XCTAssertEqual(model.rate, PlaybackRate(1.75))
        XCTAssertEqual(model.playbackRateWhenPlayed(daily), PlaybackRate(1.75))

        model.setRate(1.5)
        XCTAssertEqual(model.episodeSpeedOverride(for: daily.id), PlaybackRate(1.5))
        XCTAssertEqual(store.loadEpisodeSpeedOverrides().first?.rate, 1.5)

        XCTAssertTrue(model.clearSpeedForCurrentEpisode())
        XCTAssertEqual(model.rate, PlaybackRate(1.25))
        XCTAssertEqual(model.episodeSpeedOverrideStatusText, "Removed the episode speed for Daily 2")
        XCTAssertFalse(model.clearSpeedForCurrentEpisode())
        XCTAssertEqual(model.episodeSpeedOverrideErrorText, EpisodeSpeedOverrideError.overrideMissing.message)
    }

    func testInvalidRatesAndMissingTracksAreRejected() {
        let model = makeModel()
        XCTAssertFalse(model.setEpisodeSpeedOverride(3, for: daily.id))
        XCTAssertEqual(model.episodeSpeedOverrideErrorText, EpisodeSpeedOverrideError.invalidRate.message)
        XCTAssertFalse(model.setEpisodeSpeedOverride(.nan, for: daily.id))
        XCTAssertFalse(model.setEpisodeSpeedOverride(1.5, for: UUID()))
        XCTAssertEqual(model.episodeSpeedOverrideErrorText, EpisodeSpeedOverrideError.trackMissing.message)
        XCTAssertTrue(store.loadEpisodeSpeedOverrides().isEmpty)

        XCTAssertTrue(model.setEpisodeSpeedOverride(0.75, for: tech.id))
        XCTAssertFalse(model.setEpisodeSpeedOverride(0.75, for: tech.id))
        XCTAssertEqual(model.episodeSpeedOverrideStatusText, "Tech 1 already uses 0.75x")
        XCTAssertEqual(model.rate, PlaybackRate.normal)
    }

    func testListSearchPlayRemoveAndClearAll() {
        let model = makeModel()
        XCTAssertEqual(model.episodeSpeedOverridesEmptyText, "No episode speeds yet. Save a speed for the playing episode to keep it apart from its show")
        XCTAssertFalse(model.clearAllEpisodeSpeedOverrides())
        XCTAssertEqual(model.episodeSpeedOverrideErrorText, EpisodeSpeedOverrideError.nothingToClear.message)

        XCTAssertTrue(model.setEpisodeSpeedOverride(1.5, for: daily.id))
        XCTAssertTrue(model.setEpisodeSpeedOverride(0.75, for: tech.id))
        XCTAssertEqual(model.visibleEpisodeSpeedOverrideRows.map(\.title), ["Daily 2", "Tech 1"])
        XCTAssertEqual(model.episodeSpeedOverrideSummaryText, "2 episode speeds")
        model.episodeSpeedOverrideSearchText = "tech talk"
        XCTAssertEqual(model.visibleEpisodeSpeedOverrideRows.map(\.title), ["Tech 1"])
        XCTAssertEqual(model.episodeSpeedOverrideSummaryText, "Showing 1 of 2 episode speeds")
        model.episodeSpeedOverrideSearchText = "none"
        XCTAssertEqual(model.episodeSpeedOverridesEmptyText, "No episode speeds match the search")
        model.episodeSpeedOverrideSearchText = ""

        XCTAssertTrue(model.playEpisodeSpeedOverrideTrack(tech.id))
        XCTAssertEqual(model.currentTrack?.id, tech.id)
        XCTAssertEqual(model.rate, PlaybackRate(0.75))
        XCTAssertFalse(model.playEpisodeSpeedOverrideTrack(UUID()))

        XCTAssertTrue(model.clearEpisodeSpeedOverride(for: tech.id))
        XCTAssertEqual(model.rate, PlaybackRate.normal)
        XCTAssertTrue(model.clearAllEpisodeSpeedOverrides())
        XCTAssertEqual(model.episodeSpeedOverrideStatusText, "Cleared 1 episode speed")
        XCTAssertTrue(store.loadEpisodeSpeedOverrides().isEmpty)

        model.presentEpisodeSpeedOverrides()
        XCTAssertTrue(model.isEpisodeSpeedOverridesPresented)
        model.closeEpisodeSpeedOverrides()
        XCTAssertFalse(model.isEpisodeSpeedOverridesPresented)
    }

    func testRemovingEpisodeFromLibraryDropsItsSpeed() {
        let model = makeModel()
        XCTAssertTrue(model.setEpisodeSpeedOverride(1.5, for: daily.id))
        XCTAssertTrue(model.removeFromLibrary(trackID: daily.id))
        XCTAssertTrue(model.episodeSpeedOverrideRows.isEmpty)
        XCTAssertTrue(store.loadEpisodeSpeedOverrides().isEmpty)
    }
}
