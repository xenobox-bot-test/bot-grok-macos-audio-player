import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerListeningJournalTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var other: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode 1", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        other = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Episode 2", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, other], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track, other], controller: controller)
    }

    func testJournalBadgeStartsEmptyAndCountsCurrentEpisodeEntries() {
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertEqual(model.miniPlayerListeningJournalBadgeText, "Journal")
        XCTAssertFalse(model.miniPlayerListeningJournalIsHighlighted)
        XCTAssertEqual(model.miniPlayerListeningJournalScope, .currentEpisode)
        XCTAssertEqual(model.miniPlayerListeningJournalEmptyText, MiniPlayerListeningJournalText.noEntries)
        model.miniPlayerListeningJournalDraft = "Opening thought"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        XCTAssertEqual(model.miniPlayerListeningJournalBadgeText, "Journal (1)")
        XCTAssertTrue(model.miniPlayerListeningJournalIsHighlighted)
    }

    func testAddingAnEntryTiesItToTheCurrentEpisodeAndMoment() {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 95))
        model.miniPlayerListeningJournalDraft = "  Key argument  "
        XCTAssertEqual(model.miniPlayerListeningJournalAddTitle, "Add at 1:35")
        XCTAssertTrue(model.canAddMiniPlayerListeningJournalEntry)
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        XCTAssertEqual(model.listeningJournal.count, 1)
        XCTAssertEqual(model.listeningJournal.first?.text, "Key argument")
        XCTAssertEqual(model.listeningJournal.first?.trackID, track.id)
        XCTAssertEqual(model.listeningJournal.first?.position, 95)
        XCTAssertEqual(model.miniPlayerListeningJournalDraft, "")
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Saved a journal entry for Episode 1 at 1:35")
        let row = model.miniPlayerListeningJournalRows.first
        XCTAssertEqual(row?.positionText, "1:35")
        XCTAssertEqual(row?.jumpTitle, "Jump to 1:35")
    }

    private func stoppedJournalModel(resumeStore: InMemoryResumePositionStore?) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, other], currentTrackID: track.id),
            engine: engine,
            resumeStore: resumeStore
        )
        return PlayerViewModel(library: [track, other], controller: controller)
    }

    func testAddingAnEntryAfterStoppingSavesTheStoppedMomentInsteadOfZero() throws {
        let resumeStore = InMemoryResumePositionStore()
        let stopped = stoppedJournalModel(resumeStore: resumeStore)
        XCTAssertTrue(stopped.playFromLibrary(trackID: track.id))
        XCTAssertTrue(stopped.seek(to: 150))
        XCTAssertTrue(stopped.stop())
        XCTAssertEqual(stopped.state, .stopped)
        XCTAssertEqual(stopped.currentTime, 0)
        XCTAssertEqual(resumeStore.position(for: track.id), 150)
        XCTAssertEqual(stopped.miniPlayerListeningJournalMoment, 150)
        XCTAssertEqual(stopped.miniPlayerListeningJournalAddTitle, "Add at 2:30")
        XCTAssertEqual(stopped.miniPlayerListeningJournalTargetText, "Episode 1 at 2:30")
        stopped.miniPlayerListeningJournalDraft = "Stopped here"
        XCTAssertTrue(stopped.addMiniPlayerListeningJournalEntry())
        let saved = try XCTUnwrap(stopped.listeningJournal.first)
        XCTAssertEqual(saved.position, 150)
        XCTAssertEqual(saved.trackID, track.id)
        XCTAssertEqual(stopped.miniPlayerListeningJournalStatusText, "Saved a journal entry for Episode 1 at 2:30")
        XCTAssertEqual(stopped.miniPlayerListeningJournalRows.first?.positionText, "2:30")
    }

    func testStoppedMomentFallsBackToThePlayheadWithoutASavedPosition() {
        let stopped = stoppedJournalModel(resumeStore: nil)
        XCTAssertTrue(stopped.playFromLibrary(trackID: track.id))
        XCTAssertTrue(stopped.seek(to: 150))
        XCTAssertTrue(stopped.stop())
        XCTAssertEqual(stopped.miniPlayerListeningJournalMoment, 0)
        XCTAssertEqual(stopped.miniPlayerListeningJournalAddTitle, "Add at 0:00")
        stopped.miniPlayerListeningJournalDraft = "No saved moment"
        XCTAssertTrue(stopped.addMiniPlayerListeningJournalEntry())
        XCTAssertEqual(stopped.listeningJournal.first?.position, 0)
    }

    func testSeekingWhileStoppedUsesTheNewPlayheadForTheJournalMoment() {
        let resumeStore = InMemoryResumePositionStore()
        let stopped = stoppedJournalModel(resumeStore: resumeStore)
        XCTAssertTrue(stopped.playFromLibrary(trackID: track.id))
        XCTAssertTrue(stopped.seek(to: 150))
        XCTAssertTrue(stopped.stop())
        XCTAssertTrue(stopped.seek(to: 40))
        XCTAssertEqual(stopped.state, .stopped)
        XCTAssertEqual(stopped.miniPlayerListeningJournalMoment, 40)
        XCTAssertEqual(stopped.miniPlayerListeningJournalAddTitle, "Add at 0:40")
        stopped.miniPlayerListeningJournalDraft = "Moved while stopped"
        XCTAssertTrue(stopped.addMiniPlayerListeningJournalEntry())
        XCTAssertEqual(stopped.listeningJournal.first?.position, 40)
    }

    func testPausingKeepsThePausedPlayheadAsTheJournalMoment() {
        let resumeStore = InMemoryResumePositionStore()
        let paused = stoppedJournalModel(resumeStore: resumeStore)
        XCTAssertTrue(paused.playFromLibrary(trackID: track.id))
        XCTAssertTrue(paused.seek(to: 80))
        XCTAssertTrue(paused.togglePlayPause())
        XCTAssertEqual(paused.state, .paused)
        XCTAssertEqual(paused.miniPlayerListeningJournalMoment, 80)
        XCTAssertEqual(paused.miniPlayerListeningJournalAddTitle, "Add at 1:20")
        paused.miniPlayerListeningJournalDraft = "Paused here"
        XCTAssertTrue(paused.addMiniPlayerListeningJournalEntry())
        XCTAssertEqual(paused.listeningJournal.first?.position, 80)
    }

    func testAddingAnEmptyEntryIsRejectedWithFeedback() {
        model.miniPlayerListeningJournalDraft = "   "
        XCTAssertFalse(model.canAddMiniPlayerListeningJournalEntry)
        XCTAssertFalse(model.addMiniPlayerListeningJournalEntry())
        XCTAssertTrue(model.listeningJournal.isEmpty)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, ListeningJournalError.emptyText.message)
    }

    func testScopeAndSearchFilterTheRows() {
        model.miniPlayerListeningJournalDraft = "First episode note"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Second episode note", day: model.currentDate(), trackID: other.id, position: 40))
        XCTAssertEqual(model.miniPlayerListeningJournalRows.map(\.text), ["First episode note"])
        model.miniPlayerListeningJournalScope = .allEpisodes
        XCTAssertEqual(Set(model.miniPlayerListeningJournalRows.map(\.text)), ["First episode note", "Second episode note"])
        XCTAssertEqual(model.miniPlayerListeningJournalCountText, "2 entries")
        model.miniPlayerListeningJournalSearchText = "Episode 2"
        XCTAssertEqual(model.miniPlayerListeningJournalRows.map(\.text), ["Second episode note"])
        XCTAssertEqual(model.miniPlayerListeningJournalRows.first?.episodeText, "Episode 2")
        model.miniPlayerListeningJournalSearchText = "zzz"
        XCTAssertEqual(model.miniPlayerListeningJournalEmptyText, MiniPlayerListeningJournalText.noSearchMatches)
    }

    func testJumpingMovesThePlayheadAndOpensAnotherEpisodeAtItsMoment() {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 120))
        model.miniPlayerListeningJournalDraft = "Come back here"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let mine = model.listeningJournal[0].id
        let theirs = model.addListeningJournalEntry(text: "Other moment", day: model.currentDate(), trackID: other.id, position: 40)!
        XCTAssertTrue(model.seek(to: 10))
        XCTAssertTrue(model.jumpToMiniPlayerListeningJournalEntry(id: mine))
        XCTAssertEqual(model.currentTime, 120)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Jumped to 2:00 in Episode 1")
        XCTAssertTrue(model.jumpToMiniPlayerListeningJournalEntry(id: theirs))
        XCTAssertEqual(model.currentTrack?.id, other.id)
        XCTAssertEqual(model.currentTime, 40)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Opened Episode 2 at 0:40")
    }

    func testJumpingToAMissingEntryReportsIt() {
        XCTAssertFalse(model.jumpToMiniPlayerListeningJournalEntry(id: UUID()))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.missingEntry)
        let plain = model.addListeningJournalEntry(text: "No moment", day: model.currentDate(), trackID: track.id)!
        XCTAssertFalse(model.jumpToMiniPlayerListeningJournalEntry(id: plain))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.noMoment)
    }

    func testEditingAnEntryKeepsItsMomentAndDay() {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 60))
        model.miniPlayerListeningJournalDraft = "Frist note"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let saved = model.listeningJournal[0]
        model.beginEditingMiniPlayerListeningJournalEntry(id: saved.id)
        XCTAssertTrue(model.isEditingMiniPlayerListeningJournalEntry(saved.id))
        XCTAssertEqual(model.miniPlayerListeningJournalEditDraft, "Frist note")
        model.miniPlayerListeningJournalEditDraft = "First note"
        XCTAssertTrue(model.saveMiniPlayerListeningJournalEdit())
        XCTAssertNil(model.miniPlayerListeningJournalEditingID)
        XCTAssertEqual(model.listeningJournal.first?.text, "First note")
        XCTAssertEqual(model.listeningJournal.first?.position, 60)
        XCTAssertEqual(model.listeningJournal.first?.dayKey, saved.dayKey)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Updated the journal entry")
    }

    func testCancellingAnEditAndSavingUnchangedTextLeaveTheEntryAlone() {
        model.miniPlayerListeningJournalDraft = "Keep me"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let id = model.listeningJournal[0].id
        model.beginEditingMiniPlayerListeningJournalEntry(id: id)
        model.miniPlayerListeningJournalEditDraft = "Changed"
        model.cancelEditingMiniPlayerListeningJournalEntry()
        XCTAssertNil(model.miniPlayerListeningJournalEditingID)
        XCTAssertEqual(model.listeningJournal.first?.text, "Keep me")
        model.beginEditingMiniPlayerListeningJournalEntry(id: id)
        XCTAssertTrue(model.saveMiniPlayerListeningJournalEdit())
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.editUnchanged)
    }

    func testDeletingAnEntryRemovesItAndClearsItsEdit() {
        model.miniPlayerListeningJournalDraft = "Remove me"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let id = model.listeningJournal[0].id
        model.beginEditingMiniPlayerListeningJournalEntry(id: id)
        XCTAssertTrue(model.deleteMiniPlayerListeningJournalEntry(id: id))
        XCTAssertTrue(model.listeningJournal.isEmpty)
        XCTAssertNil(model.miniPlayerListeningJournalEditingID)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Deleted the journal entry")
        XCTAssertFalse(model.deleteMiniPlayerListeningJournalEntry(id: id))
        model.dismissMiniPlayerListeningJournalStatus()
        XCTAssertNil(model.miniPlayerListeningJournalStatusText)
    }

    func testCopyingVisibleNotesWritesFilteredMarkdownToThePasteboard() {
        XCTAssertFalse(model.canCopyVisibleMiniPlayerListeningJournalNotes)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("mini-journal-copy-\(UUID().uuidString)"))
        XCTAssertFalse(model.copyVisibleMiniPlayerListeningJournalNotes(to: pasteboard))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.nothingVisibleToCopy)

        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 95))
        model.miniPlayerListeningJournalDraft = "Key argument"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Other moment", day: model.currentDate(), trackID: other.id, position: 40))
        let today = ListeningStatisticsLog.dayKey(for: model.currentDate())

        XCTAssertTrue(model.canCopyVisibleMiniPlayerListeningJournalNotes)
        XCTAssertTrue(model.copyVisibleMiniPlayerListeningJournalNotes(to: pasteboard))
        XCTAssertEqual(
            pasteboard.string(forType: .string),
            "# Listening Journal\n\n## Episode 1\n- \(today) at 1:35: Key argument"
        )
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Copied 1 visible journal entry as Markdown")

        model.miniPlayerListeningJournalScope = .allEpisodes
        XCTAssertTrue(model.copyVisibleMiniPlayerListeningJournalNotes(to: pasteboard))
        let copied = pasteboard.string(forType: .string) ?? ""
        XCTAssertTrue(copied.contains("## Episode 1\n- \(today) at 1:35: Key argument"))
        XCTAssertTrue(copied.contains("## Episode 2\n- \(today) at 0:40: Other moment"))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Copied 2 visible journal entries as Markdown")

        model.miniPlayerListeningJournalSearchText = "Other moment"
        XCTAssertTrue(model.copyVisibleMiniPlayerListeningJournalNotes(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.miniPlayerListeningJournalMarkdownText)
        XCTAssertFalse((pasteboard.string(forType: .string) ?? "").contains("Key argument"))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Copied 1 visible journal entry as Markdown")

        model.miniPlayerListeningJournalSearchText = "zzz"
        XCTAssertFalse(model.canCopyVisibleMiniPlayerListeningJournalNotes)
        XCTAssertFalse(model.copyVisibleMiniPlayerListeningJournalNotes(to: pasteboard))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.nothingVisibleToCopy)
    }

    func testUndoDeleteRestoresTheEntryWithItsIdentityMomentAndDates() throws {
        XCTAssertFalse(model.canUndoMiniPlayerListeningJournalDelete)
        XCTAssertNil(model.miniPlayerListeningJournalUndoText)
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 75))
        model.miniPlayerListeningJournalDraft = "Bring me back"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        model.miniPlayerListeningJournalDraft = "Stay"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let target = try XCTUnwrap(model.listeningJournal.first { $0.text == "Bring me back" })

        XCTAssertTrue(model.deleteMiniPlayerListeningJournalEntry(id: target.id))
        XCTAssertFalse(model.listeningJournal.contains { $0.id == target.id })
        XCTAssertTrue(model.canUndoMiniPlayerListeningJournalDelete)
        XCTAssertEqual(model.miniPlayerListeningJournalUndoText, "Deleted the journal entry \u{201C}Bring me back\u{201D}")

        XCTAssertTrue(model.undoMiniPlayerListeningJournalDelete())
        let restored = try XCTUnwrap(model.listeningJournal.first { $0.id == target.id })
        XCTAssertEqual(restored, target)
        XCTAssertEqual(restored.position, 75)
        XCTAssertEqual(restored.createdAt, target.createdAt)
        XCTAssertEqual(restored.updatedAt, target.updatedAt)
        XCTAssertEqual(restored.dayKey, target.dayKey)
        XCTAssertEqual(restored.trackID, track.id)
        XCTAssertEqual(model.listeningJournal.count, 2)
        XCTAssertFalse(model.canUndoMiniPlayerListeningJournalDelete)
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Restored the deleted journal entry")
        XCTAssertFalse(model.undoMiniPlayerListeningJournalDelete())
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.nothingToUndo)
    }

    func testUndoDeleteIsSavedToTheLibraryStore() throws {
        let store = InMemoryLibraryStore()
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        let stored = PlayerViewModel(library: [track], controller: controller, libraryStore: store)
        stored.miniPlayerListeningJournalDraft = "Persist me"
        XCTAssertTrue(stored.addMiniPlayerListeningJournalEntry())
        let id = try XCTUnwrap(stored.listeningJournal.first?.id)
        XCTAssertTrue(stored.deleteMiniPlayerListeningJournalEntry(id: id))
        XCTAssertTrue(store.loadListeningJournal().isEmpty)
        XCTAssertTrue(stored.undoMiniPlayerListeningJournalDelete())
        XCTAssertEqual(store.loadListeningJournal().map(\.id), [id])
    }

    func testSavingANewEntryClearsTheUndoDeleteOffer() throws {
        model.miniPlayerListeningJournalDraft = "Old note"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let id = try XCTUnwrap(model.listeningJournal.first?.id)
        XCTAssertTrue(model.deleteMiniPlayerListeningJournalEntry(id: id))
        XCTAssertTrue(model.canUndoMiniPlayerListeningJournalDelete)
        model.miniPlayerListeningJournalDraft = "New note"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        XCTAssertFalse(model.canUndoMiniPlayerListeningJournalDelete)
        XCTAssertNil(model.miniPlayerListeningJournalUndoText)
        XCTAssertFalse(model.undoMiniPlayerListeningJournalDelete())
        XCTAssertEqual(model.listeningJournal.map(\.text), ["New note"])
    }

    func testEditingOrDeletingElsewhereClearsTheUndoDeleteOffer() throws {
        model.miniPlayerListeningJournalDraft = "First"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        model.miniPlayerListeningJournalDraft = "Second"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let first = try XCTUnwrap(model.listeningJournal.first { $0.text == "First" }?.id)
        let second = try XCTUnwrap(model.listeningJournal.first { $0.text == "Second" }?.id)
        XCTAssertTrue(model.deleteMiniPlayerListeningJournalEntry(id: first))
        XCTAssertTrue(model.canUndoMiniPlayerListeningJournalDelete)
        XCTAssertTrue(model.updateListeningJournalEntry(id: second, text: "Second edited", day: model.currentDate()))
        XCTAssertFalse(model.canUndoMiniPlayerListeningJournalDelete)

        model.miniPlayerListeningJournalDraft = "Third"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let third = try XCTUnwrap(model.listeningJournal.first { $0.text == "Third" }?.id)
        XCTAssertTrue(model.deleteMiniPlayerListeningJournalEntry(id: second))
        XCTAssertTrue(model.canUndoMiniPlayerListeningJournalDelete)
        XCTAssertTrue(model.deleteListeningJournalEntry(id: third))
        XCTAssertFalse(model.canUndoMiniPlayerListeningJournalDelete)
    }

    func testDeletingAgainMovesTheUndoDeleteOfferToTheLatestDeletion() throws {
        model.miniPlayerListeningJournalDraft = "Alpha"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        model.miniPlayerListeningJournalDraft = "Beta"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let alpha = try XCTUnwrap(model.listeningJournal.first { $0.text == "Alpha" })
        let beta = try XCTUnwrap(model.listeningJournal.first { $0.text == "Beta" })
        XCTAssertTrue(model.deleteMiniPlayerListeningJournalEntry(id: alpha.id))
        XCTAssertTrue(model.deleteMiniPlayerListeningJournalEntry(id: beta.id))
        XCTAssertEqual(model.miniPlayerListeningJournalUndoText, "Deleted the journal entry \u{201C}Beta\u{201D}")
        XCTAssertTrue(model.undoMiniPlayerListeningJournalDelete())
        XCTAssertEqual(model.listeningJournal.map(\.id), [beta.id])
        XCTAssertFalse(model.deleteMiniPlayerListeningJournalEntry(id: UUID()))
        XCTAssertFalse(model.canUndoMiniPlayerListeningJournalDelete)
    }

    private struct ExportWriteFailure: Error {}

    private func temporaryExportDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mini-journal-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func testExportingVisibleNotesWritesFilteredMarkdownToTheChosenFile() throws {
        let directory = try temporaryExportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertFalse(model.canExportVisibleMiniPlayerListeningJournalNotes)
        let emptyURL = directory.appendingPathComponent("empty.md")
        XCTAssertFalse(model.exportVisibleMiniPlayerListeningJournalNotes(format: .markdown, to: emptyURL))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.nothingVisibleToExport)
        XCTAssertFalse(FileManager.default.fileExists(atPath: emptyURL.path))

        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 95))
        model.miniPlayerListeningJournalDraft = "Key argument"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Other moment", day: model.currentDate(), trackID: other.id, position: 40))
        let today = ListeningStatisticsLog.dayKey(for: model.currentDate())

        XCTAssertTrue(model.canExportVisibleMiniPlayerListeningJournalNotes)
        let currentURL = directory.appendingPathComponent("current.md")
        XCTAssertTrue(model.exportVisibleMiniPlayerListeningJournalNotes(format: .markdown, to: currentURL))
        XCTAssertEqual(
            try String(contentsOf: currentURL, encoding: .utf8),
            "# Listening Journal\n\n## Episode 1\n- \(today) at 1:35: Key argument\n"
        )
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Exported 1 visible journal entry as Markdown to current.md")

        model.miniPlayerListeningJournalScope = .allEpisodes
        let allURL = directory.appendingPathComponent("all.md")
        XCTAssertTrue(model.exportVisibleMiniPlayerListeningJournalNotes(format: .markdown, to: allURL))
        let all = try String(contentsOf: allURL, encoding: .utf8)
        XCTAssertTrue(all.contains("## Episode 1\n- \(today) at 1:35: Key argument"))
        XCTAssertTrue(all.contains("## Episode 2\n- \(today) at 0:40: Other moment"))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Exported 2 visible journal entries as Markdown to all.md")

        model.miniPlayerListeningJournalSearchText = "Other moment"
        let searchURL = directory.appendingPathComponent("search.md")
        XCTAssertTrue(model.exportVisibleMiniPlayerListeningJournalNotes(format: .markdown, to: searchURL))
        let searched = try String(contentsOf: searchURL, encoding: .utf8)
        XCTAssertTrue(searched.contains("Other moment"))
        XCTAssertFalse(searched.contains("Key argument"))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Exported 1 visible journal entry as Markdown to search.md")

        model.miniPlayerListeningJournalSearchText = "zzz"
        XCTAssertFalse(model.canExportVisibleMiniPlayerListeningJournalNotes)
        let noneURL = directory.appendingPathComponent("none.md")
        XCTAssertFalse(model.exportVisibleMiniPlayerListeningJournalNotes(format: .markdown, to: noneURL))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, MiniPlayerListeningJournalText.nothingVisibleToExport)
        XCTAssertFalse(FileManager.default.fileExists(atPath: noneURL.path))
    }

    func testExportingVisibleNotesAsPlainTextWritesNotesWithoutMarkdownMarkers() throws {
        let directory = try temporaryExportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 95))
        model.miniPlayerListeningJournalDraft = "Key argument"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let today = ListeningStatisticsLog.dayKey(for: model.currentDate())

        let url = directory.appendingPathComponent("notes.txt")
        XCTAssertTrue(model.exportVisibleMiniPlayerListeningJournalNotes(format: .plainText, to: url))
        XCTAssertEqual(
            try String(contentsOf: url, encoding: .utf8),
            "Listening Journal\n\nEpisode 1\n\(today) at 1:35: Key argument\n"
        )
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Exported 1 visible journal entry as plain text to notes.txt")
    }

    func testSuggestedExportFileNameFollowsTheScopeEpisodeAndToday() {
        let today = ListeningStatisticsLog.dayKey(for: model.currentDate())
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertEqual(
            model.suggestedMiniPlayerListeningJournalExportFileName(format: .markdown),
            "listening-journal-episode-1-\(today).md"
        )
        XCTAssertTrue(model.playFromLibrary(trackID: other.id))
        XCTAssertEqual(
            model.suggestedMiniPlayerListeningJournalExportFileName(format: .markdown),
            "listening-journal-episode-1-\(today).md"
        )
        XCTAssertEqual(
            model.suggestedMiniPlayerListeningJournalExportFileName(format: .markdown),
            "listening-journal-episode-2-\(today).md"
        )
        model.miniPlayerListeningJournalScope = .allEpisodes
        XCTAssertEqual(
            model.suggestedMiniPlayerListeningJournalExportFileName(format: .plainText),
            "listening-journal-all-episodes-\(today).txt"
        )
    }

    func testAFailedExportReportsTheFileNameAndKeepsTheJournal() throws {
        let directory = try temporaryExportDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        model.miniPlayerListeningJournalDraft = "Key argument"
        XCTAssertTrue(model.addMiniPlayerListeningJournalEntry())
        let before = model.listeningJournal

        let url = directory.appendingPathComponent("blocked.md")
        XCTAssertFalse(model.exportVisibleMiniPlayerListeningJournalNotes(format: .markdown, to: url) { _, _ in
            throw ExportWriteFailure()
        })
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Could not export the visible journal entries to blocked.md")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))

        let missingFolder = directory.appendingPathComponent("missing").appendingPathComponent("notes.md")
        XCTAssertFalse(model.exportVisibleMiniPlayerListeningJournalNotes(format: .markdown, to: missingFolder))
        XCTAssertEqual(model.miniPlayerListeningJournalStatusText, "Could not export the visible journal entries to notes.md")
        XCTAssertEqual(model.listeningJournal, before)
    }
}
