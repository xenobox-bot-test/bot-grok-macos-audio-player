import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ListeningStatusStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = 600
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
final class PlayerViewModelListeningStatusTests: XCTestCase {
    private var engine: ListeningStatusStubEngine!
    private var store: InMemoryLibraryStore!
    private var resumeStore: InMemoryResumePositionStore!
    private var song: AudioTrack!
    private var episode: AudioTrack!
    private var news: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = ListeningStatusStubEngine()
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 600, kind: .music)
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/ep.m4a"), title: "Episode", artist: "Host", duration: 600, kind: .podcast)
        news = AudioTrack(url: URL(fileURLWithPath: "/lib/news.m4a"), title: "News", duration: 600, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [song, episode, news])
        resumeStore = InMemoryResumePositionStore()
        model = makeModel()
    }

    private func makeModel(store: InMemoryLibraryStore? = nil, queue: [AudioTrack]? = nil) -> PlayerViewModel {
        let tracks = queue ?? [song!, episode!, news!]
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks.first?.id),
            engine: engine,
            resumeStore: resumeStore
        )
        return PlayerViewModel(library: [song, episode, news], controller: controller, libraryStore: store ?? self.store)
    }

    func testNewTracksAreUnplayedWithoutBadge() {
        XCTAssertEqual(model.listeningStatus(for: song.id), .unplayed)
        XCTAssertNil(model.listeningStatusBadgeText(for: song.id))
        XCTAssertNil(model.listeningStatusBadgeSystemImage(for: song.id))
        XCTAssertEqual(model.listeningStatusCount(.unplayed), 3)
        XCTAssertEqual(model.unplayedSectionTitle, "Unplayed (3)")
        XCTAssertEqual(model.inProgressSectionTitle, "In Progress")
    }

    func testPlayingTrackMarksItInProgressAndPersists() {
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertEqual(model.listeningStatus(for: episode.id), .inProgress)
        XCTAssertEqual(model.listeningStatus(for: song.id), .unplayed)
        XCTAssertEqual(store.loadListeningStatuses(), [ListeningStatusRecord(trackID: episode.id, status: .inProgress)])
        XCTAssertEqual(model.inProgressSectionTitle, "In Progress (1)")
        XCTAssertEqual(model.unplayedSectionTitle, "Unplayed (2)")
    }

    func testPlayButtonOnLoadedQueueTrackMarksItInProgress() {
        model.selectQueueTrack(id: news.id)
        XCTAssertEqual(model.listeningStatus(for: news.id), .unplayed)
        model.togglePlayPause()
        XCTAssertEqual(model.listeningStatus(for: news.id), .inProgress)
    }

    func testPausingAndStoppingKeepsTrackInProgress() {
        model.playFromLibrary(trackID: song.id)
        model.togglePlayPause()
        XCTAssertEqual(model.listeningStatus(for: song.id), .inProgress)
        model.togglePlayPause()
        model.stop()
        XCTAssertEqual(model.listeningStatus(for: song.id), .inProgress)
    }

    func testFinishingTrackMarksItPlayed() {
        model.playFromLibrary(trackID: song.id)
        model.controller.trackDidFinish()
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.listeningStatus(for: song.id), .played)
        XCTAssertEqual(model.listeningStatusBadgeText(for: song.id), "Played")
        XCTAssertEqual(store.loadListeningStatuses(), [ListeningStatusRecord(trackID: song.id, status: .played)])
    }

    func testFinishingTrackIsRecordedOnNextViewModelAction() {
        model.playFromLibrary(trackID: song.id)
        model.controller.trackDidFinish()
        model.select(section: .allTracks)
        XCTAssertEqual(model.listeningStatus(for: song.id), .played)
    }

    func testAdvancingToNextTrackMarksPreviousTrackInProgressOnly() {
        model.playFromLibrary(trackID: song.id)
        model.next()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.listeningStatus(for: song.id), .inProgress)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .inProgress)
    }

    func testReplayingPlayedTrackKeepsItPlayed() {
        model.markPlayed(trackID: song.id)
        model.playFromLibrary(trackID: song.id)
        XCTAssertEqual(model.listeningStatus(for: song.id), .played)
    }

    func testInProgressBadgeShowsRemainingTimeFromCurrentPosition() {
        model.playFromLibrary(trackID: song.id)
        model.seek(to: 120)
        XCTAssertEqual(model.listeningStatusBadgeText(for: song.id), "8 min left")
        XCTAssertEqual(model.listeningStatusBadgeSystemImage(for: song.id), "circle.lefthalf.filled")
    }

    func testInProgressBadgeShowsRemainingTimeFromSavedResumePosition() {
        model.markPlayed(trackID: episode.id)
        model.markUnplayed(trackID: episode.id)
        resumeStore.save(position: 150, duration: 600, for: episode.id)
        model.playFromLibrary(trackID: episode.id)
        model.playFromLibrary(trackID: song.id)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .inProgress)
        XCTAssertEqual(model.listeningStatusBadgeText(for: episode.id), "7 min left")
    }

    func testMarkPlayedSetsPlayedClearsResumeAndPersists() {
        resumeStore.save(position: 200, duration: 600, for: news.id)
        XCTAssertTrue(model.canMarkPlayed(trackID: news.id))
        XCTAssertTrue(model.markPlayed(trackID: news.id))
        XCTAssertEqual(model.listeningStatus(for: news.id), .played)
        XCTAssertNil(resumeStore.position(for: news.id))
        XCTAssertEqual(store.loadListeningStatuses(), [ListeningStatusRecord(trackID: news.id, status: .played)])
        XCTAssertFalse(model.canMarkPlayed(trackID: news.id))
        XCTAssertFalse(model.markPlayed(trackID: news.id))
        XCTAssertTrue(model.canMarkUnplayed(trackID: news.id))
    }

    func testMarkUnplayedClearsStatusAndResumePosition() {
        model.playFromLibrary(trackID: episode.id)
        resumeStore.save(position: 90, duration: 600, for: episode.id)
        XCTAssertTrue(model.markUnplayed(trackID: episode.id))
        XCTAssertEqual(model.listeningStatus(for: episode.id), .unplayed)
        XCTAssertNil(resumeStore.position(for: episode.id))
        XCTAssertTrue(store.loadListeningStatuses().isEmpty)
        XCTAssertFalse(model.canMarkUnplayed(trackID: episode.id))
        XCTAssertFalse(model.markUnplayed(trackID: episode.id))
    }

    func testMarkingUnknownTrackIsRejected() {
        let unknown = UUID()
        XCTAssertFalse(model.markPlayed(trackID: unknown))
        XCTAssertFalse(model.markUnplayed(trackID: unknown))
        XCTAssertFalse(model.canMarkPlayed(trackID: unknown))
        XCTAssertFalse(model.canMarkUnplayed(trackID: unknown))
    }

    func testMarkedUnplayedTrackBecomesInProgressWhenPlayedAgain() {
        model.markPlayed(trackID: song.id)
        model.markUnplayed(trackID: song.id)
        model.playFromLibrary(trackID: song.id)
        XCTAssertEqual(model.listeningStatus(for: song.id), .inProgress)
    }

    func testStatusesReloadFromStoreInNewViewModel() {
        model.markPlayed(trackID: song.id)
        model.playFromLibrary(trackID: episode.id)
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.listeningStatus(for: song.id), .played)
        XCTAssertEqual(reloaded.listeningStatus(for: episode.id), .inProgress)
        XCTAssertEqual(reloaded.listeningStatus(for: news.id), .unplayed)
    }

    func testReloadLibraryFromStoreRestoresListeningStatuses() {
        let other = InMemoryLibraryStore(
            tracks: [song, episode, news],
            listeningStatuses: [ListeningStatusRecord(trackID: news.id, status: .played)]
        )
        model = makeModel(store: other)
        XCTAssertEqual(model.listeningStatus(for: news.id), .played)
        other.saveListeningStatuses([ListeningStatusRecord(trackID: episode.id, status: .inProgress)])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertEqual(model.listeningStatus(for: news.id), .unplayed)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .inProgress)
    }

    func testUnplayedAndInProgressSectionsListMatchingTracks() {
        model.markPlayed(trackID: song.id)
        model.playFromLibrary(trackID: episode.id)
        model.select(section: .unplayed)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["News"])
        model.select(section: .inProgress)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode"])
    }

    func testUnplayedSectionIncludesQueueOnlyTracks() {
        let queueOnly = AudioTrack(url: URL(fileURLWithPath: "/queue/bonus.m4a"), title: "Bonus", duration: 600, kind: .podcast)
        model.enqueue(queueOnly)
        model.select(section: .unplayed)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song", "Episode", "News", "Bonus"])
        XCTAssertTrue(model.markPlayed(trackID: queueOnly.id))
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song", "Episode", "News"])
    }

    func testListeningStatusFilterNarrowsVisibleTracks() {
        model.markPlayed(trackID: song.id)
        model.playFromLibrary(trackID: episode.id)
        model.listeningStatusFilter = .played
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song"])
        model.listeningStatusFilter = .inProgress
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode"])
        model.listeningStatusFilter = .unplayed
        XCTAssertEqual(model.visibleTracks.map(\.title), ["News"])
        XCTAssertTrue(model.isListeningStatusFilterActive)
        XCTAssertTrue(model.resetListeningStatusFilter())
        XCTAssertFalse(model.resetListeningStatusFilter())
        XCTAssertEqual(model.visibleTracks.count, 3)
    }

    func testListeningStatusFilterCombinesWithSearch() {
        model.markPlayed(trackID: episode.id)
        model.markPlayed(trackID: song.id)
        model.listeningStatusFilter = .played
        model.searchText = "episode"
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode"])
    }

    func testFilterTitlesShowCountsForCurrentSection() {
        model.markPlayed(trackID: song.id)
        model.playFromLibrary(trackID: episode.id)
        XCTAssertEqual(model.listeningStatusFilterTitle(.all), "All")
        XCTAssertEqual(model.listeningStatusFilterTitle(.unplayed), "Unplayed (1)")
        XCTAssertEqual(model.listeningStatusFilterTitle(.inProgress), "In Progress (1)")
        XCTAssertEqual(model.listeningStatusFilterTitle(.played), "Played (1)")
        model.select(section: .podcasts)
        XCTAssertEqual(model.listeningStatusFilterTitle(.played), "Played (0)")
        XCTAssertEqual(model.listeningStatusFilterTitle(.unplayed), "Unplayed (1)")
    }

    func testEmptyTextExplainsListeningStatusFilterWithNoMatches() {
        model.listeningStatusFilter = .played
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "No played tracks")
        model.listeningStatusFilter = .inProgress
        XCTAssertEqual(model.emptyTrackListText, "No in progress tracks")
    }

    func testEmptyTextForUnplayedAndInProgressSections() {
        model.markPlayed(trackID: song.id)
        model.markPlayed(trackID: episode.id)
        model.markPlayed(trackID: news.id)
        model.select(section: .unplayed)
        XCTAssertEqual(model.emptyTrackListText, "No unplayed tracks")
        model.select(section: .inProgress)
        XCTAssertEqual(model.emptyTrackListText, "No tracks in progress")
    }

    func testMarkVisibleTracksPlayedMarksOnlyShownTracks() {
        model.playFromLibrary(trackID: episode.id)
        model.listeningStatusFilter = .unplayed
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song", "News"])
        XCTAssertTrue(model.canMarkVisibleTracksPlayed)
        XCTAssertEqual(model.markVisibleTracksPlayed(), 2)
        XCTAssertEqual(model.listeningStatus(for: song.id), .played)
        XCTAssertEqual(model.listeningStatus(for: news.id), .played)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .inProgress)
        XCTAssertEqual(model.markVisibleTracksPlayed(), 0)
    }

    func testMarkVisibleTracksPlayedIsUnavailableWhenEveryTrackIsPlayed() {
        XCTAssertTrue(model.canMarkVisibleTracksPlayed)
        model.markVisibleTracksPlayed()
        XCTAssertFalse(model.canMarkVisibleTracksPlayed)
        XCTAssertEqual(model.listeningStatusCount(.played), 3)
    }

    func testRemovingTrackFromLibraryDropsItsListeningStatus() {
        model.markPlayed(trackID: news.id)
        model.removeFromQueue(trackID: news.id)
        XCTAssertTrue(model.removeFromLibrary(trackID: news.id))
        XCTAssertTrue(store.loadListeningStatuses().isEmpty)
        XCTAssertEqual(model.listeningStatus(for: news.id), .unplayed)
    }

    func testRemovingTrackFromLibraryKeepsStatusWhileItStaysInQueue() {
        model.markPlayed(trackID: news.id)
        XCTAssertTrue(model.removeFromLibrary(trackID: news.id))
        XCTAssertEqual(model.listeningStatus(for: news.id), .played)
    }

    func testMarkPlayedOnPausedTrackKeepsResumeClearedAfterStop() {
        model.playFromLibrary(trackID: song.id)
        model.seek(to: 200)
        model.togglePlayPause()
        XCTAssertEqual(resumeStore.position(for: song.id), 200)
        XCTAssertTrue(model.markPlayed(trackID: song.id))
        XCTAssertNil(resumeStore.position(for: song.id))
        model.stop()
        XCTAssertEqual(model.listeningStatus(for: song.id), .played)
        XCTAssertNil(resumeStore.position(for: song.id))
    }

    func testMarkUnplayedOnPausedTrackKeepsResumeClearedAfterSeekAndQuitSave() {
        model.playFromLibrary(trackID: episode.id)
        model.seek(to: 180)
        model.togglePlayPause()
        XCTAssertTrue(model.markUnplayed(trackID: episode.id))
        model.seek(to: 240)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .unplayed)
        XCTAssertNil(resumeStore.position(for: episode.id))
        model.saveResumePosition()
        XCTAssertNil(resumeStore.position(for: episode.id))
    }

    func testMarkVisibleTracksPlayedKeepsResumeClearedWhenCurrentTrackStops() {
        model.playFromLibrary(trackID: news.id)
        model.seek(to: 150)
        model.togglePlayPause()
        XCTAssertEqual(resumeStore.position(for: news.id), 150)
        XCTAssertGreaterThan(model.markVisibleTracksPlayed(), 0)
        model.stop()
        XCTAssertEqual(model.listeningStatus(for: news.id), .played)
        XCTAssertNil(resumeStore.position(for: news.id))
    }

    func testPlayingMarkedTrackAgainSavesResumePositionOnPause() {
        model.playFromLibrary(trackID: song.id)
        model.seek(to: 200)
        model.togglePlayPause()
        XCTAssertTrue(model.markPlayed(trackID: song.id))
        model.stop()
        XCTAssertNil(resumeStore.position(for: song.id))
        XCTAssertTrue(model.playFromLibrary(trackID: song.id))
        model.seek(to: 90)
        model.togglePlayPause()
        XCTAssertEqual(resumeStore.position(for: song.id), 90)
    }

    func testMarkedUnplayedTrackThatKeepsPlayingStaysUnplayedAndDropsResumeOnPause() {
        model.playFromLibrary(trackID: episode.id)
        model.seek(to: 120)
        XCTAssertTrue(model.markUnplayed(trackID: episode.id))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .unplayed)
        model.togglePlayPause()
        XCTAssertEqual(model.listeningStatus(for: episode.id), .unplayed)
        XCTAssertNil(resumeStore.position(for: episode.id))
    }
}
