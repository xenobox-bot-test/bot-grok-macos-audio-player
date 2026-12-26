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

    func testImportJSONSanitizesDuplicateUsageInvalidLimitsAndOverflowPins() throws {
        let overflowPins = CommandPaletteEngine.builtInEntries.prefix(12).map { "\"" + $0.id + "\"" }
        let pinsJSON = ([ "\"  \"", "\"action.openAudioEQ\"", "\"action.openAudioEQ\"" ] + overflowPins).joined(separator: ", ")
        let rawJSON = """
        {
          "includeLibraryTracks": true,
          "maxRecentHistory": -5,
          "pinnedEntryIDs": [\(pinsJSON)],
          "recentQueries": ["  ", "eq", "EQ", "opml"],
          "showPinnedOnly": false,
          "usageHistory": [
            { "entryID": "action.openAudioEQ", "executionCount": 0, "lastExecutedAt": "2026-12-01T10:00:00Z" },
            { "entryID": "action.openAudioEQ", "executionCount": 3, "lastExecutedAt": "2026-12-02T10:00:00Z" },
            { "entryID": "   ", "executionCount": 5, "lastExecutedAt": "2026-12-03T10:00:00Z" }
          ]
        }
        """

        let imported = try CommandPaletteEngine.importJSON(Data(rawJSON.utf8)).get()
        XCTAssertEqual(imported.maxRecentHistory, 1)
        XCTAssertEqual(imported.pinnedEntryIDs.count, CommandPaletteEngine.maxPinnedEntries)
        XCTAssertEqual(Set(imported.pinnedEntryIDs).count, CommandPaletteEngine.maxPinnedEntries)
        XCTAssertEqual(imported.recentQueries, ["eq"])
        XCTAssertEqual(imported.usageHistory.count, 1)
        XCTAssertEqual(imported.usageHistory.first?.entryID, "action.openAudioEQ")
        XCTAssertEqual(imported.usageHistory.first?.executionCount, 4)

        let matches = CommandPaletteEngine.search(query: "equalizer", preferences: imported)
        XCTAssertEqual(matches.first?.entry.id, "action.openAudioEQ")
        XCTAssertEqual(matches.first?.executionCount, 4)

        let afterExec = CommandPaletteEngine.recordExecution(
            entryID: "action.openOPMLCatalog",
            query: "opml",
            in: imported,
            now: Date(timeIntervalSince1970: 1_770_000_000)
        )
        XCTAssertEqual(afterExec.recentQueries, ["opml"])
        XCTAssertEqual(afterExec.usageHistory.count, 2)
    }

    func testSearchAndStatsHandleDuplicateUsageAndDuplicateEntriesSafely() {
        let earlier = Date(timeIntervalSince1970: 1_700_000_000)
        let later = Date(timeIntervalSince1970: 1_700_000_500)
        let deletedTrackID = UUID()
        let malformedPrefs = CommandPalettePreferences(
            pinnedEntryIDs: ["action.openAudioEQ"],
            usageHistory: [
                CommandPaletteUsageRecord(entryID: "action.openAudioEQ", executionCount: 2, lastExecutedAt: earlier),
                CommandPaletteUsageRecord(entryID: "action.openAudioEQ", executionCount: 3, lastExecutedAt: later),
                CommandPaletteUsageRecord(entryID: CommandPaletteEngine.trackEntryID(for: deletedTrackID), executionCount: 99, lastExecutedAt: later)
            ],
            recentQueries: ["eq"]
        )

        let matches = CommandPaletteEngine.search(query: "equalizer", preferences: malformedPrefs)
        XCTAssertEqual(matches.first?.entry.id, "action.openAudioEQ")
        XCTAssertEqual(matches.first?.executionCount, 5)

        let duplicatedEntries = CommandPaletteEngine.builtInEntries + [CommandPaletteEngine.builtInEntries[0]]
        let stats = CommandPaletteEngine.stats(for: malformedPrefs, allEntries: duplicatedEntries)
        XCTAssertEqual(stats.totalCommands, CommandPaletteEngine.builtInEntries.count)
        XCTAssertEqual(stats.totalExecutions, 104)
        XCTAssertEqual(stats.topEntryTitle, "Voice & Audio Equalizer")
    }

    func testPruningOrphanedTrackEntriesKeepsBuiltInsAndValidTracks() {
        let keptID = UUID()
        let deletedID = UUID()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let prefs = CommandPalettePreferences(
            pinnedEntryIDs: [
                "action.openAudioEQ",
                CommandPaletteEngine.trackEntryID(for: keptID),
                CommandPaletteEngine.trackEntryID(for: deletedID),
                "track.not-a-valid-uuid"
            ],
            usageHistory: [
                CommandPaletteUsageRecord(entryID: "action.openAudioEQ", executionCount: 1, lastExecutedAt: now),
                CommandPaletteUsageRecord(entryID: CommandPaletteEngine.trackEntryID(for: keptID), executionCount: 2, lastExecutedAt: now),
                CommandPaletteUsageRecord(entryID: CommandPaletteEngine.trackEntryID(for: deletedID), executionCount: 4, lastExecutedAt: now),
                CommandPaletteUsageRecord(entryID: "track.not-a-valid-uuid", executionCount: 3, lastExecutedAt: now)
            ]
        )

        let pruned = CommandPaletteEngine.pruningOrphanedTrackEntries(in: prefs, validTrackIDs: [keptID])
        XCTAssertEqual(pruned.pinnedEntryIDs, ["action.openAudioEQ", CommandPaletteEngine.trackEntryID(for: keptID)])
        XCTAssertEqual(Set(pruned.usageHistory.map(\.entryID)), ["action.openAudioEQ", CommandPaletteEngine.trackEntryID(for: keptID)])
    }

    func testMomentEntriesIndexBookmarksChaptersAndResearchNotesWithTimestampBadges() throws {
        let track = AudioTrack(
            url: tempDir.appendingPathComponent("systems-talk.mp3"),
            title: "Memory Allocators Unpacked",
            album: "Systems Engineering",
            duration: 3600,
            kind: .podcast
        )
        let bookmark = Bookmark(
            trackID: track.id,
            title: "Arena allocator insight",
            time: 754,
            note: "Compare jemalloc fragmentation"
        )
        let chapter = Chapter(
            trackID: track.id,
            title: "Slab Allocation Benchmark",
            startTime: 3725
        )
        let note = ResearchNoteItem(
            trackID: track.id,
            trackTitle: track.title,
            showName: "Systems Engineering",
            timestampSeconds: 185,
            kind: .paper,
            status: .unverified,
            priority: .high,
            headline: "Hoard scalability paper",
            detail: "Check multiprocessor lock contention numbers",
            tags: ["allocator", "concurrency"]
        )

        let momentEntries = CommandPaletteEngine.momentEntries(
            bookmarks: [bookmark],
            chapters: [chapter],
            researchNotes: [note],
            tracks: [track]
        )
        XCTAssertEqual(momentEntries.count, 3)

        let bookmarkMatch = try XCTUnwrap(CommandPaletteEngine.search(
            query: "jemalloc",
            momentEntries: momentEntries,
            preferences: .standard
        ).first)
        XCTAssertEqual(bookmarkMatch.entry.id, CommandPaletteEngine.bookmarkEntryID(trackID: track.id, bookmarkID: bookmark.id))
        XCTAssertEqual(bookmarkMatch.entry.category, .moments)
        XCTAssertEqual(bookmarkMatch.entry.formattedTimestamp, "12:34")

        let chapterMatch = try XCTUnwrap(CommandPaletteEngine.search(
            query: "Slab Allocation",
            momentEntries: momentEntries,
            preferences: .standard
        ).first)
        XCTAssertEqual(chapterMatch.entry.id, CommandPaletteEngine.chapterEntryID(trackID: track.id, chapterID: chapter.id))
        XCTAssertEqual(chapterMatch.entry.formattedTimestamp, "1:02:05")

        let noteMatch = try XCTUnwrap(CommandPaletteEngine.search(
            query: "Hoard",
            momentEntries: momentEntries,
            preferences: .standard
        ).first)
        XCTAssertEqual(noteMatch.entry.id, CommandPaletteEngine.researchNoteEntryID(trackID: track.id, noteID: note.id))
        XCTAssertEqual(noteMatch.entry.formattedTimestamp, "03:05")

        var momentsOnlyPrefs = CommandPalettePreferences.standard
        momentsOnlyPrefs.selectedCategory = .moments
        let momentsOnly = CommandPaletteEngine.search(
            query: "",
            momentEntries: momentEntries,
            preferences: momentsOnlyPrefs
        )
        XCTAssertEqual(momentsOnly.count, 3)
        XCTAssertTrue(momentsOnly.allSatisfy { $0.entry.category == .moments })

        var disabledMomentsPrefs = CommandPalettePreferences.standard
        disabledMomentsPrefs.includeMoments = false
        let hiddenMoments = CommandPaletteEngine.search(
            query: "Hoard",
            momentEntries: momentEntries,
            preferences: disabledMomentsPrefs
        )
        XCTAssertFalse(hiddenMoments.contains { $0.entry.category == .moments })
    }

    func testPruningOrphanedTrackEntriesAlsoPrunesMomentEntriesForDeletedTracks() {
        let keptTrackID = UUID()
        let deletedTrackID = UUID()
        let keptBookmarkEntry = CommandPaletteEngine.bookmarkEntryID(trackID: keptTrackID, bookmarkID: UUID())
        let deletedBookmarkEntry = CommandPaletteEngine.bookmarkEntryID(trackID: deletedTrackID, bookmarkID: UUID())
        let deletedChapterEntry = CommandPaletteEngine.chapterEntryID(trackID: deletedTrackID, chapterID: UUID())
        let deletedNoteEntry = CommandPaletteEngine.researchNoteEntryID(trackID: deletedTrackID, noteID: UUID())
        let malformedMomentEntry = "bookmark.not-a-uuid"
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let prefs = CommandPalettePreferences(
            pinnedEntryIDs: [
                "action.openAudioEQ",
                keptBookmarkEntry,
                deletedBookmarkEntry,
                deletedChapterEntry,
                deletedNoteEntry,
                malformedMomentEntry
            ],
            usageHistory: [
                CommandPaletteUsageRecord(entryID: keptBookmarkEntry, executionCount: 2, lastExecutedAt: now),
                CommandPaletteUsageRecord(entryID: deletedBookmarkEntry, executionCount: 3, lastExecutedAt: now),
                CommandPaletteUsageRecord(entryID: deletedChapterEntry, executionCount: 4, lastExecutedAt: now),
                CommandPaletteUsageRecord(entryID: deletedNoteEntry, executionCount: 5, lastExecutedAt: now),
                CommandPaletteUsageRecord(entryID: malformedMomentEntry, executionCount: 1, lastExecutedAt: now)
            ]
        )

        let pruned = CommandPaletteEngine.pruningOrphanedTrackEntries(in: prefs, validTrackIDs: [keptTrackID])
        XCTAssertEqual(pruned.pinnedEntryIDs, ["action.openAudioEQ", keptBookmarkEntry])
        XCTAssertEqual(pruned.usageHistory.map(\.entryID), [keptBookmarkEntry])
    }

    func testSelectionNavigatorMovesWithWrapAroundAndReconcilesFilteredMatches() {
        let entryA = CommandPaletteEntry(
            id: "a",
            title: "Alpha",
            subtitle: "First",
            category: .workspace,
            symbolName: "star"
        )
        let entryB = CommandPaletteEntry(
            id: "b",
            title: "Beta",
            subtitle: "Second",
            category: .workspace,
            symbolName: "star"
        )
        let entryC = CommandPaletteEntry(
            id: "c",
            title: "Gamma",
            subtitle: "Third",
            category: .workspace,
            symbolName: "star"
        )
        let matches = [entryA, entryB, entryC].map {
            CommandPaletteScoredMatch(entry: $0, score: 10, isPinned: false, executionCount: 0, lastExecutedAt: nil)
        }

        XCTAssertNil(CommandPaletteSelectionNavigator.reconciledSelectionID(currentID: "a", in: []))
        XCTAssertNil(CommandPaletteSelectionNavigator.movedSelectionID(currentID: "a", delta: 1, in: []))

        XCTAssertEqual(CommandPaletteSelectionNavigator.reconciledSelectionID(currentID: nil, in: matches), "a")
        XCTAssertEqual(CommandPaletteSelectionNavigator.reconciledSelectionID(currentID: "b", in: matches), "b")
        XCTAssertEqual(CommandPaletteSelectionNavigator.reconciledSelectionID(currentID: "stale", in: matches), "a")

        XCTAssertEqual(CommandPaletteSelectionNavigator.movedSelectionID(currentID: nil, delta: 1, in: matches), "a")
        XCTAssertEqual(CommandPaletteSelectionNavigator.movedSelectionID(currentID: nil, delta: -1, in: matches), "c")
        XCTAssertEqual(CommandPaletteSelectionNavigator.movedSelectionID(currentID: "a", delta: 1, in: matches), "b")
        XCTAssertEqual(CommandPaletteSelectionNavigator.movedSelectionID(currentID: "c", delta: 1, in: matches), "a")
        XCTAssertEqual(CommandPaletteSelectionNavigator.movedSelectionID(currentID: "a", delta: -1, in: matches), "c")
        XCTAssertEqual(CommandPaletteSelectionNavigator.movedSelectionID(currentID: "b", delta: 0, in: matches), "b")
        XCTAssertEqual(CommandPaletteSelectionNavigator.firstSelectionID(in: matches), "a")
        XCTAssertEqual(CommandPaletteSelectionNavigator.lastSelectionID(in: matches), "c")
    }

    func testPreviewContextBuildsRichMetadataForMomentsEpisodesAndTools() {
        let track = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/distributed-systems.mp3"),
            title: "Consensus Deep Dive",
            artist: "Systems Host",
            album: "Distributed Weekly",
            duration: 600,
            kind: .podcast
        )
        let introChapter = Chapter(trackID: track.id, title: "Intro", startTime: 0)
        let raftChapter = Chapter(trackID: track.id, title: "Raft Election", startTime: 120)
        let closingChapter = Chapter(trackID: track.id, title: "Benchmarks", startTime: 420)
        let bookmark = Bookmark(
            trackID: track.id,
            title: "Heartbeat Timeout",
            time: 180,
            note: "Compare randomized timers"
        )
        let researchNote = ResearchNoteItem(
            trackID: track.id,
            trackTitle: track.title,
            showName: "Distributed Weekly",
            timestampSeconds: 900,
            kind: .claim,
            status: .unverified,
            priority: .high,
            headline: "Sub-millisecond commit claim",
            detail: "Verify paper table 2",
            tags: ["consensus", "latency"]
        )

        let bookmarkEntry = CommandPaletteEngine.bookmarkEntries(from: [bookmark], tracks: [track])[0]
        let chapterEntry = CommandPaletteEngine.chapterEntries(from: [raftChapter], tracks: [track])[0]
        let noteEntry = CommandPaletteEngine.researchNoteEntries(from: [researchNote], tracks: [track])[0]
        let episodeEntry = CommandPaletteEngine.trackEntries(from: [track])[0]
        let toolEntry = CommandPaletteEngine.builtInEntries[0]

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let prefs = CommandPalettePreferences(
            pinnedEntryIDs: [bookmarkEntry.id],
            usageHistory: [CommandPaletteUsageRecord(entryID: bookmarkEntry.id, executionCount: 4, lastExecutedAt: now)]
        )

        let bookmarkPreview = CommandPaletteEngine.previewContext(
            for: bookmarkEntry,
            tracks: [track],
            bookmarks: [bookmark],
            chapters: [introChapter, raftChapter, closingChapter],
            researchNotes: [researchNote],
            preferences: prefs
        )
        XCTAssertEqual(bookmarkPreview.kind, .bookmark)
        XCTAssertEqual(bookmarkPreview.episodeTitle, "Consensus Deep Dive")
        XCTAssertEqual(bookmarkPreview.episodeShowOrArtist, "Distributed Weekly")
        XCTAssertEqual(bookmarkPreview.formattedTimestamp, "03:00")
        XCTAssertEqual(bookmarkPreview.formattedRemainingTime, "07:00")
        XCTAssertEqual(bookmarkPreview.progressRatio ?? -1, 0.3, accuracy: 0.001)
        XCTAssertEqual(bookmarkPreview.surroundingChapterTitle, "Raft Election")
        XCTAssertEqual(bookmarkPreview.detailText, "Compare randomized timers")
        XCTAssertTrue(bookmarkPreview.isPinned)
        XCTAssertEqual(bookmarkPreview.executionCount, 4)
        XCTAssertEqual(bookmarkPreview.primaryActionLabel, "Jump to 03:00")

        let chapterPreview = CommandPaletteEngine.previewContext(
            for: chapterEntry,
            tracks: [track],
            chapters: [introChapter, raftChapter, closingChapter]
        )
        XCTAssertEqual(chapterPreview.kind, .chapter)
        XCTAssertNil(chapterPreview.surroundingChapterTitle)
        XCTAssertEqual(chapterPreview.detailText, "Next chapter: Benchmarks at 07:00")
        XCTAssertEqual(chapterPreview.primaryActionLabel, "Jump to 02:00")

        let notePreview = CommandPaletteEngine.previewContext(
            for: noteEntry,
            tracks: [track],
            chapters: [introChapter, raftChapter, closingChapter],
            researchNotes: [researchNote]
        )
        XCTAssertEqual(notePreview.kind, .researchNote)
        XCTAssertEqual(notePreview.formattedTimestamp, "10:00")
        XCTAssertEqual(notePreview.formattedRemainingTime, "00:00")
        XCTAssertEqual(notePreview.progressRatio ?? -1, 1.0, accuracy: 0.001)
        XCTAssertEqual(notePreview.surroundingChapterTitle, "Benchmarks")
        XCTAssertEqual(notePreview.detailText, "Verify paper table 2")
        XCTAssertEqual(notePreview.tags, ["consensus", "latency"])

        let episodePreview = CommandPaletteEngine.previewContext(for: episodeEntry, tracks: [track])
        XCTAssertEqual(episodePreview.kind, .episode)
        XCTAssertEqual(episodePreview.formattedDuration, "10:00")
        XCTAssertNil(episodePreview.progressRatio)
        XCTAssertEqual(episodePreview.primaryActionLabel, "Play Episode")

        let toolPreview = CommandPaletteEngine.previewContext(for: toolEntry, tracks: [track])
        XCTAssertEqual(toolPreview.kind, .tool)
        XCTAssertNil(toolPreview.episodeTitle)
        XCTAssertEqual(toolPreview.primaryActionLabel, "Run Command")
    }

    func testAuditionWindowClampingAndResolvableTrackID() {
        let track = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/systems-perf.mp3"),
            title: "Systems Performance",
            artist: "Kernel Cast",
            album: "Season 2",
            duration: 300,
            kind: .podcast
        )
        let earlyBookmark = Bookmark(trackID: track.id, title: "Cold Start", time: 5)
        let midChapter = Chapter(trackID: track.id, title: "Flame Graphs", startTime: 120)
        let lateNote = ResearchNoteItem(
            trackID: track.id,
            trackTitle: track.title,
            showName: "Kernel Cast",
            timestampSeconds: 295,
            kind: .claim,
            status: .unverified,
            priority: .medium,
            headline: "Tail latency claim",
            detail: "Check p99",
            tags: ["perf"]
        )

        let earlyEntry = CommandPaletteEngine.bookmarkEntries(from: [earlyBookmark], tracks: [track])[0]
        let midEntry = CommandPaletteEngine.chapterEntries(from: [midChapter], tracks: [track])[0]
        let lateEntry = CommandPaletteEngine.researchNoteEntries(from: [lateNote], tracks: [track])[0]
        let episodeEntry = CommandPaletteEngine.trackEntries(from: [track])[0]
        let toolEntry = CommandPaletteEngine.builtInEntries[0]

        XCTAssertEqual(CommandPaletteEngine.resolvableTrackID(for: earlyEntry), track.id)
        XCTAssertEqual(CommandPaletteEngine.resolvableTrackID(for: midEntry), track.id)
        XCTAssertEqual(CommandPaletteEngine.resolvableTrackID(for: lateEntry), track.id)
        XCTAssertEqual(CommandPaletteEngine.resolvableTrackID(for: episodeEntry), track.id)
        XCTAssertNil(CommandPaletteEngine.resolvableTrackID(for: toolEntry))

        let earlyWindow = CommandPaletteEngine.auditionWindow(for: earlyEntry, tracks: [track])
        XCTAssertEqual(earlyWindow?.startSeconds, 0)
        XCTAssertEqual(earlyWindow?.endSeconds, 20)
        XCTAssertEqual(earlyWindow?.durationSeconds, 20)
        XCTAssertEqual(earlyWindow?.formattedRange, "00:00 - 00:20")

        let midWindow = CommandPaletteEngine.auditionWindow(for: midEntry, tracks: [track])
        XCTAssertEqual(midWindow?.startSeconds, 105)
        XCTAssertEqual(midWindow?.endSeconds, 135)
        XCTAssertEqual(midWindow?.durationSeconds, 30)
        XCTAssertEqual(midWindow?.formattedRange, "01:45 - 02:15")

        let customMidWindow = CommandPaletteEngine.auditionWindow(
            for: midEntry,
            tracks: [track],
            leadInSeconds: 10,
            tailSeconds: 25
        )
        XCTAssertEqual(customMidWindow?.startSeconds, 110)
        XCTAssertEqual(customMidWindow?.endSeconds, 145)
        XCTAssertEqual(customMidWindow?.durationSeconds, 35)
        XCTAssertEqual(customMidWindow?.formattedRange, "01:50 - 02:25")

        let lateWindow = CommandPaletteEngine.auditionWindow(for: lateEntry, tracks: [track])
        XCTAssertEqual(lateWindow?.startSeconds, 280)
        XCTAssertEqual(lateWindow?.endSeconds, 300)
        XCTAssertEqual(lateWindow?.durationSeconds, 20)
        XCTAssertEqual(lateWindow?.formattedRange, "04:40 - 05:00")

        let episodeWindow = CommandPaletteEngine.auditionWindow(for: episodeEntry, tracks: [track])
        XCTAssertEqual(episodeWindow?.anchorSeconds, 0)
        XCTAssertEqual(episodeWindow?.startSeconds, 0)
        XCTAssertEqual(episodeWindow?.endSeconds, 15)
        XCTAssertEqual(episodeWindow?.formattedRange, "00:00 - 00:15")

        XCTAssertNil(CommandPaletteEngine.auditionWindow(for: toolEntry, tracks: [track]))
        XCTAssertNil(CommandPaletteEngine.auditionWindow(for: midEntry, tracks: []))

        let returnPoint = CommandPaletteAuditionReturnPoint(
            trackID: track.id,
            positionSeconds: 83,
            wasPlaying: false
        )
        XCTAssertEqual(returnPoint.formattedPosition, "01:23")
    }

    func testAuditionWindowSanitizesNonFiniteAndInvertedBounds() {
        let trackID = UUID()
        let sanitized = CommandPaletteAuditionWindow(
            trackID: trackID,
            anchorSeconds: .nan,
            startSeconds: 90,
            endSeconds: 45,
            leadInSeconds: -10,
            tailSeconds: .infinity
        )
        XCTAssertEqual(sanitized.anchorSeconds, 0)
        XCTAssertEqual(sanitized.startSeconds, 90)
        XCTAssertEqual(sanitized.endSeconds, 90)
        XCTAssertEqual(sanitized.durationSeconds, 0)
        XCTAssertEqual(sanitized.leadInSeconds, 0)
        XCTAssertEqual(sanitized.tailSeconds, 0)
        XCTAssertEqual(sanitized.formattedRange, "01:30 - 01:30")

        let track = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/non-finite-audition.mp3"),
            title: "Non-Finite Test",
            artist: "Host",
            album: "Show",
            duration: 120,
            kind: .podcast
        )
        let chapter = Chapter(trackID: track.id, title: "Mid", startTime: 60)
        let chapterEntry = CommandPaletteEngine.chapterEntries(from: [chapter], tracks: [track])[0]
        let nonFiniteWindow = CommandPaletteEngine.auditionWindow(
            for: chapterEntry,
            tracks: [track],
            leadInSeconds: .nan,
            tailSeconds: -.infinity
        )
        XCTAssertEqual(nonFiniteWindow?.startSeconds, 60)
        XCTAssertEqual(nonFiniteWindow?.endSeconds, 60)
        XCTAssertEqual(nonFiniteWindow?.durationSeconds, 0)

        let zeroDurationTrack = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/zero-duration.mp3"),
            title: "Empty",
            artist: "Host",
            album: "Show",
            duration: 0,
            kind: .podcast
        )
        let zeroEntry = CommandPaletteEngine.trackEntries(from: [zeroDurationTrack])[0]
        XCTAssertNil(CommandPaletteEngine.auditionWindow(for: zeroEntry, tracks: [zeroDurationTrack]))
    }

    func testPreferencesBackwardCompatibleDecodingDefaultsAuditionEndBehavior() throws {
        let legacyJSON = """
        {
            "pinnedEntryIDs": ["action.openAudioEQ"],
            "usageHistory": [],
            "recentQueries": ["eq"],
            "showPinnedOnly": false,
            "includeLibraryTracks": true,
            "includeMoments": true,
            "maxRecentHistory": 12
        }
        """
        let data = try XCTUnwrap(legacyJSON.data(using: .utf8))
        let decoded = try JSONDecoder().decode(CommandPalettePreferences.self, from: data)
        XCTAssertEqual(decoded.auditionEndBehavior, .autoReturn)
        XCTAssertEqual(decoded.pinnedEntryIDs, ["action.openAudioEQ"])

        var updated = decoded
        updated.auditionEndBehavior = .autoPause
        let sanitized = CommandPaletteEngine.sanitized(updated)
        XCTAssertEqual(sanitized.auditionEndBehavior, .autoPause)
    }

    func testAuditionWindowProgressClampsAndHandlesEdgeCases() {
        let window = CommandPaletteAuditionWindow(
            trackID: UUID(),
            anchorSeconds: 100,
            startSeconds: 85,
            endSeconds: 115,
            leadInSeconds: 15,
            tailSeconds: 15
        )
        XCTAssertEqual(window.progress(at: 70), 0, accuracy: 0.0001)
        XCTAssertEqual(window.progress(at: 85), 0, accuracy: 0.0001)
        XCTAssertEqual(window.progress(at: 100), 0.5, accuracy: 0.0001)
        XCTAssertEqual(window.progress(at: 115), 1, accuracy: 0.0001)
        XCTAssertEqual(window.progress(at: 140), 1, accuracy: 0.0001)
        XCTAssertEqual(window.progress(at: .nan), 0, accuracy: 0.0001)
        XCTAssertEqual(window.progress(at: .infinity), 0, accuracy: 0.0001)

        let zeroWindow = CommandPaletteAuditionWindow(
            trackID: UUID(),
            anchorSeconds: 50,
            startSeconds: 50,
            endSeconds: 50,
            leadInSeconds: 0,
            tailSeconds: 0
        )
        XCTAssertEqual(zeroWindow.progress(at: 49), 0, accuracy: 0.0001)
        XCTAssertEqual(zeroWindow.progress(at: 50), 1, accuracy: 0.0001)
        XCTAssertEqual(zeroWindow.progress(at: .nan), 0, accuracy: 0.0001)
    }

    func testAuditionBoundaryActionCoversAllBehaviorsAndGuards() {
        let trackID = UUID()
        let otherTrackID = UUID()
        let window = CommandPaletteAuditionWindow(
            trackID: trackID,
            anchorSeconds: 120,
            startSeconds: 105,
            endSeconds: 135,
            leadInSeconds: 15,
            tailSeconds: 15
        )
        let returnPoint = CommandPaletteAuditionReturnPoint(
            trackID: otherTrackID,
            positionSeconds: 42,
            wasPlaying: true
        )

        XCTAssertEqual(
            CommandPaletteEngine.auditionBoundaryAction(
                currentTrackID: trackID,
                currentTime: 135,
                activeWindow: nil,
                returnPoint: returnPoint,
                behavior: .autoReturn
            ),
            .none
        )
        XCTAssertEqual(
            CommandPaletteEngine.auditionBoundaryAction(
                currentTrackID: otherTrackID,
                currentTime: 135,
                activeWindow: window,
                returnPoint: returnPoint,
                behavior: .autoReturn
            ),
            .none
        )
        XCTAssertEqual(
            CommandPaletteEngine.auditionBoundaryAction(
                currentTrackID: trackID,
                currentTime: 134.9,
                activeWindow: window,
                returnPoint: returnPoint,
                behavior: .autoReturn
            ),
            .none
        )
        XCTAssertEqual(
            CommandPaletteEngine.auditionBoundaryAction(
                currentTrackID: trackID,
                currentTime: .nan,
                activeWindow: window,
                returnPoint: returnPoint,
                behavior: .autoReturn
            ),
            .none
        )
        XCTAssertEqual(
            CommandPaletteEngine.auditionBoundaryAction(
                currentTrackID: trackID,
                currentTime: 135,
                activeWindow: window,
                returnPoint: returnPoint,
                behavior: .autoReturn
            ),
            .returnToPrior(returnPoint)
        )
        XCTAssertEqual(
            CommandPaletteEngine.auditionBoundaryAction(
                currentTrackID: trackID,
                currentTime: 136,
                activeWindow: window,
                returnPoint: nil,
                behavior: .autoReturn
            ),
            .pauseAtEnd(endSeconds: 135)
        )
        XCTAssertEqual(
            CommandPaletteEngine.auditionBoundaryAction(
                currentTrackID: trackID,
                currentTime: 135,
                activeWindow: window,
                returnPoint: returnPoint,
                behavior: .autoPause
            ),
            .pauseAtEnd(endSeconds: 135)
        )
        XCTAssertEqual(
            CommandPaletteEngine.auditionBoundaryAction(
                currentTrackID: trackID,
                currentTime: 135,
                activeWindow: window,
                returnPoint: returnPoint,
                behavior: .keepPlaying
            ),
            .clearAuditionKeepPlaying
        )
    }
}

