import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

final class StubWaveformReader: WaveformReading, @unchecked Sendable {
    var overviews: [String: WaveformOverview] = [:]
    var errors: [String: WaveformError] = [:]
    private let lock = NSLock()
    private var calls: [String] = []

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls.count
    }

    func overview(for url: URL) async throws -> WaveformOverview {
        lock.lock()
        calls.append(url.path)
        lock.unlock()
        if let error = errors[url.path] {
            throw error
        }
        if let overview = overviews[url.path] {
            return overview
        }
        throw WaveformError.unreadableFile
    }
}

@MainActor
final class PlayerViewModelWaveformTests: XCTestCase {
    private var reader: StubWaveformReader!
    private var store: InMemoryWaveformPreferencesStore!
    private var episode: AudioTrack!
    private var nextEpisode: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        reader = StubWaveformReader()
        store = InMemoryWaveformPreferencesStore()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", artist: "Host", duration: 600, kind: .podcast)
        nextEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/next.m4a"), title: "Next", duration: 600, kind: .podcast)
        var peaks = Array(repeating: Float(0.2), count: 100)
        for index in 40..<50 {
            peaks[index] = 0.9
        }
        reader.overviews[episode.url.path] = WaveformOverview(duration: 600, peaks: peaks)
        reader.overviews[nextEpisode.url.path] = WaveformOverview(duration: 600, peaks: Array(repeating: 0, count: 80))
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, nextEpisode], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        return PlayerViewModel(
            library: [episode, nextEpisode],
            controller: controller,
            chapters: [Chapter(trackID: episode.id, title: "Interview", startTime: 120)],
            waveformPreferencesStore: store,
            waveformReader: reader
        )
    }

    func testWaveformIsShownForTheWholeTrackByDefault() {
        XCTAssertTrue(model.showsWaveformOverview)
        XCTAssertTrue(model.showsWaveformMarkers)
        XCTAssertEqual(model.waveformZoom, .entireTrack)
        XCTAssertEqual(model.waveformVisibilityButtonTitle, "Hide Waveform")
        XCTAssertEqual(model.waveformStatusText, "Waveform is not ready yet")
    }

    func testRefreshLoadsTheCurrentTrackWaveform() async {
        model.playFromLibrary(trackID: episode.id)
        await model.refreshCurrentTrackWaveform()
        XCTAssertEqual(model.displayedWaveform?.duration, 600)
        XCTAssertEqual(model.displayedWaveformPeaks.count, 180)
        XCTAssertEqual(model.waveformStatusText, "Waveform of Episode")
        XCTAssertFalse(model.isWaveformLoading)
        XCTAssertTrue(model.canSeekOnWaveform)
    }

    func testSilentTrackSaysTheWaveformIsSilent() async {
        model.playFromLibrary(trackID: nextEpisode.id)
        await model.refreshCurrentTrackWaveform()
        XCTAssertEqual(model.waveformStatusText, "Next is silent across the waveform")
    }

    func testMissingFileReportsThatTheWaveformCannotBeDrawn() async {
        reader.errors[episode.url.path] = .missingFile
        reader.overviews[episode.url.path] = nil
        model.playFromLibrary(trackID: episode.id)
        await model.refreshCurrentTrackWaveform()
        XCTAssertNil(model.displayedWaveform)
        XCTAssertEqual(model.waveformErrorText, "The audio file is missing, so its waveform cannot be drawn")
        XCTAssertFalse(model.canSeekOnWaveform)
    }

    func testClickingTheWaveformSeeksInsideTheVisibleRange() async {
        model.playFromLibrary(trackID: episode.id)
        await model.refreshCurrentTrackWaveform()
        XCTAssertTrue(model.seekWaveform(toFraction: 0.5))
        XCTAssertEqual(model.currentTime, 150, accuracy: 0.01)
        XCTAssertEqual(model.waveformSeekStatus, "Jumped to 2:30 on the waveform")
    }

    func testZoomedClickSeeksInsideTheZoomedWindow() async {
        model.playFromLibrary(trackID: episode.id)
        await model.refreshCurrentTrackWaveform()
        model.seek(to: 150)
        model.setWaveformZoom(.twoMinutes)
        XCTAssertEqual(model.waveformVisibleRange.start, 90, accuracy: 0.01)
        XCTAssertEqual(model.waveformVisibleRange.end, 210, accuracy: 0.01)
        XCTAssertEqual(model.waveformStatusText, "Waveform of Episode from 1:30 to 3:30")
        XCTAssertTrue(model.seekWaveform(toFraction: 0.5))
        XCTAssertEqual(model.currentTime, 150, accuracy: 0.01)
    }

    func testHoverReportsTheTimeUnderThePointer() async {
        model.playFromLibrary(trackID: episode.id)
        await model.refreshCurrentTrackWaveform()
        model.setWaveformHoverFraction(0.25)
        XCTAssertEqual(model.waveformHoverTimeText, "1:15")
        model.setWaveformHoverFraction(nil)
        XCTAssertNil(model.waveformHoverTimeText)
    }

    func testMarkersIncludeChaptersAndBookmarksOfTheCurrentTrack() async {
        model.playFromLibrary(trackID: episode.id)
        await model.refreshCurrentTrackWaveform()
        model.addBookmark(forTrackID: episode.id, at: 180, title: "Quote")
        XCTAssertEqual(model.waveformMarkers.map(\.title), ["Interview", "Quote"])
        model.setShowsWaveformMarkers(false)
        XCTAssertTrue(model.waveformMarkers.isEmpty)
        XCTAssertEqual(model.waveformMarkerButtonTitle, "Show Markers")
    }

    func testHidingTheWaveformClearsTheDrawingAndSavesTheChoice() async {
        model.playFromLibrary(trackID: episode.id)
        await model.refreshCurrentTrackWaveform()
        model.toggleShowsWaveformOverview()
        XCTAssertFalse(model.showsWaveformOverview)
        XCTAssertNil(model.displayedWaveform)
        XCTAssertEqual(model.waveformStatusText, "Waveform is hidden")
        XCTAssertEqual(model.waveformVisibilityButtonTitle, "Show Waveform")
        XCTAssertEqual(store.loadWaveformPreferences().showsWaveform, false)
    }

    func testSavedZoomAndMarkerChoicesAreRestored() {
        store.saveWaveformPreferences(WaveformPreferences(showsWaveform: true, zoom: .thirtySeconds, showsMarkers: false))
        let restored = makeModel()
        XCTAssertEqual(restored.waveformZoom, .thirtySeconds)
        XCTAssertFalse(restored.showsWaveformMarkers)
    }

    func testSwitchingTracksLoadsTheNextWaveform() async {
        model.playFromLibrary(trackID: episode.id)
        await model.refreshCurrentTrackWaveform()
        model.playFromLibrary(trackID: nextEpisode.id)
        XCTAssertNil(model.displayedWaveform)
        await model.refreshCurrentTrackWaveform()
        XCTAssertEqual(model.currentWaveformTrackID, nextEpisode.id)
        XCTAssertEqual(model.waveformStatusText, "Next is silent across the waveform")
    }

    func testCachedWaveformIsNotReadAgain() async {
        model.playFromLibrary(trackID: episode.id)
        await model.refreshCurrentTrackWaveform()
        let calls = reader.callCount
        await model.refreshCurrentTrackWaveform()
        XCTAssertEqual(reader.callCount, calls)
        await model.reloadCurrentTrackWaveform()
        XCTAssertEqual(reader.callCount, calls + 1)
    }
}

