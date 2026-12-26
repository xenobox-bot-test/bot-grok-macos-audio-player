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

    func testGlobalQuickJumperLoadsEpisodeAndSeeksToBookmarkChapterAndResearchNote() throws {
        let trackA = AudioTrack(
            url: tempDir.appendingPathComponent("ep-a.mp3"),
            title: "Compiler Pipeline",
            album: "Code Craft",
            duration: 300,
            kind: .podcast
        )
        let trackB = AudioTrack(
            url: tempDir.appendingPathComponent("ep-b.mp3"),
            title: "Distributed Consensus",
            album: "Systems Pod",
            duration: 300,
            kind: .podcast
        )
        let bookmark = Bookmark(
            trackID: trackA.id,
            title: "SSA Optimization Tip",
            time: 85,
            note: "Great llvm pass explanation"
        )
        let chapter = Chapter(
            trackID: trackB.id,
            title: "Raft Leader Election",
            startTime: 140
        )
        let researchNote = ResearchNoteItem(
            trackID: trackB.id,
            trackTitle: trackB.title,
            showName: "Systems Pod",
            timestampSeconds: 999,
            kind: .claim,
            status: .unverified,
            priority: .high,
            headline: "Paxos latency comparison",
            detail: "Verify round-trip claim"
        )

        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(
            library: [trackA, trackB],
            controller: controller,
            chapters: [chapter],
            bookmarks: [bookmark],
            libraryStore: InMemoryLibraryStore(tracks: [trackA, trackB])
        )
        model.episodeResearchPreferences.items = [researchNote]

        model.presentCommandPalette()
        model.setCommandPaletteCategory(.moments)
        XCTAssertEqual(model.visibleCommandPaletteMatches.count, 3)

        model.commandPaletteQuery = "llvm"
        XCTAssertTrue(model.executeTopCommandPaletteMatch())
        XCTAssertFalse(model.isCommandPalettePresented)
        XCTAssertEqual(model.currentTrack?.id, trackA.id)
        XCTAssertEqual(model.currentTime, 85, accuracy: 0.5)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.commandPaletteStatusText, "Jumped to SSA Optimization Tip at 01:25")

        model.presentCommandPalette()
        model.commandPaletteQuery = "Raft Leader"
        XCTAssertTrue(model.executeTopCommandPaletteMatch())
        XCTAssertEqual(model.currentTrack?.id, trackB.id)
        XCTAssertEqual(model.currentTime, 140, accuracy: 0.5)
        XCTAssertTrue(model.isPlaying)

        model.presentCommandPalette()
        model.commandPaletteQuery = "Paxos latency"
        XCTAssertTrue(model.executeTopCommandPaletteMatch())
        XCTAssertEqual(model.currentTrack?.id, trackB.id)
        XCTAssertEqual(model.currentTime, 300, accuracy: 0.5)
        XCTAssertEqual(model.commandPaletteStats.totalExecutions, 3)

        model.setCommandPaletteIncludeMoments(false)
        model.commandPaletteQuery = "Raft Leader"
        XCTAssertTrue(model.visibleCommandPaletteMatches.isEmpty)
    }

    func testQuickJumperHandlesMissingTrackGracefullyAndPrunesMomentPinsOnRemoval() {
        let keptTrack = AudioTrack(
            url: tempDir.appendingPathComponent("kept-moment.mp3"),
            title: "Kept Talk",
            album: "Tech Pod",
            duration: 300,
            kind: .podcast
        )
        let removableTrack = AudioTrack(
            url: tempDir.appendingPathComponent("removed-moment.mp3"),
            title: "Removable Talk",
            album: "Tech Pod",
            duration: 300,
            kind: .podcast
        )
        let bookmark = Bookmark(
            trackID: removableTrack.id,
            title: "Transient Moment",
            time: 60
        )
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(
            library: [keptTrack, removableTrack],
            controller: controller,
            bookmarks: [bookmark],
            libraryStore: InMemoryLibraryStore(tracks: [keptTrack, removableTrack])
        )
        let bookmarkEntryID = CommandPaletteEngine.bookmarkEntryID(trackID: removableTrack.id, bookmarkID: bookmark.id)
        XCTAssertTrue(model.togglePinCommandPaletteEntry(entryID: bookmarkEntryID))
        XCTAssertEqual(model.commandPaletteButtonTitle, "Commands (1)")

        XCTAssertTrue(model.removeFromLibrary(trackID: removableTrack.id))
        XCTAssertEqual(model.commandPaletteButtonTitle, "Commands")
        XCTAssertFalse(model.commandPalettePreferences.pinnedEntryIDs.contains(bookmarkEntryID))

        let staleEntry = CommandPaletteEntry(
            id: bookmarkEntryID,
            title: "Transient Moment",
            subtitle: "Bookmark • Removable Talk",
            category: .moments,
            symbolName: "bookmark.fill",
            trackID: removableTrack.id,
            timestampSeconds: 60
        )
        XCTAssertFalse(model.executeCommandPaletteEntry(staleEntry))
        XCTAssertNotNil(model.commandPaletteErrorText)
        XCTAssertNil(model.commandPaletteStatusText)
    }

    func testKeyboardNavigationUpdatesPreviewContextAndExecutesSelectedMoment() {
        let track = AudioTrack(
            url: tempDir.appendingPathComponent("nav-episode.mp3"),
            title: "Compiler Pipeline",
            artist: "Toolchain Host",
            album: "Build Pod",
            duration: 400,
            kind: .podcast
        )
        let chapter = Chapter(
            trackID: track.id,
            title: "IR Generation",
            startTime: 100
        )
        let bookmark = Bookmark(
            trackID: track.id,
            title: "Inliner Heuristic",
            time: 160,
            note: "Threshold tuning discussion"
        )
        let researchNote = ResearchNoteItem(
            trackID: track.id,
            trackTitle: track.title,
            showName: "Build Pod",
            timestampSeconds: 260,
            kind: .claim,
            status: .unverified,
            priority: .high,
            headline: "Link time reduction claim",
            detail: "Check LTO benchmark slide",
            tags: ["lto", "swiftc"]
        )

        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(
            library: [track],
            controller: controller,
            chapters: [chapter],
            bookmarks: [bookmark],
            libraryStore: InMemoryLibraryStore(tracks: [track])
        )
        model.episodeResearchPreferences.items = [researchNote]

        model.presentCommandPalette()
        model.setCommandPaletteCategory(.moments)
        let matches = model.visibleCommandPaletteMatches
        XCTAssertEqual(matches.count, 3)
        XCTAssertEqual(model.selectedCommandPaletteMatch?.id, matches[0].id)

        model.moveCommandPaletteSelection(delta: 1)
        XCTAssertEqual(model.selectedCommandPaletteMatch?.id, matches[1].id)

        model.moveCommandPaletteSelection(delta: 1)
        XCTAssertEqual(model.selectedCommandPaletteMatch?.id, matches[2].id)

        model.moveCommandPaletteSelection(delta: 1)
        XCTAssertEqual(model.selectedCommandPaletteMatch?.id, matches[0].id)

        model.moveCommandPaletteSelection(delta: -1)
        XCTAssertEqual(model.selectedCommandPaletteMatch?.id, matches[2].id)

        let bookmarkEntryID = CommandPaletteEngine.bookmarkEntryID(trackID: track.id, bookmarkID: bookmark.id)
        model.selectCommandPaletteEntry(id: bookmarkEntryID)
        let preview = model.selectedCommandPalettePreviewContext
        XCTAssertEqual(preview?.kind, .bookmark)
        XCTAssertEqual(preview?.surroundingChapterTitle, "IR Generation")
        XCTAssertEqual(preview?.detailText, "Threshold tuning discussion")
        XCTAssertEqual(preview?.formattedTimestamp, "02:40")
        XCTAssertEqual(preview?.primaryActionLabel, "Jump to 02:40")

        XCTAssertTrue(model.executeSelectedCommandPaletteEntry())
        XCTAssertFalse(model.isCommandPalettePresented)
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertEqual(model.currentTime, 160, accuracy: 0.5)
        XCTAssertTrue(model.isPlaying)

        model.presentCommandPalette()
        model.commandPaletteQuery = "nonexistent-xyz-query"
        model.reconcileCommandPaletteSelection()
        XCTAssertNil(model.selectedCommandPaletteMatch)
        XCTAssertNil(model.selectedCommandPalettePreviewContext)
        XCTAssertFalse(model.executeSelectedCommandPaletteEntry())
        XCTAssertNotNil(model.commandPaletteErrorText)
    }

    func testCommandPaletteAuditionReturnPointPreservationAndPlayNext() {
        let trackA = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/ep-alpha.mp3"),
            title: "Episode Alpha",
            artist: "Tech Pod",
            album: "Tech Pod",
            duration: 600,
            kind: .podcast
        )
        let trackB = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/ep-beta.mp3"),
            title: "Episode Beta",
            artist: "Tech Pod",
            album: "Tech Pod",
            duration: 500,
            kind: .podcast
        )
        let trackC = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/ep-gamma.mp3"),
            title: "Episode Gamma",
            artist: "Tech Pod",
            album: "Tech Pod",
            duration: 450,
            kind: .podcast
        )
        let bookmarkB = Bookmark(
            trackID: trackB.id,
            title: "Cache Invalidation",
            time: 120,
            note: "Two-phase lease"
        )
        let chapterC = Chapter(
            trackID: trackC.id,
            title: "Benchmark Results",
            startTime: 200
        )

        let controller = PlaybackController(playlist: Playlist(tracks: [trackA, trackC]), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(
            library: [trackA, trackB, trackC],
            controller: controller,
            chapters: [chapterC],
            bookmarks: [bookmarkB],
            libraryStore: InMemoryLibraryStore(tracks: [trackA, trackB, trackC])
        )

        XCTAssertTrue(model.playFromLibrary(trackID: trackA.id))
        XCTAssertTrue(model.seek(to: 75))
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, trackA.id)

        model.presentCommandPalette()
        model.setCommandPaletteCategory(.moments)
        let bookmarkEntryID = CommandPaletteEngine.bookmarkEntryID(trackID: trackB.id, bookmarkID: bookmarkB.id)
        let chapterEntryID = CommandPaletteEngine.chapterEntryID(trackID: trackC.id, chapterID: chapterC.id)

        model.selectCommandPaletteEntry(id: bookmarkEntryID)
        XCTAssertEqual(model.selectedCommandPaletteAuditionWindow?.formattedRange, "01:45 - 02:15")
        XCTAssertTrue(model.canQueueSelectedCommandPaletteEntryNext)

        XCTAssertTrue(model.queueSelectedCommandPaletteEntryNext())
        XCTAssertEqual(model.currentTrack?.id, trackA.id)
        XCTAssertTrue(model.isNextUp(trackID: trackB.id))
        XCTAssertFalse(model.canQueueSelectedCommandPaletteEntryNext)

        XCTAssertTrue(model.auditionSelectedCommandPaletteEntry())
        XCTAssertTrue(model.isCommandPalettePresented)
        XCTAssertEqual(model.currentTrack?.id, trackB.id)
        XCTAssertEqual(model.currentTime, 105, accuracy: 0.5)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.commandPaletteAuditionReturnPoint?.trackID, trackA.id)
        XCTAssertEqual(model.commandPaletteAuditionReturnPoint?.positionSeconds ?? -1, 75, accuracy: 0.5)
        XCTAssertEqual(model.commandPaletteAuditionReturnPoint?.wasPlaying, false)
        XCTAssertEqual(model.activeCommandPaletteAuditionWindow?.formattedRange, "01:45 - 02:15")

        model.selectCommandPaletteEntry(id: chapterEntryID)
        XCTAssertTrue(model.auditionSelectedCommandPaletteEntry())
        XCTAssertEqual(model.currentTrack?.id, trackC.id)
        XCTAssertEqual(model.currentTime, 185, accuracy: 0.5)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.commandPaletteAuditionReturnPoint?.trackID, trackA.id)
        XCTAssertEqual(model.commandPaletteAuditionReturnPoint?.positionSeconds ?? -1, 75, accuracy: 0.5)
        XCTAssertEqual(model.commandPaletteAuditionReturnPoint?.wasPlaying, false)

        XCTAssertTrue(model.restoreCommandPaletteAuditionReturnPoint())
        XCTAssertEqual(model.currentTrack?.id, trackA.id)
        XCTAssertEqual(model.currentTime, 75, accuracy: 0.5)
        XCTAssertFalse(model.isPlaying)
        XCTAssertNil(model.commandPaletteAuditionReturnPoint)
        XCTAssertNil(model.activeCommandPaletteAuditionWindow)

        model.selectCommandPaletteEntry(id: chapterEntryID)
        XCTAssertTrue(model.auditionSelectedCommandPaletteEntry())
        XCTAssertNotNil(model.commandPaletteAuditionReturnPoint)
        model.keepListeningAtCommandPaletteAuditionPosition()
        XCTAssertNil(model.commandPaletteAuditionReturnPoint)
        XCTAssertNil(model.activeCommandPaletteAuditionWindow)
        XCTAssertEqual(model.currentTrack?.id, trackC.id)
        XCTAssertEqual(model.currentTime, 185, accuracy: 0.5)
    }

    func testAuditionStateClearsOnJumpAndRemovedTrack() {
        let trackA = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/audition-cleanup-a.mp3"),
            title: "Origin Episode",
            artist: "Host",
            album: "Daily Pod",
            duration: 300,
            kind: .podcast
        )
        let trackB = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/audition-cleanup-b.mp3"),
            title: "Preview Episode",
            artist: "Host",
            album: "Daily Pod",
            duration: 300,
            kind: .podcast
        )
        let trackC = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/audition-cleanup-c.mp3"),
            title: "Target Episode",
            artist: "Host",
            album: "Daily Pod",
            duration: 300,
            kind: .podcast
        )
        let bookmarkB = Bookmark(trackID: trackB.id, title: "Key Quote", time: 120)
        let chapterC = Chapter(trackID: trackC.id, title: "Deep Dive", startTime: 90)

        let controller = PlaybackController(playlist: Playlist(tracks: [trackA]), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(
            library: [trackA, trackB, trackC],
            controller: controller,
            chapters: [chapterC],
            bookmarks: [bookmarkB],
            libraryStore: InMemoryLibraryStore(tracks: [trackA, trackB, trackC])
        )

        XCTAssertTrue(model.playFromLibrary(trackID: trackA.id))
        XCTAssertTrue(model.seek(to: 50))

        model.presentCommandPalette()
        model.setCommandPaletteCategory(.moments)
        let bookmarkEntryID = CommandPaletteEngine.bookmarkEntryID(trackID: trackB.id, bookmarkID: bookmarkB.id)
        let chapterEntryID = CommandPaletteEngine.chapterEntryID(trackID: trackC.id, chapterID: chapterC.id)

        model.selectCommandPaletteEntry(id: bookmarkEntryID)
        XCTAssertTrue(model.auditionSelectedCommandPaletteEntry())
        XCTAssertEqual(model.commandPaletteAuditionReturnPoint?.trackID, trackA.id)
        XCTAssertEqual(model.activeCommandPaletteAuditionWindow?.trackID, trackB.id)

        model.selectCommandPaletteEntry(id: chapterEntryID)
        XCTAssertTrue(model.executeSelectedCommandPaletteEntry())
        XCTAssertEqual(model.currentTrack?.id, trackC.id)
        XCTAssertNil(model.commandPaletteAuditionReturnPoint)
        XCTAssertNil(model.activeCommandPaletteAuditionWindow)

        model.presentCommandPalette()
        model.setCommandPaletteCategory(.moments)
        model.selectCommandPaletteEntry(id: bookmarkEntryID)
        XCTAssertTrue(model.auditionSelectedCommandPaletteEntry())
        XCTAssertEqual(model.commandPaletteAuditionReturnPoint?.trackID, trackC.id)

        XCTAssertTrue(model.removeFromLibrary(trackID: trackC.id))
        XCTAssertTrue(model.removeFromQueue(trackID: trackC.id))
        XCTAssertNil(model.commandPaletteAuditionReturnPoint)

        model.commandPaletteAuditionReturnPoint = CommandPaletteAuditionReturnPoint(
            trackID: UUID(),
            positionSeconds: 40,
            wasPlaying: true
        )
        XCTAssertFalse(model.restoreCommandPaletteAuditionReturnPoint())
        XCTAssertNil(model.commandPaletteAuditionReturnPoint)
        XCTAssertNil(model.activeCommandPaletteAuditionWindow)
        XCTAssertEqual(model.commandPaletteErrorText, "Prior playback track is no longer available.")
    }

    func testAuditionEndBehaviorPersistsAcrossStoreReload() {
        let storeURL = tempDir.appendingPathComponent("library-audition-behavior.json")
        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [], store: fileStore)

        XCTAssertEqual(model.commandPalettePreferences.auditionEndBehavior, .autoReturn)
        model.setCommandPaletteAuditionEndBehavior(.autoPause)
        XCTAssertEqual(model.commandPalettePreferences.auditionEndBehavior, .autoPause)

        let reloaded = makeModel(tracks: [], store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(reloaded.commandPalettePreferences.auditionEndBehavior, .autoPause)

        reloaded.setCommandPaletteAuditionEndBehavior(.keepPlaying)
        let reloadedAgain = makeModel(tracks: [], store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(reloadedAgain.commandPalettePreferences.auditionEndBehavior, .keepPlaying)
    }

    func testEvaluateAuditionBoundaryAppliesAutoReturnAutoPauseAndKeepPlaying() {
        let trackA = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/audition-boundary-a.mp3"),
            title: "Origin Episode",
            artist: "Host",
            album: "Daily Pod",
            duration: 300,
            kind: .podcast
        )
        let trackB = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/audition-boundary-b.mp3"),
            title: "Target Episode",
            artist: "Host",
            album: "Daily Pod",
            duration: 300,
            kind: .podcast
        )
        let bookmarkB = Bookmark(trackID: trackB.id, title: "Highlight", time: 120)

        let controller = PlaybackController(playlist: Playlist(tracks: [trackA]), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(
            library: [trackA, trackB],
            controller: controller,
            bookmarks: [bookmarkB],
            libraryStore: InMemoryLibraryStore(tracks: [trackA, trackB])
        )

        XCTAssertTrue(model.playFromLibrary(trackID: trackA.id))
        XCTAssertTrue(model.seek(to: 60))
        if model.isPlaying {
            model.togglePlayPause()
        }

        let bookmarkEntryID = CommandPaletteEngine.bookmarkEntryID(trackID: trackB.id, bookmarkID: bookmarkB.id)
        model.presentCommandPalette()
        model.setCommandPaletteCategory(.moments)
        model.selectCommandPaletteEntry(id: bookmarkEntryID)

        model.setCommandPaletteAuditionEndBehavior(.autoReturn)
        XCTAssertTrue(model.auditionSelectedCommandPaletteEntry())
        XCTAssertEqual(model.evaluateCommandPaletteAuditionBoundary(currentTime: 130), .none)
        let expectedReturn = CommandPaletteAuditionReturnPoint(trackID: trackA.id, positionSeconds: 60, wasPlaying: false)
        XCTAssertEqual(model.evaluateCommandPaletteAuditionBoundary(currentTime: 135), .returnToPrior(expectedReturn))
        XCTAssertEqual(model.currentTrack?.id, trackA.id)
        XCTAssertEqual(model.currentTime, 60, accuracy: 0.5)
        XCTAssertFalse(model.isPlaying)
        XCTAssertNil(model.activeCommandPaletteAuditionWindow)
        XCTAssertNil(model.commandPaletteAuditionReturnPoint)

        model.setCommandPaletteAuditionEndBehavior(.autoPause)
        XCTAssertTrue(model.auditionSelectedCommandPaletteEntry())
        XCTAssertEqual(model.evaluateCommandPaletteAuditionBoundary(currentTime: 135), .pauseAtEnd(endSeconds: 135))
        XCTAssertEqual(model.currentTrack?.id, trackB.id)
        XCTAssertEqual(model.currentTime, 135, accuracy: 0.5)
        XCTAssertFalse(model.isPlaying)
        XCTAssertNil(model.activeCommandPaletteAuditionWindow)
        XCTAssertEqual(model.commandPaletteAuditionReturnPoint?.trackID, trackA.id)

        XCTAssertTrue(model.restoreCommandPaletteAuditionReturnPoint())
        model.setCommandPaletteAuditionEndBehavior(.keepPlaying)
        XCTAssertTrue(model.auditionSelectedCommandPaletteEntry())
        XCTAssertEqual(model.evaluateCommandPaletteAuditionBoundary(currentTime: 135), .clearAuditionKeepPlaying)
        XCTAssertEqual(model.currentTrack?.id, trackB.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertNil(model.activeCommandPaletteAuditionWindow)
        XCTAssertNil(model.commandPaletteAuditionReturnPoint)
    }

    func testToggleAuditionAndEscapeRestoreBeforeClosingPalette() {
        let trackA = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/audition-toggle-a.mp3"),
            title: "First Episode",
            artist: "Host",
            album: "Daily Pod",
            duration: 300,
            kind: .podcast
        )
        let trackB = AudioTrack(
            url: URL(fileURLWithPath: "/tmp/audition-toggle-b.mp3"),
            title: "Second Episode",
            artist: "Host",
            album: "Daily Pod",
            duration: 300,
            kind: .podcast
        )
        let chapterB = Chapter(trackID: trackB.id, title: "Segment", startTime: 100)

        let controller = PlaybackController(playlist: Playlist(tracks: [trackA]), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(
            library: [trackA, trackB],
            controller: controller,
            chapters: [chapterB],
            libraryStore: InMemoryLibraryStore(tracks: [trackA, trackB])
        )

        XCTAssertTrue(model.playFromLibrary(trackID: trackA.id))
        XCTAssertTrue(model.seek(to: 45))

        let chapterEntryID = CommandPaletteEngine.chapterEntryID(trackID: trackB.id, chapterID: chapterB.id)
        model.presentCommandPalette()
        model.setCommandPaletteCategory(.moments)
        model.selectCommandPaletteEntry(id: chapterEntryID)

        XCTAssertTrue(model.toggleSelectedCommandPaletteAudition())
        XCTAssertEqual(model.currentTrack?.id, trackB.id)
        XCTAssertEqual(model.activeCommandPaletteAuditionWindow?.startSeconds, 85)

        XCTAssertTrue(model.toggleSelectedCommandPaletteAudition())
        XCTAssertEqual(model.currentTrack?.id, trackA.id)
        XCTAssertEqual(model.currentTime, 45, accuracy: 0.5)
        XCTAssertNil(model.activeCommandPaletteAuditionWindow)
        XCTAssertNil(model.commandPaletteAuditionReturnPoint)

        XCTAssertTrue(model.toggleSelectedCommandPaletteAudition())
        XCTAssertTrue(model.isCommandPalettePresented)
        XCTAssertNotNil(model.commandPaletteAuditionReturnPoint)

        model.handleCommandPaletteEscape()
        XCTAssertTrue(model.isCommandPalettePresented)
        XCTAssertNil(model.commandPaletteAuditionReturnPoint)
        XCTAssertEqual(model.currentTrack?.id, trackA.id)
        XCTAssertEqual(model.currentTime, 45, accuracy: 0.5)

        model.handleCommandPaletteEscape()
        XCTAssertFalse(model.isCommandPalettePresented)
    }
}

