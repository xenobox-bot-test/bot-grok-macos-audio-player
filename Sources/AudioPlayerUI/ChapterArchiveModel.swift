import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ChapterArchiveModel: ObservableObject {
    @Published public private(set) var state = ChapterArchiveState()
    @Published public private(set) var candidates: [ChapterArchiveCandidate] = []
    @Published public var selection = Set<UUID>()
    @Published public private(set) var isScanning = false
    @Published public private(set) var scannedCount = 0
    @Published public private(set) var scanTotal = 0
    @Published public private(set) var hasScanned = false
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false

    public typealias Inspector = @Sendable (URL) throws -> ChapterArchiveFileInfo

    private var store: StudyFileStore<ChapterArchiveState>?
    private weak var player: PlayerViewModel?
    private var scanTask: Task<Void, Never>?
    private var scanToken = UUID()
    private var inspected: [UUID: ChapterArchiveFileInfo] = [:]
    private let now: () -> Date
    private let calendar: Calendar
    private let inspector: Inspector

    public init(now: @escaping () -> Date = Date.init, calendar: Calendar = .current, inspector: @escaping Inspector = { try ChapterArchiveInspector.inspect($0) }) {
        self.now = now
        self.calendar = calendar
        self.inspector = inspector
    }

    deinit {
        scanTask?.cancel()
    }

    public func attach(_ store: StudyFileStore<ChapterArchiveState>) {
        cancelScan()
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        cancelScan()
        do {
            state = try store.load() ?? ChapterArchiveState()
            loadFailed = false
            errorText = nil
        } catch {
            loadFailed = true
            errorText = "Could not read the episode archive: \(error.localizedDescription)"
        }
        clearScan()
    }

    public func connect(player: PlayerViewModel) {
        if self.player !== player {
            cancelScan()
            clearScan()
            self.player = player
        }
    }

    public var shows: [ChapterArchiveShowRule] {
        guard let player else { return [] }
        var seen = Set<String>()
        var result: [ChapterArchiveShowRule] = []
        for track in player.library where track.kind == .podcast {
            if let key = ShowIdentity.key(for: track), seen.insert(key).inserted {
                result.append(state.showRules.first(where: { $0.id == key }) ?? ChapterArchiveShowRule(
                    id: key,
                    name: ShowIdentity.name(for: track) ?? key,
                    completedAfterDays: state.rules.completedAfterDays,
                    oldAfterDays: state.rules.oldAfterDays
                ))
            }
        }
        for rule in state.showRules where seen.insert(rule.id).inserted {
            result.append(rule)
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func inputs(player: PlayerViewModel, files: [UUID: ChapterArchiveFileInfo]) -> [ChapterArchiveInput] {
        let insights = player.chapterPlaylists.insights.state
        let records = Dictionary(grouping: insights.records, by: { $0.trackID })
        let notes = Dictionary(grouping: player.chapterPlaylists.notebook.state.notes, by: { $0.trackID })
        let bookmarks = Dictionary(grouping: player.bookmarkStore.bookmarks, by: { $0.trackID })
        let favorites = Set(player.favoriteTrackIDs)
        let hidden = player.hiddenTrackIDs
        let seen = Dictionary(state.seen.map { ($0.trackID, $0.date) }, uniquingKeysWith: { first, _ in first })
        let date = now()

        return player.library.filter { $0.kind == .podcast }.map { track in
            let trackRecords = records[track.id] ?? []
            var coverage = 0.0
            if track.duration > 0 {
                let intervals = ChapterListeningInterval.merged(trackRecords.flatMap { record in
                    record.intervals.compactMap { interval -> ChapterListeningInterval? in
                        let start = max(0, interval.start)
                        let end = min(track.duration, interval.end)
                        return end > start ? ChapterListeningInterval(start: start, end: end) : nil
                    }
                })
                coverage = intervals.reduce(0) { $0 + $1.end - $1.start } / track.duration
            }
            let status = player.listeningStatus(for: track.id)
            let completed = status == .played || coverage + 0.000_001 >= insights.completionThreshold
            let trackNotes = notes[track.id] ?? []
            return ChapterArchiveInput(
                track: track,
                title: player.displayTitle(for: track),
                completed: completed,
                inProgress: !completed && (status == .inProgress || coverage > 0),
                favorite: favorites.contains(track.id),
                current: player.currentTrack?.id == track.id,
                hidden: hidden.contains(track.id),
                noteCount: trackNotes.count,
                bookmarkCount: bookmarks[track.id]?.count ?? 0,
                openQuestions: trackNotes.filter { $0.kind == .question && !$0.resolved }.count,
                lastListenedDay: trackRecords.map { $0.day }.max(),
                firstSeen: seen[track.id] ?? date,
                file: files[track.id] ?? ChapterArchiveFileInfo()
            )
        }
    }

    public func startScan() {
        guard !isScanning else { return }
        scanTask?.cancel()
        scanTask = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            await self?.scan()
        }
    }

    public func scan() async {
        guard !isScanning else { return }
        guard !loadFailed else {
            errorText = "Recover the episode archive before scanning"
            return
        }
        guard let player else {
            errorText = "The player is not available"
            return
        }
        guard !player.chapterPlaylists.notebook.loadFailed else {
            errorText = "Recover the chapter notebook before scanning so that all notes can be preserved"
            return
        }
        guard !player.chapterPlaylists.insights.loadFailed else {
            errorText = "Recover chapter listening insights before scanning"
            return
        }

        let token = UUID()
        scanToken = token
        isScanning = true
        errorText = nil
        statusText = nil
        clearScan()

        let tracks = player.library.filter { $0.kind == .podcast && !player.isTrackHidden($0.id) }
        scannedCount = 0
        scanTotal = tracks.count
        var files: [UUID: ChapterArchiveFileInfo] = [:]
        let inspector = self.inspector

        for track in tracks {
            let url = track.url
            let worker = Task.detached(priority: .utility) { () -> Result<ChapterArchiveFileInfo, Error> in
                Result { try inspector(url) }
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard scanToken == token else { return }
            if Task.isCancelled {
                cancelScan()
                return
            }
            switch result {
            case .success(let info):
                files[track.id] = info
            case .failure(let error):
                if error is CancellationError {
                    cancelScan()
                    return
                }
                files[track.id] = ChapterArchiveFileInfo(problem: error.localizedDescription)
            }
            scannedCount += 1
        }

        var next = state
        let known = Set(next.seen.map { $0.trackID })
        let date = now()
        for track in player.library where track.kind == .podcast && !known.contains(track.id) {
            next.seen.append(ChapterArchiveSeen(trackID: track.id, date: date))
        }
        if next != state && !commit(next) {
            isScanning = false
            scanTask = nil
            return
        }

        inspected = files
        candidates = ChapterArchiveScanner.evaluate(inputs: inputs(player: player, files: files), state: state, now: date, calendar: calendar)
        selection = Set(candidates.filter { !$0.isProtected }.map { $0.id })
        hasScanned = true
        isScanning = false
        scanTask = nil
        let available = candidates.filter { !$0.isProtected }.count
        statusText = "Scanned \(tracks.count) episodes. \(available) can be archived"
    }

    public func cancelScan() {
        guard isScanning else {
            scanTask?.cancel()
            scanTask = nil
            return
        }
        scanToken = UUID()
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        clearScan()
        statusText = "Scan cancelled"
    }

    private func clearScan() {
        candidates = []
        selection = []
        inspected = [:]
        hasScanned = false
    }

    private func reevaluate() {
        guard hasScanned, let player else { return }
        let previous = selection
        candidates = ChapterArchiveScanner.evaluate(inputs: inputs(player: player, files: inspected), state: state, now: now(), calendar: calendar)
        selection = previous.intersection(Set(candidates.filter { !$0.isProtected }.map { $0.id }))
    }

    public func toggleSelection(_ id: UUID) {
        guard candidates.contains(where: { $0.id == id && !$0.isProtected }) else { return }
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    public func selectAllEligible() {
        selection = Set(candidates.filter { !$0.isProtected }.map { $0.id })
    }

    @discardableResult
    public func saveRules(_ rules: ChapterArchiveRules) -> Bool {
        var next = state
        next.rules = rules
        guard commit(next) else { return false }
        reevaluate()
        statusText = "Saved archive rules"
        return true
    }

    @discardableResult
    public func saveShowRule(_ rule: ChapterArchiveShowRule) -> Bool {
        var next = state
        next.showRules.removeAll { $0.id == rule.id }
        next.showRules.append(rule)
        guard commit(next) else { return false }
        reevaluate()
        statusText = "Saved retention rule for \(rule.name)"
        return true
    }

    @discardableResult
    public func removeShowRule(_ id: String) -> Bool {
        var next = state
        next.showRules.removeAll { $0.id == id }
        guard commit(next) else { return false }
        reevaluate()
        return true
    }

    @discardableResult
    public func setKept(_ id: UUID, kept: Bool) -> Bool {
        var next = state
        next.keptIDs.removeAll { $0 == id }
        if kept { next.keptIDs.append(id) }
        guard commit(next) else { return false }
        reevaluate()
        return true
    }

    @discardableResult
    public func archiveSelected() -> Bool {
        guard !isScanning else {
            errorText = "Wait for the scan to finish before archiving"
            return false
        }
        guard !loadFailed else {
            errorText = "Recover the episode archive before archiving"
            return false
        }
        guard let player else {
            errorText = "The player is not available"
            return false
        }
        guard hasScanned, !selection.isEmpty else {
            errorText = "Scan and select episodes to archive"
            return false
        }
        let playlists = player.chapterPlaylists
        guard !playlists.notebook.loadFailed, !playlists.insights.loadFailed else {
            errorText = "Recover the chapter notebook and listening insights before archiving"
            return false
        }
        if state.rules.removeFromPlaylists && playlists.loadFailed {
            errorText = "Recover chapter playlists before archiving"
            return false
        }

        let current = ChapterArchiveScanner.evaluate(inputs: inputs(player: player, files: inspected), state: state, now: now(), calendar: calendar)
        let chosen = current.filter { selection.contains($0.id) }
        guard chosen.count == selection.count, chosen.allSatisfy({ !$0.isProtected }) else {
            reevaluate()
            errorText = "Some selected episodes changed or are now protected. Review the list and try again"
            return false
        }
        for candidate in chosen {
            guard let previous = candidates.first(where: { $0.id == candidate.id }),
                  previous.url == candidate.url else {
                reevaluate()
                errorText = "An episode file changed. Scan again before archiving"
                return false
            }
            if let info = inspected[candidate.id] {
                let exists = FileManager.default.fileExists(atPath: candidate.url.path)
                if info.problem == nil && !exists {
                    clearScan()
                    errorText = "The file for \(candidate.title) is no longer available. Scan again before archiving"
                    return false
                }
                if exists, let modified = info.modifiedAt,
                   let attributes = try? FileManager.default.attributesOfItem(atPath: candidate.url.resolvingSymlinksInPath().path),
                   let actual = attributes[.modificationDate] as? Date,
                   actual != modified {
                    clearScan()
                    errorText = "The file for \(candidate.title) changed. Scan again before archiving"
                    return false
                }
            }
        }

        let date = now()
        let ids = Set(chosen.map { $0.id })
        var next = state
        var playlistState = playlists.saved
        for candidate in chosen {
            var entries: [ChapterArchivePlaylistEntry] = []
            if state.rules.removeFromPlaylists {
                for playlist in playlists.saved.playlists {
                    for (index, entry) in playlist.entries.enumerated() where entry.trackID == candidate.id {
                        entries.append(ChapterArchivePlaylistEntry(
                            playlistID: playlist.id,
                            playlistName: playlist.name,
                            index: index,
                            entry: entry
                        ))
                    }
                }
            }
            next.archived.append(ChapterArchivedEpisode(
                id: candidate.id,
                title: candidate.title,
                show: candidate.show,
                url: candidate.url,
                archivedAt: date,
                reasons: candidate.reasons,
                chapters: player.batchTranscriptChapters(for: candidate.id),
                notes: playlists.notebook.state.notes.filter { $0.trackID == candidate.id },
                bookmarks: player.bookmarkStore.bookmarks.filter { $0.trackID == candidate.id },
                playlistEntries: entries
            ))
        }
        next.history.insert(ChapterArchiveHistory(
            id: UUID(),
            date: date,
            trackIDs: chosen.map { $0.id },
            titles: chosen.map { $0.title },
            restoredIDs: []
        ), at: 0)
        trimHistory(&next)

        if state.rules.removeFromPlaylists {
            for index in playlistState.playlists.indices {
                let removing = playlistState.playlists[index].entries.filter { ids.contains($0.trackID) }.map { $0.id }
                for id in removing {
                    playlistState.playlists[index].remove(entryID: id)
                }
                playlistState.playlists[index].normalizeCheckpoint()
            }
        }

        let before = state
        guard commit(next) else { return false }
        let playlistBefore = playlists.saved
        if !playlists.commit(playlistState) {
            let message = playlists.errorText ?? "Could not update chapter playlists"
            rollback(before, message: message)
            return false
        }
        playlists.reconcilePlayback(before: playlistBefore)
        player.hiddenTracks = HiddenTrackLog.hiding(chosen.map { $0.id }, at: date, in: player.hiddenTracks)
        player.persistArchivedChapterVisibility()
        reevaluate()
        statusText = "Archived \(chosen.count) \(chosen.count == 1 ? "episode" : "episodes"). Audio files, notes, and bookmarks were kept"
        return true
    }

    @discardableResult
    public func restore(_ ids: Set<UUID>) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the episode archive before restoring"
            return false
        }
        guard let player else {
            errorText = "The player is not available"
            return false
        }
        let restoring = state.archived.filter { ids.contains($0.id) }
        guard !restoring.isEmpty else {
            errorText = "There are no archived episodes to restore"
            return false
        }
        let playlists = player.chapterPlaylists
        if restoring.contains(where: { !$0.playlistEntries.isEmpty }) && playlists.loadFailed {
            errorText = "Recover chapter playlists before restoring these episodes"
            return false
        }

        var playlistState = playlists.saved
        var missingPlaylists = 0
        let savedEntries = restoring.flatMap { $0.playlistEntries }.sorted { $0.index < $1.index }
        for saved in savedEntries {
            guard let index = playlistState.playlists.firstIndex(where: { $0.id == saved.playlistID }) else {
                missingPlaylists += 1
                continue
            }
            let exists = playlistState.playlists[index].entries.contains {
                $0.id == saved.entry.id || ($0.trackID == saved.entry.trackID && $0.chapterID == saved.entry.chapterID)
            }
            if !exists {
                let position = min(max(0, saved.index), playlistState.playlists[index].entries.count)
                playlistState.playlists[index].entries.insert(saved.entry, at: position)
            }
        }

        let restoredIDs = Set(restoring.map { $0.id })
        var next = state
        next.archived.removeAll { restoredIDs.contains($0.id) }
        for index in next.history.indices {
            for id in next.history[index].trackIDs where restoredIDs.contains(id) && !next.history[index].restoredIDs.contains(id) {
                next.history[index].restoredIDs.append(id)
            }
        }
        for id in restoredIDs where !next.keptIDs.contains(id) {
            next.keptIDs.append(id)
        }

        let before = state
        guard commit(next) else { return false }
        if !playlists.commit(playlistState) {
            let message = playlists.errorText ?? "Could not restore chapter playlists"
            rollback(before, message: message)
            return false
        }
        player.hiddenTracks = HiddenTrackLog.unhiding(restoredIDs, in: player.hiddenTracks)
        player.persistArchivedChapterVisibility()
        reevaluate()
        statusText = "Restored \(restoring.count) \(restoring.count == 1 ? "episode" : "episodes") and marked them to keep"
        if missingPlaylists > 0 {
            statusText? += ". \(missingPlaylists) chapter playlist entries could not be restored because their playlists were deleted"
        }
        return true
    }

    @discardableResult
    public func restoreMissingNotes(_ id: UUID) -> Bool {
        guard let player, let archived = state.archived.first(where: { $0.id == id }) else { return false }
        let notebook = player.chapterPlaylists.notebook
        let existing = Set(notebook.state.notes.map { $0.id })
        let missing = archived.notes.filter { !existing.contains($0.id) }
        guard !missing.isEmpty else {
            errorText = nil
            statusText = "All preserved notes are already in the chapter notebook"
            return true
        }
        guard notebook.restoreArchivedNotes(missing) else {
            errorText = notebook.errorText ?? "Could not restore archived notes"
            return false
        }
        errorText = nil
        statusText = "Restored \(missing.count) notes to the chapter notebook"
        return true
    }

    @discardableResult
    public func clearRestoredHistory() -> Bool {
        var next = state
        next.history.removeAll { $0.remainingIDs.isEmpty }
        return commit(next)
    }

    @discardableResult
    public func exportArchive(_ id: UUID, to url: URL) -> Bool {
        guard let archived = state.archived.first(where: { $0.id == id }) else {
            errorText = "This archived episode is no longer available"
            return false
        }
        do {
            let protected = [store?.fileURL.standardizedFileURL, archived.url.standardizedFileURL].compactMap { $0 }
            guard !protected.contains(url.standardizedFileURL) else {
                throw ChapterPlaylistError.invalid("Choose a different file for the export")
            }
            try Data(archived.markdown().utf8).write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported archived notes to \(url.lastPathComponent)"
            return true
        } catch {
            errorText = "Could not export archived notes: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = ChapterArchiveState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            clearScan()
            statusText = "The episode archive was reset and the unreadable file was backed up. Hidden episodes can still be restored from Hidden Tracks"
            return true
        } catch {
            errorText = "Could not recover the episode archive: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    private func trimHistory(_ next: inout ChapterArchiveState) {
        while next.history.count > 200,
              let index = next.history.lastIndex(where: { $0.remainingIDs.isEmpty }) {
            next.history.remove(at: index)
        }
    }

    private func rollback(_ before: ChapterArchiveState, message: String) {
        do {
            try store?.save(before)
            state = before
            errorText = message
        } catch {
            errorText = message + ". The archive could not be rolled back: \(error.localizedDescription)"
        }
    }

    private func commit(_ next: ChapterArchiveState) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the episode archive before making changes"
            return false
        }
        do {
            try next.validate()
            try store?.save(next)
            state = next
            errorText = nil
            return true
        } catch {
            errorText = "Could not save the episode archive: \(error.localizedDescription)"
            return false
        }
    }
}

extension PlayerViewModel {
    func persistArchivedChapterVisibility() {
        libraryStore?.saveHiddenTracks(hiddenTracks)
        touch()
    }
}

extension ChapterNotebookModel {
    func restoreArchivedNotes(_ notes: [ChapterNotebookNote]) -> Bool {
        var next = state
        let existing = Set(next.notes.map { $0.id })
        next.notes.append(contentsOf: notes.filter { !existing.contains($0.id) })
        return persistArchivedNotebook(next)
    }
}
