import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ListeningRoutineModel: ObservableObject {
    @Published public private(set) var state = ListeningRoutineState()
    @Published public private(set) var candidates: [ListeningRoutineCandidate] = []
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var deleted: ListeningRoutine?

    private var store: StudyFileStore<ListeningRoutineState>?
    private weak var player: PlayerViewModel?
    private var undoHistory: [UUID: [ListeningRoutine]] = [:]
    private let now: () -> Date
    @Published private var historyRevision = 0

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    public func attach(_ store: StudyFileStore<ListeningRoutineState>) {
        self.store = store
        reload()
    }

    public func connect(player: PlayerViewModel) {
        self.player = player
    }

    public func reload() {
        guard let store else { return }
        do {
            state = try store.load() ?? ListeningRoutineState()
            loadFailed = false
            errorText = nil
            undoHistory = [:]
            deleted = nil
        } catch {
            loadFailed = true
            errorText = "Could not read saved listening routines: \(error.localizedDescription)"
        }
    }

    public var smartPlaylists: [SmartChapterPlaylist] {
        player?.chapterPlaylists.smartChapters.state.playlists ?? []
    }

    public var canUndo: Bool {
        _ = historyRevision
        guard let id = state.selected?.id else { return false }
        return !(undoHistory[id] ?? []).isEmpty
    }

    public var today: [ListeningRoutine] {
        state.routines.filter { $0.isScheduled(on: now()) }
    }

    public func readCandidates(settings: ListeningRoutineSettings) throws -> [ListeningRoutineCandidate] {
        guard let player else {
            throw ChapterPlaylistError.invalid("The player is not available")
        }
        let playlists = player.chapterPlaylists
        let smart = playlists.smartChapters
        smart.connect(player: player)
        guard smart.readCatalog() else {
            throw ChapterPlaylistError.invalid(smart.errorText ?? "Could not read the chapter library")
        }

        var result: [ListeningRoutineCandidate] = []
        var items = smart.availableCatalog(includeMusic: settings.includeMusic)
        var order = items.count
        for track in player.batchTranscriptChapterTracks {
            if player.hiddenTracks.contains(where: { $0.trackID == track.id }) { continue }
            if track.kind != .podcast && !settings.includeMusic { continue }
            guard track.duration.isFinite, track.duration >= ChapterPlaylistEntry.minimumLength,
                  playlists.candidates(for: track.id, player: player).isEmpty else { continue }
            let key = SmartChapterKey(trackID: track.id, chapterID: track.id)
            let chapter = Chapter(id: track.id, trackID: track.id, title: player.displayTitle(for: track), startTime: 0)
            let candidate = ChapterPlaylistCandidate(chapter: chapter, episodeTitle: player.displayTitle(for: track), artist: track.artist ?? "", endTime: track.duration)
            let records = playlists.insights.state.records.filter { $0.trackID == track.id }
            let coverage = SmartChapterPlaylist.coverage(records: records, candidate: candidate)
            items.append(SmartChapterItem(
                key: key,
                title: chapter.title,
                episodeTitle: player.displayTitle(for: track),
                artist: track.artist ?? "",
                show: track.album ?? track.artist ?? "",
                start: 0,
                end: track.duration,
                order: order,
                coverage: coverage,
                completed: coverage + 0.000_001 >= playlists.insights.state.completionThreshold
            ))
            order += 1
        }

        var smartKeys = Set<SmartChapterKey>()
        if let id = settings.smartPlaylistID {
            guard !smart.loadFailed else {
                throw ChapterPlaylistError.invalid("Recover smart chapter playlists before building this routine")
            }
            guard let playlist = smart.state.playlists.first(where: { $0.id == id }) else {
                throw ChapterPlaylistError.invalid("The smart playlist for this routine was deleted. Choose another smart playlist")
            }
            let source = playlist.automaticRefresh ? playlist.evaluate(smart.availableCatalog(includeMusic: playlist.includeMusic)) : playlist.items
            smartKeys = Set(source.map { $0.key })
        }

        var sharedKeys = Set<SmartChapterKey>()
        let pending = playlists.pendingChapterImports
        if !pending.isEmpty {
            let library = playlists.sharedPlaylistLocalEpisodes(player: player)
            for imported in pending {
                for resolution in imported.bannerPlan(library: library).resolutions {
                    guard let entry = resolution.entry else { continue }
                    for item in items where item.key.trackID == entry.trackID {
                        if item.key.chapterID == entry.chapterID ||
                            (item.start < entry.endTime && entry.startTime < item.end) {
                            sharedKeys.insert(item.key)
                        }
                    }
                }
            }
        }

        let records = Dictionary(grouping: playlists.insights.state.records, by: { $0.trackID })
        for item in items {
            guard let track = player.batchTranscriptChapterTrack(item.key.trackID) else { continue }
            if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) { continue }
            var resume = item.start
            let intervals = ChapterListeningInterval.merged(
                (records[item.key.trackID] ?? []).flatMap { $0.intervals }
            )
            for interval in intervals {
                if interval.start <= resume + 0.05 && interval.end > resume {
                    resume = min(item.end, interval.end)
                }
            }
            result.append(ListeningRoutineCandidate(
                item: item,
                resumeStart: resume,
                isShared: sharedKeys.contains(item.key),
                isSmart: smartKeys.contains(item.key)
            ))
        }
        return result
    }

    public func refreshCandidates() {
        do {
            let settings = state.selected?.settings ?? ListeningRoutineSettings()
            candidates = try readCandidates(settings: settings)
        } catch {
            candidates = []
            errorText = error.localizedDescription
        }
    }

    @discardableResult
    public func create(name: String, settings: ListeningRoutineSettings) -> UUID? {
        do {
            var routine = ListeningRoutine(name: name.trimmingCharacters(in: .whitespacesAndNewlines), settings: settings, date: now())
            try routine.validate()
            let available = try readCandidates(settings: settings)
            routine = try ListeningRoutineBuilder.build(routine, candidates: available)
            var next = state
            next.routines.append(routine)
            next.selectedID = routine.id
            guard commit(next) else { return nil }
            candidates = available
            statusText = routine.items.isEmpty ? "Saved the routine, but no chapters fit. Change its settings and rebuild it" : "Created \(routine.name) with \(routine.items.count) chapters"
            return routine.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard state.routines.contains(where: { $0.id == id }) else { return }
        var next = state
        next.selectedID = id
        if commit(next) { refreshCandidates() }
    }

    @discardableResult
    public func update(name: String, settings: ListeningRoutineSettings, notes: String, rebuild: Bool) -> Bool {
        change { routine in
            routine.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            routine.settings = settings
            routine.notes = notes
            try routine.validate()
            if rebuild {
                let available = try self.readCandidates(settings: settings)
                routine.items = self.refreshedPins(routine, available: available)
                routine = try ListeningRoutineBuilder.build(routine, candidates: available)
                self.candidates = available
            } else if routine.listeningDuration > settings.budget + 0.001 {
                throw ChapterPlaylistError.invalid("The current chapters do not fit these settings. Rebuild the routine or increase its length")
            }
        }
    }

    @discardableResult
    public func rebuild() -> Bool {
        change { routine in
            let available = try self.readCandidates(settings: routine.settings)
            routine.items = self.refreshedPins(routine, available: available)
            routine = try ListeningRoutineBuilder.build(routine, candidates: available)
            self.candidates = available
        }
    }

    private func refreshedPins(_ routine: ListeningRoutine, available: [ListeningRoutineCandidate]) -> [ListeningRoutineItem] {
        let byKey = Dictionary(available.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return routine.items.filter { $0.pinned }.map { item in
            guard let candidate = byKey[item.key] else { return item }
            var updated = ListeningRoutineItem(candidate: candidate, resume: false)
            updated.id = item.id
            updated.pinned = true
            if item.start >= updated.chapterStart, item.end <= updated.chapterEnd {
                updated.start = item.start
                updated.end = item.end
            }
            return updated
        }
    }

    @discardableResult
    public func togglePin(_ id: UUID) -> Bool {
        change { routine in
            guard let index = routine.items.firstIndex(where: { $0.id == id }) else {
                throw ChapterPlaylistError.invalid("This chapter is no longer in the routine")
            }
            routine.items[index].pinned.toggle()
        }
    }

    public func alternatives(for id: UUID) -> [ListeningRoutineItem] {
        guard let routine = state.selected else { return [] }
        return ListeningRoutineBuilder.alternatives(for: id, in: routine, candidates: candidates)
    }

    @discardableResult
    public func replace(_ id: UUID, with key: SmartChapterKey? = nil) -> Bool {
        change { routine in
            let available = try self.readCandidates(settings: routine.settings)
            self.candidates = available
            let options = ListeningRoutineBuilder.alternatives(for: id, in: routine, candidates: available)
            let replacement: ListeningRoutineItem?
            if let key {
                replacement = options.first { $0.key == key }
            } else {
                replacement = options.first
            }
            guard let replacement, let index = routine.items.firstIndex(where: { $0.id == id }) else {
                throw ChapterPlaylistError.invalid("There is no other chapter that fits in this place")
            }
            let removed = routine.items[index]
            routine.items[index] = replacement
            if !routine.excluded.contains(removed.key) {
                routine.excluded.append(removed.key)
            }
        }
    }

    @discardableResult
    public func remove(_ id: UUID) -> Bool {
        change { routine in
            guard let item = routine.items.first(where: { $0.id == id }) else {
                throw ChapterPlaylistError.invalid("This chapter is no longer in the routine")
            }
            routine.items.removeAll { $0.id == id }
            if !routine.excluded.contains(item.key) {
                routine.excluded.append(item.key)
            }
        }
    }

    @discardableResult
    public func clearExclusions() -> Bool {
        change { $0.excluded = [] }
    }

    @discardableResult
    public func add(_ key: SmartChapterKey) -> Bool {
        change { routine in
            let available = try self.readCandidates(settings: routine.settings)
            guard let candidate = available.first(where: { $0.id == key }) else {
                throw ChapterPlaylistError.invalid("This chapter is not available")
            }
            guard !routine.items.contains(where: { $0.key == key }) else {
                throw ChapterPlaylistError.invalid("This chapter is already in the routine")
            }
            var item = ListeningRoutineItem(candidate: candidate, resume: routine.settings.resumePartial)
            item.pinned = true
            let trial = routine.items + [item]
            guard ListeningRoutineBuilder.duration(of: trial, settings: routine.settings) <= routine.settings.budget + 0.001 else {
                throw ChapterPlaylistError.invalid("This chapter does not fit in the remaining time")
            }
            if routine.settings.maximumPerEpisode > 0,
               trial.filter({ $0.key.trackID == key.trackID }).count > routine.settings.maximumPerEpisode {
                throw ChapterPlaylistError.invalid("This would exceed the limit for one episode")
            }
            routine.items = trial
            routine.excluded.removeAll { $0 == key }
        }
    }

    @discardableResult
    public func move(_ id: UUID, by offset: Int) -> Bool {
        change { routine in
            guard let index = routine.items.firstIndex(where: { $0.id == id }),
                  routine.items.indices.contains(index + offset) else {
                throw ChapterPlaylistError.invalid("This chapter cannot be moved further")
            }
            routine.items.swapAt(index, index + offset)
        }
    }

    @discardableResult
    public func removeUnavailable() -> Bool {
        change { routine in
            routine.items.removeAll { self.problem(for: $0) != nil }
        }
    }

    public func problem(for item: ListeningRoutineItem) -> String? {
        guard let player, let track = player.batchTranscriptChapterTrack(item.key.trackID) else {
            return "Episode is no longer in the library or queue"
        }
        if player.hiddenTracks.contains(where: { $0.trackID == track.id }) {
            return "This episode is hidden or archived"
        }
        if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
            return "The audio file is missing"
        }
        if track.duration > 0 && item.end > track.duration + 0.01 {
            return "This chapter extends beyond the end of the audio"
        }
        let current = player.chapterPlaylists.candidates(for: track.id, player: player)
        if current.isEmpty {
            if item.key.chapterID == track.id && abs(item.chapterStart) < 0.01 && abs(item.chapterEnd - track.duration) < 0.01 {
                return nil
            }
            return "This chapter was removed or changed"
        }
        guard let candidate = current.first(where: { $0.chapter.id == item.key.chapterID }),
              let end = candidate.endTime,
              abs(candidate.chapter.startTime - item.chapterStart) < 0.01,
              abs(end - item.chapterEnd) < 0.01 else {
            return "This chapter was removed or changed"
        }
        return nil
    }

    @discardableResult
    public func undo() -> Bool {
        guard let selected = state.selected, let previous = undoHistory[selected.id]?.last,
              let index = state.routines.firstIndex(where: { $0.id == selected.id }) else { return false }
        var restored = previous
        restored.playbackPlaylistID = selected.playbackPlaylistID
        restored.playCount = selected.playCount
        restored.lastPlayedAt = selected.lastPlayedAt
        var next = state
        next.routines[index] = restored
        guard commit(next) else { return false }
        undoHistory[selected.id]?.removeLast()
        historyRevision += 1
        refreshCandidates()
        statusText = "Undid the last change"
        return true
    }

    @discardableResult
    public func duplicateSelected() -> UUID? {
        guard var copy = state.selected else { return nil }
        copy.id = UUID()
        copy.name = uniqueName(String(copy.name.prefix(110)) + " Copy")
        copy.playbackPlaylistID = nil
        copy.playCount = 0
        copy.lastPlayedAt = nil
        copy.createdAt = now()
        copy.updatedAt = now()
        var next = state
        next.routines.append(copy)
        next.selectedID = copy.id
        return commit(next) ? copy.id : nil
    }

    @discardableResult
    public func deleteSelected() -> Bool {
        guard let selected = state.selected else { return false }
        var next = state
        next.routines.removeAll { $0.id == selected.id }
        next.selectedID = next.routines.first?.id
        guard commit(next) else { return false }
        deleted = selected
        refreshCandidates()
        statusText = "Deleted \(selected.name)"
        return true
    }

    @discardableResult
    public func undoDelete() -> Bool {
        guard var deleted else { return false }
        deleted.name = uniqueName(deleted.name)
        var next = state
        next.routines.append(deleted)
        next.selectedID = deleted.id
        guard commit(next) else { return false }
        self.deleted = nil
        refreshCandidates()
        return true
    }

    private func uniqueName(_ base: String) -> String {
        var name = base
        var number = 2
        while state.routines.contains(where: { SmartChapterPlaylist.fold($0.name) == SmartChapterPlaylist.fold(name) }) {
            name = "\(String(base.prefix(110))) \(number)"
            number += 1
        }
        return name
    }

    public var isPlayingSelected: Bool {
        guard let player, let id = state.selected?.playbackPlaylistID else { return false }
        return player.chapterPlaylists.isActive && player.chapterPlaylists.activePlaylistID == id
    }

    public var canResumeSelected: Bool {
        guard let player, let id = state.selected?.playbackPlaylistID,
              let playlist = player.chapterPlaylists.saved.playlists.first(where: { $0.id == id }) else { return false }
        return playlist.checkpoint != nil
    }

    @discardableResult
    public func resume() -> Bool {
        guard let player, let routine = state.selected, let id = routine.playbackPlaylistID,
              let playlist = player.chapterPlaylists.saved.playlists.first(where: { $0.id == id }),
              playlist.checkpoint != nil else {
            errorText = "There is no saved position for this routine"
            return false
        }
        guard !loadFailed else {
            errorText = "Recover saved listening routines before playing"
            return false
        }
        for entry in playlist.entries {
            if let item = routine.items.first(where: { $0.id == entry.id }), let problem = problem(for: item) {
                errorText = "\(item.title): \(problem). Rebuild the routine or remove unavailable chapters"
                return false
            }
        }
        player.chapterPlaylists.pendingAlerts.quickChoices.stopPreview(resume: false)
        guard player.chapterPlaylists.start(player: player, playlistID: id, resume: true) else {
            errorText = player.chapterPlaylists.errorText ?? "Could not resume this routine"
            return false
        }
        errorText = nil
        statusText = "Resumed \(routine.name)"
        return true
    }

    @discardableResult
    public func play(from itemID: UUID? = nil, skipUnavailable: Bool = false) -> Bool {
        do {
            guard !loadFailed else {
                throw ChapterPlaylistError.invalid("Recover saved listening routines before playing")
            }
            guard let player, let routine = state.selected,
                  let index = state.routines.firstIndex(where: { $0.id == routine.id }) else {
                throw ChapterPlaylistError.invalid("Create or choose a listening routine first")
            }
            var items = routine.items
            if let itemID {
                guard let start = items.firstIndex(where: { $0.id == itemID }) else {
                    throw ChapterPlaylistError.invalid("This chapter is no longer in the routine")
                }
                items = Array(items.dropFirst(start))
            }
            let unavailable = items.compactMap { item -> String? in
                problem(for: item).map { "\(item.title): \($0)" }
            }
            if !unavailable.isEmpty {
                if skipUnavailable {
                    items.removeAll { problem(for: $0) != nil }
                } else {
                    throw ChapterPlaylistError.invalid(unavailable.joined(separator: "; ") + ". Rebuild the routine, remove unavailable chapters, or skip them")
                }
            }
            guard !items.isEmpty else {
                throw ChapterPlaylistError.invalid("There are no available chapters in this routine")
            }
            guard routine.listeningDuration <= routine.settings.budget + 0.001 else {
                throw ChapterPlaylistError.invalid("This routine is longer than its session length. Rebuild it before playing")
            }
            let playlists = player.chapterPlaylists
            guard !playlists.loadFailed else {
                throw ChapterPlaylistError.invalid("Recover the saved chapter playlists before playing")
            }

            let before = playlists.saved
            var next = before
            var playback: ChapterPlaylist
            if let id = routine.playbackPlaylistID, let existing = next.playlists.first(where: { $0.id == id }) {
                playback = existing
            } else {
                playback = ChapterPlaylist(name: playlists.uniqueName(String(routine.name.prefix(90)) + " Routine"))
            }
            playback.entries = items.map { $0.entry(rate: routine.settings.rate) }
            playback.checkpoint = nil
            playback.repeats = false
            playback.pausesBetweenChapters = false
            playback.timedBreakSeconds = routine.settings.breakSeconds > 0 ? routine.settings.breakSeconds : nil
            if let existing = next.playlists.firstIndex(where: { $0.id == playback.id }) {
                next.playlists[existing] = playback
            } else {
                next.playlists.append(playback)
            }
            next.selectedID = playback.id

            var saved = state
            saved.routines[index].playbackPlaylistID = playback.id
            saved.routines[index].lastPlayedAt = now()
            saved.routines[index].playCount += 1
            let previous = state
            guard commit(saved) else { return false }

            func rollback() {
                var restored = state
                if let current = restored.routines.firstIndex(where: { $0.id == routine.id }),
                   let old = previous.routines.first(where: { $0.id == routine.id }) {
                    restored.routines[current].playbackPlaylistID = old.playbackPlaylistID
                    restored.routines[current].lastPlayedAt = old.lastPlayedAt
                    restored.routines[current].playCount = old.playCount
                    _ = commit(restored)
                }
            }

            if playlists.isActive && playlists.activePlaylistID == playback.id {
                playlists.stop()
            }
            guard playlists.commit(next, recordUndo: false) else {
                let message = playlists.errorText ?? "Could not prepare the listening routine"
                rollback()
                throw ChapterPlaylistError.invalid(message)
            }
            playlists.pendingAlerts.quickChoices.stopPreview(resume: false)
            guard playlists.start(player: player, playlistID: playback.id) else {
                let message = playlists.errorText ?? "Could not play this listening routine"
                if playlists.isActive && playlists.activePlaylistID == playback.id {
                    playlists.stop()
                }
                var restored = playlists.saved
                let currentIndex = restored.playlists.firstIndex(where: { $0.id == playback.id })
                if let old = before.playlists.first(where: { $0.id == playback.id }) {
                    if let currentIndex {
                        restored.playlists[currentIndex] = old
                    } else {
                        let originalIndex = before.playlists.firstIndex(where: { $0.id == playback.id }) ?? restored.playlists.count
                        restored.playlists.insert(old, at: min(originalIndex, restored.playlists.count))
                    }
                } else {
                    restored.playlists.removeAll { $0.id == playback.id }
                }
                restored.selectedID = before.selectedID
                var details = message
                if !playlists.commit(restored, recordUndo: false) {
                    details += ". Could not restore the previous chapter playlists: " + (playlists.errorText ?? "Unknown error")
                }
                rollback()
                throw ChapterPlaylistError.invalid(details)
            }
            errorText = nil
            statusText = unavailable.isEmpty ? "Playing \(routine.name)" : "Playing \(routine.name), skipping \(unavailable.count) unavailable chapters"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = ListeningRoutineState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            deleted = nil
            undoHistory = [:]
            statusText = "Listening routines were reset and the unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover listening routines: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    private func change(_ operation: (inout ListeningRoutine) throws -> Void) -> Bool {
        guard let selected = state.selected,
              let index = state.routines.firstIndex(where: { $0.id == selected.id }) else {
            errorText = "Create or choose a listening routine first"
            return false
        }
        do {
            var routine = selected
            try operation(&routine)
            routine.updatedAt = now()
            var next = state
            next.routines[index] = routine
            guard commit(next) else { return false }
            undoHistory[selected.id, default: []].append(selected)
            if (undoHistory[selected.id]?.count ?? 0) > 30 {
                undoHistory[selected.id]?.removeFirst()
            }
            historyRevision += 1
            statusText = "Saved \(routine.name)"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func commit(_ next: ListeningRoutineState) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved listening routines before making changes"
            return false
        }
        do {
            try next.validate()
            if next != state {
                try store?.save(next)
                state = next
            }
            errorText = nil
            return true
        } catch {
            errorText = "Could not save listening routines: \(error.localizedDescription)"
            return false
        }
    }
}
