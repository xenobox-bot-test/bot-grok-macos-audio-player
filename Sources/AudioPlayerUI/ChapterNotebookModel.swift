import Combine
import Foundation
import AudioPlayerCore

public struct ChapterNotebookEpisode: Identifiable, Equatable {
    public let id: UUID
    public let title: String
}

public struct ChapterNotebookChapter: Identifiable, Equatable {
    public let id: UUID
    public let title: String
}

@MainActor
public final class ChapterNotebookModel: ObservableObject {
    @Published public private(set) var state = ChapterNotebookState()
    @Published public private(set) var draft: ChapterNotebookDraft?
    @Published public private(set) var draftUnsaved = false
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var deletedNote: ChapterNotebookNote?

    private var store: StudyFileStore<ChapterNotebookState>?
    private weak var player: PlayerViewModel?
    private let now: () -> Date

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    public func attach(_ store: StudyFileStore<ChapterNotebookState>) {
        self.store = store
        deletedNote = nil
        do {
            state = try store.load() ?? ChapterNotebookState()
            draft = state.draft
            draftUnsaved = false
            loadFailed = false
            errorText = nil
        } catch {
            state = ChapterNotebookState()
            draft = nil
            draftUnsaved = false
            loadFailed = true
            errorText = "Could not read the chapter notebook: \(error.localizedDescription)"
        }
    }

    public func connect(player: PlayerViewModel) {
        self.player = player
    }

    public var filteredNotes: [ChapterNotebookNote] {
        ChapterNotebook.filtered(state.notes, by: state.filter)
    }

    public var libraryTracks: [AudioTrack] {
        player?.batchTranscriptChapterTracks ?? []
    }

    public var episodes: [ChapterNotebookEpisode] {
        var result: [ChapterNotebookEpisode] = []
        var seen = Set<UUID>()
        if let player {
            for track in player.batchTranscriptChapterTracks where seen.insert(track.id).inserted {
                result.append(ChapterNotebookEpisode(id: track.id, title: player.displayTitle(for: track)))
            }
        }
        for note in state.notes where seen.insert(note.trackID).inserted {
            result.append(ChapterNotebookEpisode(id: note.trackID, title: note.episodeTitle + " (unavailable)"))
        }
        return result
    }

