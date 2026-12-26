import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerLibraryTranscriptSearchTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    private let vtt = """
    WEBVTT

    00:00:01.000 --> 00:00:04.000
    Welcome back to the show

    00:01:05.000 --> 00:01:09.000
    Today we talk about sleep

    00:01:12.000 --> 00:01:15.000
    Sleep helps memory

    00:01:18.000 --> 00:01:21.000
    Thanks for listening
    """

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mini-player-transcript-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Episode.vtt"))
        episode = AudioTrack(url: directory.appendingPathComponent("Episode.mp3"), title: "Episode", duration: 300, kind: .podcast)
        plain = AudioTrack(url: directory.appendingPathComponent("Plain.mp3"), title: "Plain", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        model = PlayerViewModel(library: [episode, plain], controller: controller)
        model.selectQueueTrack(id: episode.id)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeOtherTranscript() throws {
        let text = """
        WEBVTT

        00:00:20.000 --> 00:00:25.000
        Another episode about sleep
        """
        try Data(text.utf8).write(to: directory.appendingPathComponent("Plain.vtt"))
    }

    func testSearchFindsLinesInMultipleEpisodesAndPutsCurrentEpisodeFirst() throws {
        try writeOtherTranscript()
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        model.miniPlayerLibraryTranscriptQuery = "sleep"
        XCTAssertTrue(model.runMiniPlayerLibraryTranscriptSearch())
        let result = try XCTUnwrap(model.miniPlayerLibraryTranscriptResult)
        XCTAssertEqual(result.hits.map(\.trackID), [plain.id, episode.id, episode.id])
        XCTAssertEqual(result.totalMatches, 3)
        XCTAssertEqual(model.miniPlayerLibraryTranscriptPreferences.recentSearches, ["sleep"])
    }

    func testAsyncSearchCompletesAndCancellationDiscardsResults() async throws {
        model.miniPlayerLibraryTranscriptQuery = "memory"
        model.startMiniPlayerLibraryTranscriptSearch()
        XCTAssertTrue(model.miniPlayerLibraryTranscriptIsSearching)
        await model.waitForMiniPlayerLibraryTranscriptSearch()
        XCTAssertFalse(model.miniPlayerLibraryTranscriptIsSearching)
        XCTAssertEqual(model.miniPlayerLibraryTranscriptResult?.hits.count, 1)

        model.miniPlayerLibraryTranscriptQuery = "welcome"
        model.startMiniPlayerLibraryTranscriptSearch()
        model.cancelMiniPlayerLibraryTranscriptSearch()
        await model.waitForMiniPlayerLibraryTranscriptSearch()
        XCTAssertNil(model.miniPlayerLibraryTranscriptResult)
        XCTAssertFalse(model.miniPlayerLibraryTranscriptIsSearching)
        XCTAssertEqual(model.miniPlayerLibraryTranscriptStatus, "Search cancelled")
        XCTAssertEqual(model.miniPlayerLibraryTranscriptPreferences.recentSearches, ["memory"])
    }

    func testScopeAndModeChangesClearResultsAndLimitTheSearch() throws {
        try writeOtherTranscript()
        let outside = AudioTrack(url: directory.appendingPathComponent("Outside.mp3"), title: "Outside", duration: 100, kind: .podcast)
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Outside.vtt"))
        let custom = PlayerViewModel(
            library: [episode, plain, outside],
            controller: PlaybackController(playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        custom.selectQueueTrack(id: episode.id)
        custom.miniPlayerLibraryTranscriptQuery = "sleep"
        XCTAssertTrue(custom.runMiniPlayerLibraryTranscriptSearch())
        XCTAssertEqual(custom.miniPlayerLibraryTranscriptResult?.totalMatches, 5)
        custom.setMiniPlayerLibraryTranscriptScope(.queue)
        XCTAssertNil(custom.miniPlayerLibraryTranscriptResult)
        XCTAssertTrue(custom.runMiniPlayerLibraryTranscriptSearch())
        XCTAssertEqual(custom.miniPlayerLibraryTranscriptResult?.totalMatches, 3)
        custom.setMiniPlayerLibraryTranscriptScope(.currentShow)
        XCTAssertEqual(custom.miniPlayerLibraryTranscriptSources.map(\.trackID), [episode.id])
        custom.miniPlayerLibraryTranscriptQuery = "memory sleep"
        custom.setMiniPlayerLibraryTranscriptMode(.exactPhrase)
        XCTAssertTrue(custom.runMiniPlayerLibraryTranscriptSearch())
        XCTAssertEqual(custom.miniPlayerLibraryTranscriptResult?.totalMatches, 0)
    }

    func testOpenResultAndReturnToOriginalPosition() throws {
        try writeOtherTranscript()
        XCTAssertTrue(model.seek(to: 30))
        model.miniPlayerLibraryTranscriptQuery = "another"
        XCTAssertTrue(model.runMiniPlayerLibraryTranscriptSearch())
        let hit = try XCTUnwrap(model.miniPlayerLibraryTranscriptResult?.hits.first)
        XCTAssertTrue(model.openMiniPlayerLibraryTranscriptHit(hit))
        XCTAssertEqual(model.currentTrack?.id, plain.id)
        XCTAssertEqual(model.currentTime, 20, accuracy: 0.01)
        XCTAssertTrue(model.canReturnFromMiniPlayerLibraryTranscriptSearch)

        model.miniPlayerLibraryTranscriptQuery = "welcome"
        XCTAssertTrue(model.runMiniPlayerLibraryTranscriptSearch())
        let second = try XCTUnwrap(model.miniPlayerLibraryTranscriptResult?.hits.first)
        XCTAssertTrue(model.openMiniPlayerLibraryTranscriptHit(second))
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertEqual(model.currentTime, 1, accuracy: 0.01)

        XCTAssertTrue(model.returnFromMiniPlayerLibraryTranscriptSearch())
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertEqual(model.currentTime, 30, accuracy: 0.01)
        XCTAssertFalse(model.canReturnFromMiniPlayerLibraryTranscriptSearch)
    }

    func testChangedTranscriptAndRemovedEpisodeCannotBeOpened() throws {
        try writeOtherTranscript()
        model.miniPlayerLibraryTranscriptQuery = "another"
        XCTAssertTrue(model.runMiniPlayerLibraryTranscriptSearch())
        let hit = try XCTUnwrap(model.miniPlayerLibraryTranscriptResult?.hits.first)
        try FileManager.default.removeItem(at: directory.appendingPathComponent("Plain.vtt"))
        XCTAssertFalse(model.openMiniPlayerLibraryTranscriptHit(hit))
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertEqual(model.miniPlayerLibraryTranscriptError, "This transcript changed or could not be read. Search again to refresh the results")

        let removed = MiniPlayerLibraryTranscriptHit(
            trackID: UUID(), episodeTitle: "Removed", cue: hit.cue, previousText: nil, nextText: nil
        )
        XCTAssertFalse(model.openMiniPlayerLibraryTranscriptHit(removed))
        XCTAssertEqual(model.miniPlayerLibraryTranscriptError, "This episode is no longer in the library")
    }

    func testUnreadableTranscriptIsReportedAndRefreshFindsRestoredFile() throws {
        let url = directory.appendingPathComponent("Plain.vtt")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        model.miniPlayerLibraryTranscriptQuery = "sleep"
        XCTAssertTrue(model.runMiniPlayerLibraryTranscriptSearch())
        XCTAssertEqual(model.miniPlayerLibraryTranscriptResult?.unreadableEpisodes, ["Plain"])
        try FileManager.default.removeItem(at: url)
        try writeOtherTranscript()
        XCTAssertTrue(model.runMiniPlayerLibraryTranscriptSearch())
        XCTAssertEqual(model.miniPlayerLibraryTranscriptResult?.unreadableEpisodes, [])
        XCTAssertEqual(model.miniPlayerLibraryTranscriptResult?.totalMatches, 3)
    }

    func testPreferencesPersistAndCorruptPreferencesShowWarning() throws {
        let store = MiniPlayerJSONFileStore<MiniPlayerLibraryTranscriptPreferences>(
            fileURL: directory.appendingPathComponent("search.json")
        )
        model.attachMiniPlayerLibraryTranscriptStore(store)
        model.setMiniPlayerLibraryTranscriptScope(.queue)
        model.setMiniPlayerLibraryTranscriptMode(.exactPhrase)
        model.miniPlayerLibraryTranscriptQuery = "sleep helps"
        XCTAssertTrue(model.runMiniPlayerLibraryTranscriptSearch())

        let restored = PlayerViewModel(
            library: [episode],
            controller: PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        restored.attachMiniPlayerLibraryTranscriptStore(store)
        XCTAssertEqual(restored.miniPlayerLibraryTranscriptPreferences.scope, .queue)
        XCTAssertEqual(restored.miniPlayerLibraryTranscriptPreferences.mode, .exactPhrase)
        XCTAssertEqual(restored.miniPlayerLibraryTranscriptPreferences.recentSearches, ["sleep helps"])
        restored.removeMiniPlayerLibraryTranscriptRecentSearch(nil)
        XCTAssertEqual(try store.load()?.recentSearches, [])

        try Data("broken".utf8).write(to: store.fileURL)
        restored.attachMiniPlayerLibraryTranscriptStore(store)
        XCTAssertNotNil(restored.miniPlayerLibraryTranscriptWarning)
        XCTAssertEqual(restored.miniPlayerLibraryTranscriptPreferences, MiniPlayerLibraryTranscriptPreferences())
    }

    func testInvalidSearchAndSavingPreferencesFailure() throws {
        model.miniPlayerLibraryTranscriptQuery = "s"
        XCTAssertFalse(model.canRunMiniPlayerLibraryTranscriptSearch)
        XCTAssertFalse(model.runMiniPlayerLibraryTranscriptSearch())
        XCTAssertEqual(model.miniPlayerLibraryTranscriptError, MiniPlayerLibraryTranscriptError.queryTooShort.localizedDescription)

        let blocker = directory.appendingPathComponent("blocker")
        try Data().write(to: blocker)
        model.miniPlayerLibraryTranscriptStore = MiniPlayerJSONFileStore(fileURL: blocker.appendingPathComponent("search.json"))
        model.miniPlayerLibraryTranscriptQuery = "sleep"
        XCTAssertTrue(model.runMiniPlayerLibraryTranscriptSearch())
        XCTAssertNotNil(model.miniPlayerLibraryTranscriptWarning)
        XCTAssertEqual(model.miniPlayerLibraryTranscriptResult?.totalMatches, 2)

        let empty = PlayerViewModel(library: [], controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()))
        empty.miniPlayerLibraryTranscriptQuery = "sleep"
        XCTAssertFalse(empty.runMiniPlayerLibraryTranscriptSearch())
        XCTAssertEqual(empty.miniPlayerLibraryTranscriptError, MiniPlayerLibraryTranscriptError.noEpisodes.localizedDescription)
    }

    func testCopyResultsAndMakeFlashcardFromAnotherEpisode() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("library-transcript-\(UUID().uuidString)"))
        XCTAssertFalse(model.copyMiniPlayerLibraryTranscriptResults(to: board))
        try writeOtherTranscript()
        model.miniPlayerLibraryTranscriptQuery = "another"
        XCTAssertTrue(model.runMiniPlayerLibraryTranscriptSearch())
        XCTAssertTrue(model.copyMiniPlayerLibraryTranscriptResults(to: board))
        XCTAssertEqual(board.string(forType: .string), "Plain\n[0:20] Another episode about sleep")
        let hit = try XCTUnwrap(model.miniPlayerLibraryTranscriptResult?.hits.first)
        XCTAssertTrue(model.makeMiniPlayerFlashcard(from: hit))
        XCTAssertEqual(model.miniPlayerFlashcardDraft?.trackID, plain.id)
        XCTAssertTrue(model.saveMiniPlayerFlashcardDraft())
        XCTAssertEqual(model.miniPlayerFlashcardDeck.cards.first?.answer, "Another episode about sleep")
        XCTAssertEqual(model.currentTrack?.id, episode.id)
    }
}
