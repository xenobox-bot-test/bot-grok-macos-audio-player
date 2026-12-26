import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelCommandPaletteTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makeModel(tracks: [AudioTrack], store: (any LibraryStore)? = nil) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: tracks,
            controller: controller,
            libraryStore: store ?? InMemoryLibraryStore(tracks: tracks)
        )
    }

    func testFuzzySearchExecuteSheetAndPlayTrack() throws {
        let track = AudioTrack(
            url: tempDir.appendingPathComponent("mac-audio.mp3"),
            title: "CoreAudio Deep Dive",
            album: "Mac Dev Show",
            duration: 1800,
            kind: .podcast
        )
        let model = makeModel(tracks: [track])

        model.presentCommandPalette()
        XCTAssertTrue(model.isCommandPalettePresented)

        model.commandPaletteQuery = "fact"
        XCTAssertTrue(model.executeTopCommandPaletteMatch())
        XCTAssertFalse(model.isCommandPalettePresented)
        XCTAssertTrue(model.isEpisodeResearchPresented)
        XCTAssertEqual(model.commandPaletteStats.totalExecutions, 1)

        model.presentCommandPalette()
        model.commandPaletteQuery = "CoreAudio"
        XCTAssertTrue(model.executeTopCommandPaletteMatch())
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertEqual(model.commandPalettePreferences.recentQueries.first, "CoreAudio")
    }

    func testPinningFiltersHistoryClearAndPersistenceRoundTrip() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [], store: fileStore)

        XCTAssertEqual(model.commandPaletteButtonTitle, "Commands")
        XCTAssertTrue(model.togglePinCommandPaletteEntry(entryID: "action.openAudioEQ"))
        XCTAssertEqual(model.commandPaletteButtonTitle, "Commands (1)")
        XCTAssertEqual(model.pinnedCommandPaletteMatches.map(\.entry.id), ["action.openAudioEQ"])

        model.setCommandPaletteShowPinnedOnly(true)
        XCTAssertEqual(model.visibleCommandPaletteMatches.count, 1)
        XCTAssertTrue(model.executeTopCommandPaletteMatch())
        XCTAssertTrue(model.isAudioEQPresented)

        let json = try XCTUnwrap(model.exportCommandPaletteJSON())
        XCTAssertTrue(json.contains("action.openAudioEQ"))

        let reloadedModel = makeModel(tracks: [], store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(reloadedModel.commandPalettePreferences.pinnedEntryIDs, ["action.openAudioEQ"])
        XCTAssertTrue(reloadedModel.commandPalettePreferences.showPinnedOnly)

        reloadedModel.clearCommandPaletteHistory()
        XCTAssertEqual(reloadedModel.commandPaletteStats.totalExecutions, 0)

        XCTAssertFalse(reloadedModel.importCommandPaletteJSON("{bad"))
        XCTAssertNotNil(reloadedModel.commandPaletteErrorText)
        XCTAssertTrue(reloadedModel.importCommandPaletteJSON(json))
        XCTAssertEqual(reloadedModel.commandPaletteStats.totalExecutions, 1)
    }

    func testRemovingLibraryTrackPrunesPinnedAndUsageCommandPaletteEntries() {
        let storeURL = tempDir.appendingPathComponent("library-prune.json")
        let fileStore = FileLibraryStore(fileURL: storeURL)
        let keptTrack = AudioTrack(
            url: tempDir.appendingPathComponent("kept.mp3"),
            title: "Kept Episode",
            album: "Daily Pod",
            duration: 900,
            kind: .podcast
        )
        let removedTrack = AudioTrack(
            url: tempDir.appendingPathComponent("removed.mp3"),
            title: "Removed Episode",
            album: "Daily Pod",
            duration: 1200,
            kind: .podcast
        )
        let model = makeModel(tracks: [keptTrack, removedTrack], store: fileStore)
        let removedEntryID = CommandPaletteEngine.trackEntryID(for: removedTrack.id)
        let keptEntryID = CommandPaletteEngine.trackEntryID(for: keptTrack.id)

        XCTAssertTrue(model.togglePinCommandPaletteEntry(entryID: "action.openAudioEQ"))
        XCTAssertTrue(model.togglePinCommandPaletteEntry(entryID: removedEntryID))
        XCTAssertTrue(model.togglePinCommandPaletteEntry(entryID: keptEntryID))
        XCTAssertEqual(model.commandPaletteButtonTitle, "Commands (3)")

        model.commandPaletteQuery = "Removed Episode"
        XCTAssertTrue(model.executeTopCommandPaletteMatch())
        XCTAssertTrue(model.commandPalettePreferences.usageHistory.contains { $0.entryID == removedEntryID })

        XCTAssertTrue(model.removeFromLibrary(trackID: removedTrack.id))
        XCTAssertEqual(model.commandPaletteButtonTitle, "Commands (2)")
        XCTAssertEqual(model.commandPalettePreferences.pinnedEntryIDs, ["action.openAudioEQ", keptEntryID])
        XCTAssertFalse(model.commandPalettePreferences.usageHistory.contains { $0.entryID == removedEntryID })

        let reloaded = makeModel(tracks: [keptTrack], store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(reloaded.commandPalettePreferences.pinnedEntryIDs, ["action.openAudioEQ", keptEntryID])
        XCTAssertFalse(reloaded.commandPalettePreferences.usageHistory.contains { $0.entryID == removedEntryID })
    }

    func testImportJSONPrunesOrphanedTrackReferencesAndSanitizesMalformedData() {
        let keptTrack = AudioTrack(
            url: tempDir.appendingPathComponent("alive.mp3"),
            title: "Alive Episode",
            album: "Tech Pod",
            duration: 1500,
            kind: .podcast
        )
        let deletedTrackID = UUID()
        let model = makeModel(tracks: [keptTrack])

        let rawJSON = """
        {
          "includeLibraryTracks": true,
          "maxRecentHistory": 0,
          "pinnedEntryIDs": [
            "action.openAudioEQ",
            "\(CommandPaletteEngine.trackEntryID(for: keptTrack.id))",
            "\(CommandPaletteEngine.trackEntryID(for: deletedTrackID))"
          ],
          "recentQueries": ["alive", "ALIVE"],
          "showPinnedOnly": false,
          "usageHistory": [
            { "entryID": "action.openAudioEQ", "executionCount": 2, "lastExecutedAt": "2026-12-01T10:00:00Z" },
            { "entryID": "action.openAudioEQ", "executionCount": 3, "lastExecutedAt": "2026-12-02T10:00:00Z" },
            { "entryID": "\(CommandPaletteEngine.trackEntryID(for: deletedTrackID))", "executionCount": 10, "lastExecutedAt": "2026-12-03T10:00:00Z" }
          ]
        }
        """

        XCTAssertTrue(model.importCommandPaletteJSON(rawJSON))
        XCTAssertEqual(model.commandPaletteButtonTitle, "Commands (2)")
        XCTAssertEqual(
            model.commandPalettePreferences.pinnedEntryIDs,
            ["action.openAudioEQ", CommandPaletteEngine.trackEntryID(for: keptTrack.id)]
        )
        XCTAssertEqual(model.commandPalettePreferences.maxRecentHistory, 1)
        XCTAssertEqual(model.commandPaletteStats.totalExecutions, 5)
        XCTAssertEqual(model.commandPaletteStats.topEntryTitle, "Voice & Audio Equalizer")
        XCTAssertFalse(model.visibleCommandPaletteMatches.isEmpty)
    }
}
