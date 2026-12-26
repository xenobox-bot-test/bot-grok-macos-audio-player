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
}