    public var allTags: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for note in state.notes {
            for tag in note.tags where seen.insert(ChapterNotebook.key(tag)).inserted {
                result.append(tag)
            }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public var filterChapters: [ChapterNotebookChapter] {
        guard let trackID = state.filter.trackID else { return [] }
        var result: [ChapterNotebookChapter] = []
        var seen = Set<UUID>()
        for candidate in chapters(for: trackID) where seen.insert(candidate.chapter.id).inserted {
            result.append(ChapterNotebookChapter(id: candidate.chapter.id, title: candidate.chapter.title))
        }
        for note in state.notes where note.trackID == trackID {
            if let id = note.chapterID, seen.insert(id).inserted {
                result.append(ChapterNotebookChapter(id: id, title: note.chapterTitle ?? "Chapter"))
            }
        }
        return result
    }

    public func isAvailable(_ note: ChapterNotebookNote) -> Bool {
        player?.batchTranscriptChapterTrack(note.trackID) != nil
    }

    private func chapters(for trackID: UUID) -> [ChapterPlaylistCandidate] {
        guard let player else { return [] }
        return player.chapterPlaylists.candidates(for: trackID, player: player)
    }

    @discardableResult
    public func beginDraft(trackID: UUID? = nil, wholeEpisode: Bool = false) -> Bool {
        guard !loadFailed else { return fail("Recover the chapter notebook before writing notes") }
        guard let player else { return fail("The player is not available") }
        if let draft {
            if hasContent(draft) {
                return fail("Save or discard your current draft before starting another note")
            }
        }
        let track: AudioTrack?
        if let trackID {
            track = player.batchTranscriptChapterTrack(trackID)
        } else {
            track = player.currentTrack ?? player.library.first
        }
        guard let track else {
            return fail("Add or select an episode before writing a note")
        }
        var position: TimeInterval = 0
        if player.currentTrack?.id == track.id, player.currentTime.isFinite {
            position = max(0, player.currentTime)
        }
        let value = ChapterNotebookDraft(
            trackID: track.id,
            episodeTitle: player.displayTitle(for: track),
            wholeEpisode: wholeEpisode,
            startText: ChapterNotebook.editableTime(position),
            kind: wholeEpisode ? .note : .highlight
        )
        return setDraft(value)
    }

    @discardableResult
    public func beginChapterDraft(_ candidate: ChapterPlaylistCandidate) -> Bool {
        guard !loadFailed else { return fail("Recover the chapter notebook before writing notes") }
        if let draft, hasContent(draft) {
            return fail("Save or discard your current draft before starting another note")
        }
        guard let player, let track = player.batchTranscriptChapterTrack(candidate.chapter.trackID) else {
            return fail("This episode is no longer in your library")
        }
        return setDraft(ChapterNotebookDraft(
            trackID: track.id,
            episodeTitle: player.displayTitle(for: track),
            startText: ChapterNotebook.editableTime(candidate.chapter.startTime),
            endText: candidate.endTime.map { ChapterNotebook.editableTime($0) } ?? "",
            kind: .note
        ))
    }

    public func availableChapters(for trackID: UUID) -> [ChapterPlaylistCandidate] {
        chapters(for: trackID)
    }

    @discardableResult
    public func edit(_ id: UUID) -> Bool {
        guard !loadFailed else { return fail("Recover the chapter notebook before editing notes") }
        guard let note = state.notes.first(where: { $0.id == id }) else {
            return fail("This note no longer exists")
        }
        if let draft {
            if draft.editingID == id { return true }
            if hasContent(draft) {
                return fail("Save or discard your current draft before editing another note")
            }
        }
        return setDraft(ChapterNotebookDraft(note: note))
    }

    @discardableResult
    public func changeDraft(_ change: (inout ChapterNotebookDraft) -> Void) -> Bool {
        guard !loadFailed else { return fail("Recover the chapter notebook before writing notes") }
        guard var value = draft else { return false }
        change(&value)
        return setDraft(value)
    }

    @discardableResult
    public func chooseDraftEpisode(_ trackID: UUID) -> Bool {
        guard let player, let track = player.batchTranscriptChapterTrack(trackID) else {
            return fail("This episode is no longer in your library")
        }
        return changeDraft { value in
            guard value.trackID != trackID else { return }
            value.trackID = trackID
            value.episodeTitle = player.displayTitle(for: track)
            value.startText = "0:00"
            value.endText = ""
        }
    }

    @discardableResult
    public func captureCurrentTime(asEnd: Bool = false) -> Bool {
        guard let player, let draft else { return fail("Start a note before capturing a time") }
        guard player.currentTrack?.id == draft.trackID else {
            return fail("Play this note's episode to capture the current listening time")
        }
        let time = player.currentTime
        guard time.isFinite, time >= 0 else {
            return fail("The current listening time is not available")
        }
        return changeDraft { value in
            value.wholeEpisode = false
            if asEnd {
                value.endText = ChapterNotebook.editableTime(time)
            } else {
                value.startText = ChapterNotebook.editableTime(time)
            }
        }
    }

    @discardableResult
    public func retrySavingDraft() -> Bool {
        guard let draft else { return false }
        return setDraft(draft)
    }

    @discardableResult
    public func discardDraft() -> Bool {
        var next = state
        next.draft = nil
        guard persist(next, replaceDraft: true) else { return false }
        draft = nil
        draftUnsaved = false
        statusText = nil
        return true
    }

    private func hasContent(_ value: ChapterNotebookDraft) -> Bool {
        value.editingID != nil
            || !value.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !value.tagsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func setDraft(_ value: ChapterNotebookDraft) -> Bool {
        draft = value
        var next = state
        next.draft = value
        guard persist(next) else {
            draftUnsaved = true
            return false
        }
        draftUnsaved = false
        return true
    }

    @discardableResult
    public func saveDraft() -> UUID? {
        guard !loadFailed else {
            _ = fail("Recover the chapter notebook before writing notes")
            return nil
        }
        guard let draft else { return nil }
        do {
            let text = EpisodeNote.normalizedText(draft.text)
            guard !text.isEmpty else {
                throw ChapterPlaylistError.invalid("Write some text before saving the note")
            }
            guard text.count <= ChapterNotebook.maximumTextLength else {
                throw ChapterPlaylistError.invalid("Use 10,000 characters or fewer for each note")
            }
            let tags = try ChapterNotebook.parseTags(draft.tagsText)
            let existing = draft.editingID.flatMap { id in state.notes.first { $0.id == id } }
            if draft.editingID != nil && existing == nil {
                throw ChapterPlaylistError.invalid("The note you were editing was deleted. Discard this draft or restore the note")
            }
            let track = player?.batchTranscriptChapterTrack(draft.trackID)
            if track == nil && existing?.trackID != draft.trackID {
                throw ChapterPlaylistError.invalid("This episode is no longer in your library. Choose another episode")
            }

            var start: TimeInterval?
            var end: TimeInterval?
            if !draft.wholeEpisode {
                guard let parsed = ChapterPlaylistState.parseTime(draft.startText), parsed <= 20_000_000 else {
                    throw ChapterPlaylistError.invalid("Enter a start time such as 1:30 or 1:02:30")
                }
                start = parsed
                let endText = draft.endText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !endText.isEmpty {
                    guard let parsedEnd = ChapterPlaylistState.parseTime(endText), parsedEnd <= 20_000_000 else {
                        throw ChapterPlaylistError.invalid("Enter an end time such as 2:00")
                    }
                    guard parsedEnd > parsed else {
                        throw ChapterPlaylistError.invalid("The end time must be after the start time")
                    }
                    end = parsedEnd
                }
                if let track, track.duration > 0 {
                    guard parsed < track.duration else {
                        throw ChapterPlaylistError.invalid("The start time must be before the end of the episode")
                    }
                    if let end, end > track.duration {
                        throw ChapterPlaylistError.invalid("The end time is beyond the end of the episode")
                    }
                }
            }

            let date = now()
            var note = existing ?? ChapterNotebookNote(
                trackID: draft.trackID,
                episodeTitle: draft.episodeTitle,
                text: text,
                createdAt: date
            )
            note.trackID = draft.trackID
            note.position = start
            note.endPosition = end
            note.kind = draft.kind
            note.text = text
            note.tags = tags
            note.updatedAt = date
            if draft.kind != .question { note.resolved = false }
            if let track, let player {
                note.episodeTitle = player.displayTitle(for: track)
                assignChapter(to: &note)
            } else if start == nil {
                note.chapterID = nil
                note.chapterTitle = nil
            }

            var next = state
            if let index = next.notes.firstIndex(where: { $0.id == note.id }) {
                next.notes[index] = note
            } else {
                next.notes.append(note)
            }
            next.draft = nil
            guard persist(next, replaceDraft: true) else { return nil }
            self.draft = nil
            draftUnsaved = false
            statusText = existing == nil ? "Saved note" : "Updated note"
            return note.id
        } catch {
            _ = fail(error.localizedDescription)
            return nil
        }
    }

    private func assignChapter(to note: inout ChapterNotebookNote) {
        note.chapterID = nil
        note.chapterTitle = nil
        guard let position = note.position else { return }
        let ordered = chapters(for: note.trackID)
        if let chapter = ordered.last(where: { $0.chapter.startTime <= position }) {
            note.chapterID = chapter.chapter.id
            note.chapterTitle = chapter.chapter.title
        }
    }

    @discardableResult
    public func togglePinned(_ id: UUID) -> Bool {
        modify(id) { $0.pinned.toggle() }
    }

    @discardableResult
    public func toggleResolved(_ id: UUID) -> Bool {
        guard state.notes.first(where: { $0.id == id })?.kind == .question else {
            return fail("Only questions can be marked as resolved")
        }
        return modify(id) { $0.resolved.toggle() }
    }

    private func modify(_ id: UUID, _ change: (inout ChapterNotebookNote) -> Void) -> Bool {
        var next = state
        guard let index = next.notes.firstIndex(where: { $0.id == id }) else {
            return fail("This note no longer exists")
        }
        change(&next.notes[index])
        next.notes[index].updatedAt = now()
        return persist(next)
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard let note = state.notes.first(where: { $0.id == id }) else {
            return fail("This note no longer exists")
        }
        guard draft?.editingID != id else {
            return fail("Save or discard the draft before deleting this note")
        }
        var next = state
        next.notes.removeAll { $0.id == id }
        guard persist(next) else { return false }
        deletedNote = note
        statusText = "Deleted note"
        return true
    }

    @discardableResult
    public func undoDelete() -> Bool {
        guard let note = deletedNote else { return fail("There is no deleted note to restore") }
        var next = state
        guard !next.notes.contains(where: { $0.id == note.id }) else {
            return fail("This note already exists")
        }
        next.notes.append(note)
        guard persist(next) else { return false }
        deletedNote = nil
        statusText = "Restored note"
        return true
    }

    @discardableResult
    public func relink(_ id: UUID, to trackID: UUID) -> Bool {
        guard let player, let track = player.batchTranscriptChapterTrack(trackID) else {
            return fail("Choose an episode that is in your library")
        }
        guard draft?.editingID != id else {
            return fail("Save or discard the draft before moving this note")
        }
        var next = state
        guard let index = next.notes.firstIndex(where: { $0.id == id }) else {
            return fail("This note no longer exists")
        }
        var note = next.notes[index]
        if track.duration > 0 {
            if let start = note.position, start >= track.duration {
                return fail("This note starts after the end of the chosen episode")
            }
            if let end = note.endPosition, end > track.duration {
                return fail("This note ends after the end of the chosen episode")
            }
        }
        note.trackID = trackID
        note.episodeTitle = player.displayTitle(for: track)
        note.updatedAt = now()
        assignChapter(to: &note)
        next.notes[index] = note
        guard persist(next) else { return false }
        statusText = "Moved note to \(note.episodeTitle)"
        return true
    }

    @discardableResult
    public func play(_ id: UUID) -> Bool {
        guard let player else { return fail("The player is not available") }
        guard let note = state.notes.first(where: { $0.id == id }) else {
            return fail("This note no longer exists")
        }
        guard let track = player.batchTranscriptChapterTrack(note.trackID) else {
            return fail("This episode is no longer available. Move the note to another episode")
        }
        let position = note.position ?? 0
        if track.duration > 0 && position >= track.duration {
            return fail("This note starts after the end of the episode")
        }
        player.chapterPlaylists.pendingAlerts.quickChoices.stopPreview(resume: false)
        if player.chapterPlaylists.isActive {
            player.chapterPlaylists.stop()
        }
        guard player.playFromLibrary(trackID: track.id) else {
            return fail("Could not play \(note.episodeTitle). Check that the audio file is available")
        }
        guard player.seek(to: position) else {
            _ = player.controller.pause()
            player.refresh()
            return fail("Could not move to the saved note time")
        }
        errorText = nil
        statusText = "Playing \(note.episodeTitle) from \(SharedChapterPlaylist.timestamp(position))"
        return true
    }

    @discardableResult
    public func updateFilter(_ change: (inout ChapterNotebookFilter) -> Void) -> Bool {
        guard !loadFailed else { return false }
        var next = state
        change(&next.filter)
        if next.filter.trackID == nil {
            next.filter.chapterID = nil
        } else if next.filter.trackID != state.filter.trackID,
                  next.filter.chapterID == state.filter.chapterID {
            next.filter.chapterID = nil
        }
        guard next != state else { return true }
        if persist(next) { return true }
        state.filter = next.filter
        return false
    }

    @discardableResult
    public func clearFilter() -> Bool {
        updateFilter { filter in
            let sort = filter.sort
            filter = ChapterNotebookFilter()
            filter.sort = sort
        }
    }

    @discardableResult
    public func setExportFormat(_ format: ChapterNotebookExportFormat) -> Bool {
        var next = state
        next.exportFormat = format
        return persist(next)
    }

    public func exportText() -> String? {
        do {
            let text = try ChapterNotebook.export(filteredNotes, format: state.exportFormat)
            return text
        } catch {
            _ = fail(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        guard let text = exportText() else { return false }
        do {
            if let store, store.fileURL.standardizedFileURL == url.standardizedFileURL {
                throw ChapterPlaylistError.invalid("Choose a different file. This file stores your notebook")
            }
            try Data(text.utf8).write(to: url, options: .atomic)
            errorText = nil
            let count = filteredNotes.count
            statusText = "Exported \(count) \(count == 1 ? "note" : "notes") to \(url.lastPathComponent)"
            return true
        } catch {
            return fail("Could not export notes: \(error.localizedDescription)")
        }
    }

    public func reportCopied(_ copied: Bool) {
        if copied {
            errorText = nil
            statusText = "Copied notes to the clipboard"
        } else {
            _ = fail("Could not copy notes to the clipboard")
        }
    }

    @discardableResult
    public func recoverUnreadableNotebook() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = ChapterNotebookState()
            try store.save(empty)
            state = empty
            draft = nil
            draftUnsaved = false
            loadFailed = false
            errorText = nil
            statusText = "The chapter notebook was reset and the unreadable file was backed up"
            return true
        } catch {
            return fail("Could not recover the chapter notebook: \(error.localizedDescription)")
        }
    }

    public func clearError() {
        if !loadFailed { errorText = nil }
    }

    func persistArchivedNotebook(_ next: ChapterNotebookState) -> Bool {
        persist(next)
    }

    private func persist(_ next: ChapterNotebookState, replaceDraft: Bool = false) -> Bool {
        guard !loadFailed else {
            return fail("Recover the chapter notebook before making changes")
        }
        var value = next
        if draftUnsaved && !replaceDraft {
            value.draft = draft
        }
        do {
            try store?.save(value)
            state = value
            draftUnsaved = false
            errorText = nil
            return true
        } catch {
            return fail("Could not save the chapter notebook: \(error.localizedDescription)")
        }
    }

    @discardableResult
    private func fail(_ message: String) -> Bool {
        errorText = message
        return false
    }
}
