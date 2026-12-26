import XCTest
@testable import AudioPlayerCore

final class CommandPaletteTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testFuzzyScoringHierarchyAndNonMatch() throws {
        let exact = try XCTUnwrap(CommandPaletteEngine.fuzzyScore(query: "audio", target: "Audio"))
        let prefix = try XCTUnwrap(CommandPaletteEngine.fuzzyScore(query: "audio", target: "Audio Equalizer"))
        let wordBoundary = try XCTUnwrap(CommandPaletteEngine.fuzzyScore(query: "equal", target: "Voice & Audio Equalizer"))
        let substring = try XCTUnwrap(CommandPaletteEngine.fuzzyScore(query: "qual", target: "Voice & Audio Equalizer"))
        let subsequence = try XCTUnwrap(CommandPaletteEngine.fuzzyScore(query: "vae", target: "Voice & Audio Equalizer"))

        XCTAssertGreaterThan(exact, prefix)
        XCTAssertGreaterThan(prefix, wordBoundary)
        XCTAssertGreaterThan(wordBoundary, substring)
        XCTAssertGreaterThan(substring, subsequence)
        XCTAssertNil(CommandPaletteEngine.fuzzyScore(query: "zzz", target: "Audio Equalizer"))
    }

    func testSearchFiltersCategoryPinnedAndLibraryTracks() {
        let track = AudioTrack(
            url: tempDir.appendingPathComponent("swift-concurrency.mp3"),
            title: "Swift Concurrency Deep Dive",
            album: "Systems Pod",
            duration: 2400,
            kind: .podcast
        )
        let trackEntries = CommandPaletteEngine.trackEntries(from: [track])

        var prefs = CommandPalettePreferences.standard
        let allMatches = CommandPaletteEngine.search(query: "concurrency", trackEntries: trackEntries, preferences: prefs)
        XCTAssertEqual(allMatches.first?.entry.trackID, track.id)

        prefs.includeLibraryTracks = false
        let withoutTracks = CommandPaletteEngine.search(query: "concurrency", trackEntries: trackEntries, preferences: prefs)
        XCTAssertTrue(withoutTracks.isEmpty)

        prefs.includeLibraryTracks = true
        prefs.selectedCategory = .diagnostics
        let diagMatches = CommandPaletteEngine.search(query: "", trackEntries: trackEntries, preferences: prefs)
        XCTAssertFalse(diagMatches.isEmpty)
        XCTAssertTrue(diagMatches.allSatisfy { $0.entry.category == .diagnostics })
    }

    func testPinToggleLimitAndBoostOrdering() throws {
        var prefs = CommandPalettePreferences.standard
        for entry in CommandPaletteEngine.builtInEntries.prefix(CommandPaletteEngine.maxPinnedEntries) {
            prefs = try CommandPaletteEngine.togglePin(entryID: entry.id, in: prefs).get()
        }
        XCTAssertEqual(prefs.pinnedEntryIDs.count, CommandPaletteEngine.maxPinnedEntries)

        let extraID = CommandPaletteEngine.builtInEntries[CommandPaletteEngine.maxPinnedEntries].id
        let overflow = CommandPaletteEngine.togglePin(entryID: extraID, in: prefs)
        XCTAssertEqual(overflow, .failure(.pinLimitExceeded(CommandPaletteEngine.maxPinnedEntries)))

        let unpinned = try CommandPaletteEngine.togglePin(entryID: CommandPaletteEngine.builtInEntries[0].id, in: prefs).get()
        XCTAssertEqual(unpinned.pinnedEntryIDs.count, CommandPaletteEngine.maxPinnedEntries - 1)
    }

    func testExecutionHistoryStatsAndClearHistory() {
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)
        var prefs = CommandPalettePreferences.standard
        prefs = CommandPaletteEngine.recordExecution(entryID: "action.openAudioEQ", query: "eq", in: prefs, now: baseDate)
        prefs = CommandPaletteEngine.recordExecution(entryID: "action.openAudioEQ", query: "EQ", in: prefs, now: baseDate.addingTimeInterval(60))
        prefs = CommandPaletteEngine.recordExecution(entryID: "action.openOPMLCatalog", query: "opml", in: prefs, now: baseDate.addingTimeInterval(120))

        XCTAssertEqual(prefs.recentQueries, ["opml", "EQ"])
        let stats = CommandPaletteEngine.stats(for: prefs)
        XCTAssertEqual(stats.totalExecutions, 3)
        XCTAssertEqual(stats.recentQueryCount, 2)
        XCTAssertEqual(stats.topEntryTitle, "Voice & Audio Equalizer")

        let cleared = CommandPaletteEngine.clearHistory(in: prefs)
        XCTAssertTrue(cleared.usageHistory.isEmpty)
        XCTAssertTrue(cleared.recentQueries.isEmpty)
    }

    @MainActor
    func testJSONExportImportAndFileLibraryStorePersistence() throws {
        var prefs = CommandPalettePreferences.standard
        prefs = try CommandPaletteEngine.togglePin(entryID: "action.openEpisodeResearch", in: prefs).get()
        prefs = CommandPaletteEngine.recordExecution(entryID: "action.openEpisodeResearch", query: "research", in: prefs)

        let data = try XCTUnwrap(CommandPaletteEngine.exportJSON(prefs))
        let imported = try CommandPaletteEngine.importJSON(data).get()
        XCTAssertEqual(imported.pinnedEntryIDs, ["action.openEpisodeResearch"])
        XCTAssertEqual(imported.recentQueries, ["research"])

        let badImport = CommandPaletteEngine.importJSON(Data("not-json".utf8))
        XCTAssertEqual(badImport, .failure(.invalidImportData))

        let storeURL = tempDir.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveCommandPalettePreferences(prefs)

        let reloaded = FileLibraryStore(fileURL: storeURL).loadCommandPalettePreferences()
        XCTAssertEqual(reloaded.pinnedEntryIDs, ["action.openEpisodeResearch"])
        XCTAssertEqual(reloaded.recentQueries, ["research"])
    }
}
