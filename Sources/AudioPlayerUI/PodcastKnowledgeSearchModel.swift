import AppKit
import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class PodcastKnowledgeSearchModel: ObservableObject {
    @Published public var query = KnowledgeQuery()
    @Published public private(set) var results: [KnowledgeResult] = []
    @Published public private(set) var state = KnowledgeSearchState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var warnings: [String] = []
    @Published public private(set) var loadFailed = false
    @Published public private(set) var isSearching = false
    @Published public private(set) var indexedCount = 0
    @Published public private(set) var lastIndexedAt: Date?
    @Published public var selectedID: String?
    @Published public var selectedForExport = Set<String>()
    @Published public var showingQuotes = false

    private var store: StudyFileStore<KnowledgeSearchState>?
    private weak var player: PlayerViewModel?
    private var index: [KnowledgeIndexedDocument] = []
    private var searchTask: Task<Void, Never>?
    private var generation = UUID()
    private let now: () -> Date

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    deinit {
        searchTask?.cancel()
    }

    public func attach(_ store: StudyFileStore<KnowledgeSearchState>) {
        cancelSearch()
        self.store = store
        reload()
    }

    public func connect(player: PlayerViewModel) {
        if self.player !== player {
            cancelSearch()
            index = []
            results = []
            indexedCount = 0
            lastIndexedAt = nil
        }
        self.player = player
    }

    public func reload() {
        guard let store else { return }
        do {
            state = try store.load() ?? KnowledgeSearchState()
            query = state.lastQuery
            loadFailed = false
            errorText = nil
        } catch {
            loadFailed = true
            errorText = "Could not read saved searches: \(error.localizedDescription)"
        }
    }

    public var selectedResult: KnowledgeResult? {
        if let selectedID, let result = results.first(where: { $0.id == selectedID }) {
            return result
        }
        if showingQuotes, let selectedID,
           let quote = state.quotes.first(where: { $0.document.id == selectedID }) {
            return KnowledgeResult(document: quote.document, score: 0, excerpt: quote.document.text, matchedTerms: [])
        }
        return nil
    }

    public var shows: [String] {
        Array(Set(index.map { $0.document.show }.filter { !$0.isEmpty }))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public var tags: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in index {
            for tag in item.document.tags where seen.insert(KnowledgeSearch.fold(tag)).inserted {
                result.append(tag)
            }
        }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public var episodes: [ChapterNotebookEpisode] {
        var seen = Set<UUID>()
        var result: [ChapterNotebookEpisode] = []
        for item in index {
            if let id = item.document.trackID, seen.insert(id).inserted {
                result.append(ChapterNotebookEpisode(id: id, title: item.document.episodeTitle))
            }
        }
        return result
    }

    public var savedSearches: [KnowledgeSavedSearch] {
        state.savedSearches.sorted {
            if $0.pinned != $1.pinned { return $0.pinned }
            return $0.createdAt < $1.createdAt
        }
    }

    public func count(of kind: KnowledgeKind) -> Int {
        results.filter { $0.document.kind == kind }.count
    }

    @discardableResult
    private func commit(_ next: KnowledgeSearchState) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved searches before making changes"
            return false
        }
        guard next != state else { return true }
        do {
            try next.validate()
            try store?.save(next)
            state = next
            errorText = nil
            return true
        } catch {
            errorText = "Could not save searches: \(error.localizedDescription)"
            return false
        }
    }

    public func recoverUnreadableSearches() {
        guard loadFailed, let store else { return }
        do {
            let empty = KnowledgeSearchState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            statusText = "Saved searches were reset and the unreadable file was backed up"
        } catch {
            errorText = "Could not recover saved searches: \(error.localizedDescription)"
        }
    }

    public func rebuildIndex(refreshTranscripts: Bool = false) {
        guard let player else {
            errorText = "The player is not available"
            return
        }
        let lists = player.chapterPlaylists
        var documents: [KnowledgeDocument] = []
        var problems: [String] = []
        var order = 0
        var episodeOrder: [UUID: Int] = [:]
        var titles: [UUID: String] = [:]
        var shows: [UUID: String] = [:]
        let archived = Set(lists.archive.state.archived.map { $0.id })
        let hidden = Set(player.hiddenTracks.map { $0.trackID })

        for track in player.batchTranscriptChapterTracks {
            let title = player.displayTitle(for: track)
            let show = track.album ?? track.artist ?? ""
            episodeOrder[track.id] = order
            titles[track.id] = title
            shows[track.id] = show
            let isArchived = archived.contains(track.id) || hidden.contains(track.id)
            documents.append(KnowledgeDocument(
                id: "episode:" + track.id.uuidString,
                kind: .episode,
                trackID: track.id,
                episodeTitle: title,
                show: show,
                title: title,
                text: [track.artist, track.album].compactMap { $0 }.joined(separator: " · "),
                position: 0,
                archived: isArchived,
                order: order
            ))
            for candidate in lists.candidates(for: track.id, player: player) {
                documents.append(KnowledgeDocument(
                    id: "chapter:" + track.id.uuidString + ":" + candidate.chapter.id.uuidString,
                    kind: .chapter,
                    trackID: track.id,
                    episodeTitle: title,
                    show: show,
                    title: candidate.chapter.title,
                    position: candidate.chapter.startTime,
                    endPosition: candidate.endTime,
                    archived: isArchived,
                    order: order
                ))
            }
            let transcript = player.batchTranscript(for: track, refreshMissing: refreshTranscripts)
            if transcript.status == .unreadable {
                problems.append("Could not read the transcript for \(title)")
            }
            for cue in transcript.cues where cue.startTime.isFinite && cue.startTime >= 0 {
                documents.append(KnowledgeDocument(
                    id: "transcript:" + track.id.uuidString + ":" + String(cue.id),
                    kind: .transcript,
                    trackID: track.id,
                    episodeTitle: title,
                    show: show,
                    title: String(cue.text.prefix(80)),
                    text: cue.text,
                    position: cue.startTime,
                    endPosition: cue.endTime.isFinite ? cue.endTime : nil,
                    archived: isArchived,
                    order: order
                ))
            }
            order += 1
        }

        func episodeTitle(_ id: UUID, fallback: String) -> String {
            titles[id] ?? fallback
        }

        func isHidden(_ id: UUID) -> Bool {
            archived.contains(id) || hidden.contains(id)
        }

        func sequence(_ id: UUID) -> Int {
            episodeOrder[id] ?? order
        }

        func addNote(_ note: ChapterNotebookNote, preserved: Bool = false) {
            let kind: KnowledgeKind
            switch note.kind {
            case .note: kind = .note
            case .highlight: kind = .highlight
            case .question: kind = .question
            }
            let firstLine = note.text.components(separatedBy: .newlines).first ?? note.text
            documents.append(KnowledgeDocument(
                id: "note:" + note.id.uuidString,
                kind: kind,
                trackID: note.trackID,
                episodeTitle: episodeTitle(note.trackID, fallback: note.episodeTitle),
                show: shows[note.trackID] ?? "",
                title: String(firstLine.prefix(100)),
                text: note.text,
                position: note.position,
                endPosition: note.endPosition,
                tags: note.tags,
                noteID: preserved ? nil : note.id,
                date: note.updatedAt,
                archived: preserved || isHidden(note.trackID),
                resolved: note.resolved,
                order: sequence(note.trackID)
            ))
        }

        for note in lists.notebook.state.notes { addNote(note) }
        for item in lists.archive.state.archived {
            if titles[item.id] == nil {
                titles[item.id] = item.title
                shows[item.id] = item.show
                documents.append(KnowledgeDocument(
                    id: "episode:" + item.id.uuidString,
                    kind: .episode,
                    trackID: item.id,
                    episodeTitle: item.title,
                    show: item.show,
                    title: item.title,
                    position: 0,
                    date: item.archivedAt,
                    archived: true,
                    order: order
                ))
                for chapter in item.chapters {
                    documents.append(KnowledgeDocument(
                        id: "chapter:" + item.id.uuidString + ":" + chapter.id.uuidString,
                        kind: .chapter,
                        trackID: item.id,
                        episodeTitle: item.title,
                        show: item.show,
                        title: chapter.title,
                        position: chapter.startTime,
                        archived: true,
                        order: order
                    ))
                }
            }
            let existing = Set(lists.notebook.state.notes.map { $0.id })
            for note in item.notes where !existing.contains(note.id) {
                addNote(note, preserved: true)
            }
        }

        for segment in lists.loopPractice.state.segments {
            documents.append(KnowledgeDocument(
                id: "loop:" + segment.id.uuidString,
                kind: .loop,
                trackID: segment.trackID,
                episodeTitle: episodeTitle(segment.trackID, fallback: segment.episodeTitle),
                show: shows[segment.trackID] ?? "",
                title: segment.title,
                text: segment.note,
                position: segment.start,
                endPosition: segment.end,
                date: segment.lastPracticed,
                archived: isHidden(segment.trackID),
                resolved: segment.completed,
                order: sequence(segment.trackID)
            ))
        }

        for bookmark in player.bookmarkStore.bookmarks {
            documents.append(KnowledgeDocument(
                id: "bookmark:" + bookmark.id.uuidString,
                kind: .bookmark,
                trackID: bookmark.trackID,
                episodeTitle: titles[bookmark.trackID] ?? "Unavailable Episode",
                show: shows[bookmark.trackID] ?? "",
                title: bookmark.title,
                text: bookmark.note ?? "",
                position: bookmark.time,
                archived: isHidden(bookmark.trackID),
                order: sequence(bookmark.trackID)
            ))
        }

        for clip in lists.snippets.state.clips where clip.deletedAt == nil {
            let text = ([clip.cardText] + clip.captions.map { $0.text })
                .filter { !$0.isEmpty }.joined(separator: "\n")
            documents.append(KnowledgeDocument(
                id: "clip:" + clip.id.uuidString,
                kind: .clip,
                trackID: clip.trackID,
                episodeTitle: episodeTitle(clip.trackID, fallback: clip.episodeTitle),
                show: shows[clip.trackID] ?? "",
                title: clip.title,
                text: text,
                position: clip.start,
                endPosition: clip.end,
                tags: clip.tags,
                date: clip.updatedAt,
                archived: isHidden(clip.trackID),
                order: sequence(clip.trackID)
            ))
        }

        for routine in lists.listeningRoutines.state.routines {
            documents.append(KnowledgeDocument(
                id: "routine:" + routine.id.uuidString,
                kind: .routine,
                trackID: routine.items.first?.key.trackID,
                episodeTitle: routine.items.first?.episodeTitle ?? "",
                show: routine.items.first?.show ?? "",
                title: routine.name,
                text: ([routine.notes] + routine.items.map { $0.title }).filter { !$0.isEmpty }.joined(separator: "\n"),
                position: routine.items.first?.start,
                date: routine.updatedAt,
                order: order
            ))
        }

        if lists.notebook.loadFailed { problems.append("The chapter notebook could not be read") }
        if lists.loopPractice.loadFailed { problems.append("Saved loop practice could not be read") }
        if lists.archive.loadFailed { problems.append("The episode archive could not be read") }
        if lists.snippets.loadFailed { problems.append("Saved audio clips could not be read") }
        if lists.listeningRoutines.loadFailed { problems.append("Saved listening routines could not be read") }

        index = KnowledgeSearch.index(documents)
        indexedCount = index.count
        warnings = problems
        lastIndexedAt = now()
    }

    public func scheduleSearch() {
        searchTask?.cancel()
        let token = UUID()
        generation = token
        let current = query
        let snapshot = index
        isSearching = true
        searchTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: 180_000_000)
                let found = try await Task.detached(priority: .userInitiated) {
                    try KnowledgeSearch.search(snapshot, query: current)
                }.value
                guard let self, !Task.isCancelled, self.generation == token else { return }
                self.apply(found)
                self.isSearching = false
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.generation == token else { return }
                self.isSearching = false
                self.errorText = error.localizedDescription
            }
        }
    }

    @discardableResult
    public func searchNow(record: Bool = false) -> Bool {
        cancelSearch()
        do {
            let found = try KnowledgeSearch.search(index, query: query)
            apply(found)
            if !loadFailed { errorText = nil }
            if record { return recordSearch() }
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func apply(_ found: [KnowledgeResult]) {
        results = found
        let ids = Set(found.map { $0.id })
        selectedForExport.formIntersection(ids)
        if !showingQuotes, let selectedID, !ids.contains(selectedID) {
            self.selectedID = nil
        }
    }

    public func cancelSearch() {
        searchTask?.cancel()
        searchTask = nil
        generation = UUID()
        isSearching = false
    }

    @discardableResult
    public func recordSearch() -> Bool {
        guard !query.isEmpty else { return true }
        var next = state
        if next.rememberHistory {
            next.lastQuery = query
            next.recent.removeAll { $0.query == query }
            next.recent.insert(KnowledgeRecentSearch(query: query, date: now()), at: 0)
            if next.recent.count > 30 {
                next.recent = Array(next.recent.prefix(30))
            }
        }
        return commit(next)
    }

    public func clearQuery() {
        query = KnowledgeQuery()
        showingQuotes = false
        selectedID = nil
        _ = searchNow()
    }

    public func toggleKind(_ kind: KnowledgeKind) {
        if let index = query.kinds.firstIndex(of: kind) {
            query.kinds.remove(at: index)
        } else {
            query.kinds.append(kind)
        }
    }

    @discardableResult
    public func saveCurrentSearch(name: String) -> UUID? {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 120 else {
            errorText = "Enter a saved search name of 1 to 120 characters"
            return nil
        }
        guard !query.isEmpty else {
            errorText = "Enter a search or choose filters before saving"
            return nil
        }
        guard !state.savedSearches.contains(where: { KnowledgeSearch.fold($0.name) == KnowledgeSearch.fold(value) }) else {
            errorText = "A saved search with this name already exists"
            return nil
        }
        var next = state
        let saved = KnowledgeSavedSearch(name: value, query: query, date: now())
        next.savedSearches.append(saved)
        guard commit(next) else { return nil }
        statusText = "Saved search \(value)"
        return saved.id
    }

    public func useSavedSearch(_ id: UUID) {
        guard let index = state.savedSearches.firstIndex(where: { $0.id == id }) else { return }
        query = state.savedSearches[index].query
        showingQuotes = false
        _ = searchNow(record: true)
        var next = state
        next.savedSearches[index].lastUsedAt = now()
        _ = commit(next)
    }

    public func updateSavedSearch(_ id: UUID) {
        guard let index = state.savedSearches.firstIndex(where: { $0.id == id }) else { return }
        guard !query.isEmpty else {
            errorText = "Enter a search or choose filters before updating"
            return
        }
        var next = state
        next.savedSearches[index].query = query
        if commit(next) { statusText = "Updated the saved search" }
    }

    public func renameSavedSearch(_ id: UUID, to name: String) {
        guard let index = state.savedSearches.firstIndex(where: { $0.id == id }) else { return }
        var next = state
        next.savedSearches[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = commit(next)
    }

    public func togglePin(_ id: UUID) {
        guard let index = state.savedSearches.firstIndex(where: { $0.id == id }) else { return }
        var next = state
        next.savedSearches[index].pinned.toggle()
        _ = commit(next)
    }

    public func deleteSavedSearch(_ id: UUID) {
        var next = state
        next.savedSearches.removeAll { $0.id == id }
        _ = commit(next)
    }

    public func useRecent(_ id: UUID) {
        guard let recent = state.recent.first(where: { $0.id == id }) else { return }
        query = recent.query
        showingQuotes = false
        _ = searchNow(record: true)
    }

    public func removeRecent(_ id: UUID) {
        var next = state
        next.recent.removeAll { $0.id == id }
        _ = commit(next)
    }

    public func clearHistory() {
        var next = state
        next.recent = []
        next.lastQuery = KnowledgeQuery()
        _ = commit(next)
    }

    public func setRememberHistory(_ enabled: Bool) {
        var next = state
        next.rememberHistory = enabled
        if !enabled {
            next.recent = []
            next.lastQuery = KnowledgeQuery()
        }
        _ = commit(next)
    }

    public func isSavedQuote(_ document: KnowledgeDocument) -> Bool {
        state.quotes.contains { $0.document.id == document.id }
    }

    public func toggleQuote(_ document: KnowledgeDocument) {
        var next = state
        if let index = next.quotes.firstIndex(where: { $0.document.id == document.id }) {
            next.quotes.remove(at: index)
        } else {
            next.quotes.insert(KnowledgeSavedQuote(document: document, savedAt: now()), at: 0)
        }
        _ = commit(next)
    }

    public func setQuoteComment(_ id: UUID, comment: String) {
        guard let index = state.quotes.firstIndex(where: { $0.id == id }) else { return }
        var next = state
        next.quotes[index].comment = comment
        _ = commit(next)
    }

    public func canPlay(_ document: KnowledgeDocument) -> Bool {
        guard let player, let id = document.trackID,
              let track = player.batchTranscriptChapterTrack(id) else { return false }
        return FileManager.default.fileExists(atPath: track.url.path)
    }

    @discardableResult
    public func play(_ document: KnowledgeDocument) -> Bool {
        guard let player else {
            errorText = "The player is not available"
            return false
        }
        guard let id = document.trackID,
              let track = player.batchTranscriptChapterTrack(id) else {
            errorText = "This episode is no longer in the library"
            return false
        }
        guard FileManager.default.fileExists(atPath: track.url.path) else {
            errorText = "The audio file for \(track.title) is missing"
            return false
        }
        let position = document.position ?? 0
        guard position.isFinite, position >= 0,
              track.duration <= 0 || position < track.duration else {
            errorText = "This result is outside the episode"
            return false
        }
        let lists = player.chapterPlaylists
        lists.snippets.stopPreview()
        lists.pendingAlerts.quickChoices.stopPreview(resume: false)
        if lists.loopPractice.isActive { lists.loopPractice.stop() }
        if lists.isActive { lists.stop() }
        guard player.playFromLibrary(trackID: id) else {
            errorText = "Could not play \(track.title)"
            return false
        }
        guard player.seek(to: position) else {
            _ = player.controller.pause()
            player.refresh()
            errorText = "Could not move to the selected time"
            return false
        }
        errorText = nil
        statusText = "Playing \(player.displayTitle(for: track)) from \(PracticeTime.format(position))"
        if !query.isEmpty { _ = recordSearch() }
        return true
    }

    @discardableResult
    public func openNote(_ document: KnowledgeDocument) -> Bool {
        guard let player, let id = document.noteID else {
            errorText = "This result is not a note in the chapter notebook"
            return false
        }
        let notebook = player.chapterPlaylists.notebook
        notebook.connect(player: player)
        guard notebook.edit(id) else {
            errorText = notebook.errorText ?? "Could not open the note"
            return false
        }
        errorText = nil
        return true
    }

    @discardableResult
    public func createNote(from document: KnowledgeDocument) -> Bool {
        guard let player, let trackID = document.trackID else {
            errorText = "This result does not belong to an episode"
            return false
        }
        let notebook = player.chapterPlaylists.notebook
        notebook.connect(player: player)
        if let draft = notebook.draft,
           !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errorText = "Save or discard your current notebook draft first"
            return false
        }
        guard notebook.beginDraft(trackID: trackID, wholeEpisode: document.position == nil) else {
            errorText = notebook.errorText ?? "Could not create a note"
            return false
        }
        let changed = notebook.changeDraft { draft in
            draft.text = String((document.text.isEmpty ? document.title : document.text).prefix(ChapterNotebook.maximumTextLength))
            draft.kind = .highlight
            if let position = document.position {
                draft.startText = ChapterNotebook.editableTime(position)
                if let end = document.endPosition, end > position {
                    draft.endText = ChapterNotebook.editableTime(end)
                }
            }
            draft.tagsText = document.tags.joined(separator: ", ")
        }
        if !changed {
            errorText = notebook.errorText ?? "Could not save the notebook draft"
        }
        return changed
    }

    public func copyCitation(_ document: KnowledgeDocument) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(KnowledgeSearch.citation(document), forType: .string) {
            statusText = "Copied the quote"
            errorText = nil
        } else {
            errorText = "Could not copy the quote"
        }
    }

    public func setExportFormat(_ format: KnowledgeExportFormat) {
        var next = state
        next.exportFormat = format
        _ = commit(next)
    }

    public func exportResults() -> [KnowledgeResult] {
        if showingQuotes {
            return state.quotes.map { quote in
                var document = quote.document
                if !quote.comment.isEmpty {
                    document.text += (document.text.isEmpty ? "" : "\n\n") + "Comment: " + quote.comment
                }
                return KnowledgeResult(document: document, score: 0, excerpt: document.text, matchedTerms: [])
            }
        }
        if selectedForExport.isEmpty { return results }
        return results.filter { selectedForExport.contains($0.id) }
    }

    @discardableResult
    public func export(to url: URL, format: KnowledgeExportFormat) -> Bool {
        do {
            guard url.isFileURL else {
                throw ChapterPlaylistError.invalid("Choose a file on this Mac")
            }
            if !showingQuotes {
                guard searchNow() else { return false }
            }
            let values = exportResults()
            guard !values.isEmpty else {
                throw ChapterPlaylistError.invalid("There are no results to export")
            }
            let target = url.standardizedFileURL.resolvingSymlinksInPath()
            if let player {
                guard !player.batchTranscriptChapterTracks.contains(where: {
                    $0.url.standardizedFileURL.resolvingSymlinksInPath() == target
                }) else {
                    throw ChapterPlaylistError.invalid("Choose a destination that is not an audio file")
                }
            }
            if let store, store.fileURL.standardizedFileURL.resolvingSymlinksInPath() == target {
                throw ChapterPlaylistError.invalid("Choose a destination outside the saved search data")
            }
            let data = try format.encode(values, query: showingQuotes ? KnowledgeQuery() : query)
            try data.write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported \(values.count) results"
            return true
        } catch {
            errorText = "Could not export search results: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        errorText = nil
    }
}
