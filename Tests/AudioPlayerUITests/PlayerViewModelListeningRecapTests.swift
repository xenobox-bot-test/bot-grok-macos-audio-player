import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelListeningRecapTests: XCTestCase {
    private var daily: AudioTrack!
    private var tech: AudioTrack!

    override func setUp() async throws {
        daily = AudioTrack(url: URL(fileURLWithPath: "/lib/daily.mp3"), title: "Daily 1", album: "Daily News", duration: 1800, kind: .podcast)
        tech = AudioTrack(url: URL(fileURLWithPath: "/lib/tech.mp3"), title: "Tech 1", album: "Tech Talk", duration: 900, kind: .podcast)
    }

    private func makeModel(store: any LibraryStore) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [daily, tech], controller: controller, libraryStore: store)
    }

    func testPreferencesPersistAndReportReflectsHistoryRatingsAndPlayback() {
        let now = Date()
        let store = InMemoryLibraryStore(
            tracks: [daily, tech],
            listeningHistory: [
                ListeningHistoryEntry(trackID: daily.id, playCount: 2, lastPlayedAt: now),
                ListeningHistoryEntry(trackID: tech.id, playCount: 1, lastPlayedAt: now)
            ],
            listeningStatuses: [
                ListeningStatusRecord(trackID: daily.id, status: .played)
            ],
            trackRatings: [
                TrackRating(trackID: daily.id, stars: 5)
            ]
        )
        let model = makeModel(store: store)
        model.presentListeningRecap()
        XCTAssertTrue(model.isListeningRecapPresented)

        let report = model.listeningRecapReport(now: now)
        XCTAssertEqual(report.uniqueEpisodesCount, 2)
        XCTAssertEqual(report.topShows.first?.showName, "Daily News")
        XCTAssertEqual(report.highlights.map(\.trackID), [daily.id])

        XCTAssertFalse(model.setListeningRecapTopShowLimit(0))
        XCTAssertNotNil(model.listeningRecapErrorText)
        XCTAssertTrue(model.setListeningRecapTopShowLimit(10))
        model.setListeningRecapPeriod(.allTime)
        model.setListeningRecapIncludeHighlightsInExport(false)

        let markdown = model.copyListeningRecapMarkdown(now: now)
        XCTAssertTrue(markdown.contains("# Listening Recap (All Time)"))
        XCTAssertFalse(markdown.contains("## Highlights"))

        XCTAssertTrue(model.playListeningRecapHighlight(trackID: daily.id))
        XCTAssertEqual(model.currentTrack?.id, daily.id)
        XCTAssertTrue(model.isPlaying)

        let reloaded = makeModel(store: store)
        XCTAssertEqual(reloaded.listeningRecapPreferences.period, .allTime)
        XCTAssertEqual(reloaded.listeningRecapPreferences.topShowLimit, 10)
        XCTAssertFalse(reloaded.listeningRecapPreferences.includeHighlightsInExport)
    }

    func testCorruptedFileStoreIsNotOverwrittenWhenSavingListeningRecapPreferences() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let corrupted = Data("{corrupted".utf8)
        try corrupted.write(to: fileURL)

        let fileStore = FileLibraryStore(fileURL: fileURL)
        _ = fileStore.loadLibrary()
        XCTAssertNotNil(fileStore.corruptionBackupURL)

        let model = makeModel(store: fileStore)
        model.setListeningRecapPeriod(.last7Days)
        XCTAssertEqual(try Data(contentsOf: fileURL), corrupted)
    }
}
