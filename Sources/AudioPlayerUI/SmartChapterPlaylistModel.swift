import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class SmartChapterPlaylistModel: ObservableObject {
    @Published public private(set) var state = SmartChapterPlaylistState()
    @Published public private(set) var catalog: [SmartChapterItem] = []
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var deleted: SmartChapterPlaylist?

    private var store: StudyFileStore<SmartChapterPlaylistState>?
    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private let now: () -> Date
    private var musicIDs = Set<UUID>()

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    deinit {
        monitor?.cancel()
    }

    public func attach(_ store: StudyFileStore<SmartChapterPlaylistState>) {
        self.store = store
        deleted = nil
        reload()
    }

    public func reload() {
        guard let store else { return }
        do {
            state = try store.load() ?? SmartChapterPlaylistState()
            loadFailed = false
            errorText = nil
        } catch {
            loadFailed = true
            errorText = "Could not read smart chapter playlists: \(error.localizedDescription)"
        }
    }

    public func connect(player: PlayerViewModel) {
        self.player = player
    }

    public func startMonitoring(player: PlayerViewModel) {
        connect(player: player)
        guard monitor == nil else { return }
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 5_000_000_000)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.automaticRefresh()
            }
        }
    }

    public func stopMonitoring() {
        monitor?.cancel()
        monitor = nil
    }

    public func availableCatalog(includeMusic: Bool) -> [SmartChapterItem] {
        includeMusic ? catalog : catalog.filter { !musicIDs.contains($0.key.trackID) }
    }

    @discardableResult
    public func readCatalog() -> Bool {
        guard let player else {
            errorText = "The player is not available"
            return false
        }
        let playlists = player.chapterPlaylists
        let insights = playlists.insights
        let notebook = playlists.notebook
        let records = Dictionary(grouping: insights.state.records, by: { $0.trackID })
        let notes = Dictionary(grouping: notebook.state.notes, by: { $0.trackID })
        let hidden = Set(player.hiddenTracks.map { $0.trackID })
        var result: [SmartChapterItem] = []
        var music = Set<UUID>()
        var seen = Set<SmartChapterKey>()

        for track in player.batchTranscriptChapterTracks where !hidden.contains(track.id) {
            if track.kind != .podcast { music.insert(track.id) }
            for candidate in playlists.candidates(for: track.id, player: player) {
                guard candidate.isPlayable, let end = candidate.endTime,
                      candidate.chapter.startTime.isFinite, end.isFinite else { continue }
                let key = SmartChapterKey(trackID: track.id, chapterID: candidate.chapter.id)
                guard seen.insert(key).inserted else { continue }
                let coverage = SmartChapterPlaylist.coverage(records: records[track.id] ?? [], candidate: candidate)
                let related = (notes[track.id] ?? []).filter { SmartChapterPlaylist.noteBelongs($0, to: candidate) }
                var tags: [String] = []
                for note in related {
                    for tag in note.tags where !tags.contains(tag) {
                        tags.append(tag)
                    }
                }
                result.append(SmartChapterItem(
                    key: key,
                    title: candidate.chapter.title,
                    episodeTitle: candidate.episodeTitle,
                    artist: candidate.artist,
                    show: track.album ?? track.artist ?? "",
                    start: candidate.chapter.startTime,
                    end: end,
                    order: result.count,
                    coverage: coverage,
                    completed: coverage + 0.000_001 >= insights.state.completionThreshold,
                    noteCount: related.count,
                    openQuestionCount: related.filter { $0.kind == .question && !$0.resolved }.count,
                    tags: tags
                ))
            }
        }
        musicIDs = music
        if catalog != result { catalog = result }
        return true
    }

    private func dependencyError(_ playlist: SmartChapterPlaylist) -> String? {
        guard let player else { return "The player is not available" }
        if playlist.conditions.contains(where: { $0.kind.usesListening }),
           player.chapterPlaylists.insights.loadFailed {
            return "Recover chapter listening insights before refreshing this smart playlist"
        }
        if playlist.conditions.contains(where: { $0.kind.usesNotes }),
           player.chapterPlaylists.notebook.loadFailed {
            return "Recover the chapter notebook before refreshing this smart playlist"
        }
        return nil
    }

    public func preview(_ playlist: SmartChapterPlaylist) throws -> [SmartChapterItem] {
        try playlist.validate()
        if let problem = dependencyError(playlist) {
            throw ChapterPlaylistError.invalid(problem)
        }
        return playlist.evaluate(availableCatalog(includeMusic: playlist.includeMusic))
    }

    public func automaticRefresh() {
        guard !loadFailed, player != nil else { return }
        guard state.playlists.contains(where: { $0.automaticRefresh }) else { return }
        guard readCatalog() else { return }
        var next = state
        var problems: [String] = []
        for index in next.playlists.indices where next.playlists[index].automaticRefresh {
            if let problem = dependencyError(next.playlists[index]) {
                problems.append(problem)
                continue
            }
            let items = next.playlists[index].evaluate(availableCatalog(includeMusic: next.playlists[index].includeMusic))
            next.playlists[index].apply(items, at: now())
        }
        if next != state {
            if !change(next) { return }
        }
        if let problem = problems.first { errorText = problem }
    }

    @discardableResult
    public func refresh(all: Bool = false) -> Bool {
        guard !loadFailed else {
            errorText = "Recover smart chapter playlists before refreshing"
            return false
        }
        guard readCatalog() else { return false }
        var next = state
        let selectedID = state.selected?.id
        var count = 0
        for index in next.playlists.indices where all || next.playlists[index].id == selectedID {
            if let problem = dependencyError(next.playlists[index]) {
                errorText = problem
                return false
            }
            let items = next.playlists[index].evaluate(availableCatalog(includeMusic: next.playlists[index].includeMusic))
            next.playlists[index].apply(items, at: now(), force: true)
            count += 1
        }
        guard count > 0 else {
            errorText = nil
            return true
        }
        guard change(next) else { return false }
        statusText = all ? "Refreshed all smart chapter playlists" : "Refreshed smart chapter playlist"
        return true
    }

    @discardableResult
    public func save(_ draft: SmartChapterPlaylist) -> UUID? {
        guard readCatalog() else { return nil }
        var playlist = draft
        playlist.name = playlist.name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            playlist.conditions = playlist.conditions.map { condition in
                var copy = condition
                copy.text = copy.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return copy
            }
            let items = try preview(playlist)
            var next = state
            if let index = next.playlists.firstIndex(where: { $0.id == playlist.id }) {
                let existing = next.playlists[index]
                playlist.items = existing.items
                playlist.refreshedAt = existing.refreshedAt
                playlist.playbackPlaylistID = existing.playbackPlaylistID
                playlist.apply(items, at: now())
                next.playlists[index] = playlist
            } else {
                playlist.items = []
                playlist.refreshedAt = nil
                playlist.playbackPlaylistID = nil
                playlist.apply(items, at: now(), force: true)
                next.playlists.append(playlist)
            }
            next.selectedID = playlist.id
            guard change(next) else { return nil }
            statusText = "Saved \(playlist.name)"
            return playlist.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard state.playlists.contains(where: { $0.id == id }), state.selectedID != id else { return }
        var next = state
        next.selectedID = id
        _ = change(next)
    }

    @discardableResult
    public func duplicateSelected() -> UUID? {
        guard var copy = state.selected else { return nil }
        copy.id = UUID()
        let root = String(copy.name.prefix(100)) + " Copy"
        var name = root
        var number = 2
        while state.playlists.contains(where: { SmartChapterPlaylist.fold($0.name) == SmartChapterPlaylist.fold(name) }) {
            name = "\(root) \(number)"
            number += 1
        }
        copy.name = name
        copy.playbackPlaylistID = nil
        var next = state
        next.playlists.append(copy)
        next.selectedID = copy.id
        guard change(next) else { return nil }
        statusText = "Duplicated as \(name)"
        return copy.id
    }

    @discardableResult
    public func deleteSelected() -> Bool {
        guard let selected = state.selected else { return false }
        var next = state
        next.playlists.removeAll { $0.id == selected.id }
        next.selectedID = next.playlists.first?.id
        guard change(next) else { return false }
        deleted = selected
        statusText = "Deleted \(selected.name). Saved copies were kept"
        return true
    }

    @discardableResult
    public func undoDelete() -> Bool {
        guard var restored = deleted else { return false }
        let original = restored.name
        var number = 2
        while state.playlists.contains(where: { SmartChapterPlaylist.fold($0.name) == SmartChapterPlaylist.fold(restored.name) }) {
            restored.name = "\(String(original.prefix(100))) \(number)"
            number += 1
        }
        var next = state
        next.playlists.append(restored)
        next.selectedID = restored.id
        guard change(next) else { return false }
        deleted = nil
        statusText = "Restored \(restored.name)"
        return true
    }

    public enum Override {
        case pin
        case exclude
        case automatic
    }

    @discardableResult
    public func setOverride(_ value: Override, for key: SmartChapterKey) -> Bool {
        guard let selected = state.selected,
              let index = state.playlists.firstIndex(where: { $0.id == selected.id }) else {
            errorText = "Create or choose a smart chapter playlist first"
            return false
        }
        guard readCatalog() else { return false }
        if let problem = dependencyError(selected) {
            errorText = problem
            return false
        }
        if value == .pin && !availableCatalog(includeMusic: selected.includeMusic).contains(where: { $0.key == key }) {
            errorText = "This chapter is no longer available for this smart playlist"
            return false
        }
        var next = state
        next.playlists[index].pinned.removeAll { $0 == key }
        next.playlists[index].excluded.removeAll { $0 == key }
        switch value {
        case .pin: next.playlists[index].pinned.append(key)
        case .exclude: next.playlists[index].excluded.append(key)
        case .automatic: break
        }
        let items = next.playlists[index].evaluate(availableCatalog(includeMusic: selected.includeMusic))
        if value == .pin && !items.contains(where: { $0.key == key }) {
            errorText = "This chapter does not fit within the playlist limits. Increase the limits or unpin another chapter"
            return false
        }
        next.playlists[index].apply(items, at: now())
        return change(next)
    }

    @discardableResult
    public func movePin(_ key: SmartChapterKey, by offset: Int) -> Bool {
        guard let selected = state.selected,
              let index = state.playlists.firstIndex(where: { $0.id == selected.id }),
              let source = selected.pinned.firstIndex(of: key) else { return false }
        let destination = source + offset
        guard selected.pinned.indices.contains(destination) else { return false }
        guard readCatalog() else { return false }
        if let problem = dependencyError(selected) {
            errorText = problem
            return false
        }
        var next = state
        next.playlists[index].pinned.swapAt(source, destination)
        let items = next.playlists[index].evaluate(availableCatalog(includeMusic: selected.includeMusic))
        next.playlists[index].apply(items, at: now())
        return change(next)
    }

    @discardableResult
    public func setAutomaticRefresh(_ enabled: Bool) -> Bool {
        guard let selected = state.selected,
              let index = state.playlists.firstIndex(where: { $0.id == selected.id }) else { return false }
        var next = state
        next.playlists[index].automaticRefresh = enabled
        return change(next)
    }

    private func currentItems(for playlist: SmartChapterPlaylist) throws -> [SmartChapterItem] {
        guard let player else { throw ChapterPlaylistError.invalid("The player is not available") }
        if let problem = dependencyError(playlist) { throw ChapterPlaylistError.invalid(problem) }
        let available = availableCatalog(includeMusic: playlist.includeMusic)
        let source = playlist.automaticRefresh ? playlist.evaluate(available) : playlist.items
        let byKey = Dictionary(available.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [SmartChapterItem] = []
        for item in source {
            guard let current = byKey[item.key] else { continue }
            guard let track = player.batchTranscriptChapterTrack(item.key.trackID) else { continue }
            if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) { continue }
            result.append(current)
        }
        return result
    }

    @discardableResult
    public func saveSnapshot(name: String) -> UUID? {
        guard !loadFailed else {
            errorText = "Recover smart chapter playlists before saving a copy"
            return nil
        }
        guard let player, let selected = state.selected else {
            errorText = "Create or choose a smart chapter playlist first"
            return nil
        }
        guard readCatalog() else { return nil }
        do {
            let playlists = player.chapterPlaylists
            let validName = try playlists.validatedName(name)
            let items = try currentItems(for: selected)
            guard !items.isEmpty else {
                throw ChapterPlaylistError.invalid("There are no available chapters to save. Check the rules and audio files")
            }
            var playlist = ChapterPlaylist(name: validName)
            playlist.entries = items.map { $0.makeEntry() }
            var next = playlists.saved
            next.playlists.append(playlist)
            next.selectedID = playlist.id
            guard playlists.commit(next) else {
                throw ChapterPlaylistError.invalid(playlists.errorText ?? "Could not save the chapter playlist")
            }
            let omitted = selected.items.filter { old in !items.contains(where: { $0.key == old.key }) }.count
            errorText = nil
            statusText = "Saved \(validName) with \(items.count) \(items.count == 1 ? "chapter" : "chapters")"
            if omitted > 0 {
                statusText? += ". \(omitted) previously listed \(omitted == 1 ? "chapter is" : "chapters are") not included"
            }
            return playlist.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    public func play(from key: SmartChapterKey? = nil) -> Bool {
        guard !loadFailed else {
            errorText = "Recover smart chapter playlists before playing"
            return false
        }
        guard let player, let selected = state.selected,
              let index = state.playlists.firstIndex(where: { $0.id == selected.id }) else {
            errorText = "Create or choose a smart chapter playlist first"
            return false
        }
        guard readCatalog() else { return false }
        do {
            var items = try currentItems(for: selected)
            if let key {
                guard let start = items.firstIndex(where: { $0.key == key }) else {
                    throw ChapterPlaylistError.invalid("This chapter cannot be played. Check that its audio file is available")
                }
                items = Array(items.dropFirst(start))
            }
            guard !items.isEmpty else {
                throw ChapterPlaylistError.invalid("There are no available chapters to play")
            }
            let playlists = player.chapterPlaylists
            guard !playlists.loadFailed else {
                throw ChapterPlaylistError.invalid("Recover the saved chapter playlists before playing")
            }

            let before = playlists.saved
            var next = before
            let existingIndex = selected.playbackPlaylistID.flatMap { id in
                next.playlists.firstIndex(where: { $0.id == id })
            }
            var playback: ChapterPlaylist
            if let existingIndex {
                playback = next.playlists[existingIndex]
                playback.entries = items.map { $0.makeEntry() }
                playback.checkpoint = nil
            } else {
                playback = ChapterPlaylist(name: playlists.uniqueName(String(selected.name.prefix(90)) + " Playback"))
                playback.entries = items.map { $0.makeEntry() }
            }
            if let existingIndex {
                next.playlists[existingIndex] = playback
            } else {
                next.playlists.append(playback)
            }
            next.selectedID = playback.id

            var smart = state
            smart.playlists[index].playbackPlaylistID = playback.id
            let changedPlaybackID = smart != state
            if changedPlaybackID {
                guard change(smart) else { return false }
            }

            let wasActive = playlists.isActive && playlists.activePlaylistID == playback.id
            if wasActive { playlists.stop() }
            guard playlists.commit(next, recordUndo: false) else {
                let message = playlists.errorText ?? "Could not prepare the chapter playlist"
                if changedPlaybackID { _ = change(smartRollback(selected)) }
                throw ChapterPlaylistError.invalid(message)
            }
            player.chapterPlaylists.pendingAlerts.quickChoices.stopPreview(resume: false)
            guard playlists.start(player: player, playlistID: playback.id) else {
                let message = playlists.errorText ?? "Could not play this smart chapter playlist"
                if playlists.isActive && playlists.activePlaylistID == playback.id {
                    playlists.stop()
                }
                var restored = playlists.saved
                if let old = before.playlists.first(where: { $0.id == playback.id }) {
                    if let current = restored.playlists.firstIndex(where: { $0.id == playback.id }) {
                        restored.playlists[current] = old
                    }
                } else {
                    restored.playlists.removeAll { $0.id == playback.id }
                }
                restored.selectedID = before.selectedID
                _ = playlists.commit(restored, recordUndo: false)
                if changedPlaybackID { _ = change(smartRollback(selected)) }
                throw ChapterPlaylistError.invalid(message)
            }
            errorText = nil
            statusText = "Playing \(selected.name)"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func smartRollback(_ selected: SmartChapterPlaylist) -> SmartChapterPlaylistState {
        var result = state
        if let index = result.playlists.firstIndex(where: { $0.id == selected.id }) {
            result.playlists[index].playbackPlaylistID = selected.playbackPlaylistID
        }
        return result
    }

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = SmartChapterPlaylistState()
            try store.save(empty)
            state = empty
            deleted = nil
            loadFailed = false
            errorText = nil
            statusText = "Smart chapter playlists were reset and the unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover smart chapter playlists: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    private func change(_ next: SmartChapterPlaylistState) -> Bool {
        guard !loadFailed else {
            errorText = "Recover smart chapter playlists before making changes"
            return false
        }
        do {
            try next.validate()
            try store?.save(next)
            state = next
            errorText = nil
            return true
        } catch {
            errorText = "Could not save smart chapter playlists: \(error.localizedDescription)"
            return false
        }
    }
}
