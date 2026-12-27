import Combine
import Foundation
import AudioPlayerCore

public struct PodcastActionDraft: Identifiable, Equatable {
    public var item: PodcastActionItem
    public var timeText: String
    public var tagsText: String
    public var status: PodcastActionStatus

    public var id: UUID { item.id }

    public init(item: PodcastActionItem) {
        self.item = item
        self.timeText = ReadingDraft.format(item.source.timestamp)
        self.tagsText = item.tags.joined(separator: ", ")
        self.status = item.status
    }
}

@MainActor
public final class PodcastActionModel: ObservableObject {
    @Published public private(set) var saved = PodcastActionState()
    @Published public var draft: PodcastActionDraft?
    @Published public var filter = PodcastActionFilter()
    @Published public var selection: Set<UUID> = []
    @Published public private(set) var suggestions: [PodcastActionSuggestion] = []
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastActionState] = []
    private var store: StudyFileStore<PodcastActionState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var canEdit: Bool { !loadFailed && draft == nil }
    public var now: Date { player?.currentDate() ?? Date() }
    public var today: PodcastActionDay { PodcastActionDay(now) }
    public var visibleItems: [PodcastActionItem] { saved.filtered(filter, now: now) }
    public var groups: [PodcastActionGroup] { saved.groups(filter, now: now) }
    public var selectedVisible: Set<UUID> { selection.intersection(Set(visibleItems.map(\.id))) }

    private var previousBackup: StudyFileStore<PodcastActionState>? {
        guard let store else { return nil }
        return StudyFileStore(fileURL: store.fileURL.appendingPathExtension("previous"))
    }

    public func attach(_ store: StudyFileStore<PodcastActionState>) {
        self.store = store
        reload()
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        objectWillChange.send()
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? PodcastActionState()
            loadFailed = false
            errorText = nil
            draft = nil
            suggestions = []
            selection = []
            undoStack = []
            repairFilters()
        } catch {
            loadFailed = true
            errorText = "Could not read the saved action items: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            var value = PodcastActionState()
            var message = "Action items recovered"
            do {
                value = try store.load() ?? PodcastActionState()
            } catch {
                guard error is DecodingError || error is PodcastActionError || error is PodcastGlossaryError else {
                    throw error
                }
                let corrupt = try Data(contentsOf: store.fileURL)
                let archive = store.fileURL.appendingPathExtension("corrupt-\(UUID().uuidString)")
                try corrupt.write(to: archive, options: .atomic)
                if let backup = previousBackup, let restored = try? backup.load() {
                    value = restored
                    message = "Restored the previous action items and kept the unreadable data in a backup file"
                } else {
                    message = "Started a new action list and kept the unreadable data in a backup file"
                }
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            draft = nil
            suggestions = []
            selection = []
            undoStack = []
            repairFilters()
            statusText = message
            return true
        } catch {
            errorText = "Could not recover action items: \(error.localizedDescription)"
            return false
        }
    }

    private func persist(_ value: PodcastActionState) throws {
        try value.validate()
        if let store {
            if FileManager.default.fileExists(atPath: store.fileURL.path) {
                try previousBackup?.save(saved)
            }
            try store.save(value)
        }
    }

    private func repairFilters() {
        if let episode = filter.episodeID, !saved.episodes.contains(where: { $0.id == episode }) {
            filter.episodeID = nil
        }
        if let tag = filter.tag,
           !saved.tags.contains(where: { PodcastGlossaryText.key($0) == PodcastGlossaryText.key(tag) }) {
            filter.tag = nil
        }
        selection.formIntersection(Set(saved.items.map(\.id)))
    }

    @discardableResult
    private func change(
        _ message: String,
        savingDraft: Bool = false,
        _ body: (inout PodcastActionState) throws -> Void
    ) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved action items before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel the action you are editing first"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            if next != saved {
                try persist(next)
                undoStack.append(saved)
                if undoStack.count > 30 { undoStack.removeFirst() }
                saved = next
            }
            repairFilters()
            suggestions.removeAll { saved.containsDuplicate(of: $0.item) }
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func transcriptCues(for trackID: UUID) -> [TranscriptCue] {
        guard let player, let track = tracks.first(where: { $0.id == trackID }) else { return [] }
        let cues: [TranscriptCue]
        if let cached = player.transcriptsByTrackID[trackID] {
            cues = cached.cues
        } else {
            cues = TranscriptSidecarLoader.load(beside: track.url).cues
        }
        return cues.filter {
            $0.startTime.isFinite && $0.startTime >= 0 && $0.startTime <= 1_000_000 &&
                (track.duration == 0 || $0.startTime <= track.duration) &&
                !PodcastGlossaryText.clean($0.text).isEmpty
        }.sorted { $0.startTime < $1.startTime }
    }

    private func currentItem() throws -> PodcastActionItem {
        guard let player, let track = player.currentTrack else {
            throw PodcastActionError.invalid("Play an episode to capture an action at the current moment")
        }
        let time = player.currentTime
        let source = try PodcastGlossarySource(track: track, timestamp: time)
        let cue = transcriptCues(for: track.id).last(where: { $0.startTime <= time })
        var quote = ""
        if let cue, time <= cue.endTime || time - cue.startTime <= 10 {
            quote = String(PodcastGlossaryText.clean(cue.text).prefix(5_000))
        }
        return PodcastActionItem(quote: quote, source: source, createdAt: now)
    }

    private func allowDraft() -> Bool {
        guard canEdit else {
            errorText = loadFailed ? "Recover the saved action items before making changes" : "Save or cancel the action you are editing first"
            return false
        }
        return true
    }

    @discardableResult
    public func beginCurrent() -> Bool {
        guard allowDraft() else { return false }
        do {
            draft = PodcastActionDraft(item: try currentItem())
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func quickAdd(_ title: String) -> Bool {
        guard allowDraft() else { return false }
        do {
            var item = try currentItem()
            item.title = title
            let date = now
            return change("Added action at the current moment") { state in
                try state.put(item, now: date)
            }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func beginNew(trackID: UUID?, timestamp: TimeInterval? = nil, quote: String = "") -> Bool {
        guard allowDraft() else { return false }
        do {
            guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
                throw PodcastActionError.invalid("Choose an episode that is still in the library")
            }
            var time = timestamp ?? 0
            if timestamp == nil, let player, player.currentTrack?.id == trackID {
                time = player.currentTime
            }
            let item = PodcastActionItem(
                quote: String(PodcastGlossaryText.clean(quote).prefix(5_000)),
                source: try PodcastGlossarySource(track: track, timestamp: time),
                createdAt: now
            )
            draft = PodcastActionDraft(item: item)
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func edit(_ id: UUID) -> Bool {
        guard allowDraft(), let item = saved.items.first(where: { $0.id == id }) else { return false }
        draft = PodcastActionDraft(item: item)
        errorText = nil
        return true
    }

    public func cancelDraft() {
        draft = nil
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func changeDraftEpisode(_ trackID: UUID) -> Bool {
        guard var value = draft else { return false }
        guard value.item.source.trackID != trackID else { return true }
        guard let track = tracks.first(where: { $0.id == trackID }) else { return false }
        do {
            value.item.source = try PodcastGlossarySource(track: track, timestamp: 0)
            value.item.quote = ""
            value.timeText = "0:00"
            draft = value
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard let draft else { return false }
        do {
            var item = draft.item
            let time = try PodcastGlossaryText.parseTimestamp(draft.timeText)
            if let track = tracks.first(where: { $0.id == item.source.trackID }) {
                if item.source.timestamp != time {
                    item.source = try PodcastGlossarySource(track: track, timestamp: time)
                }
            } else {
                item.source.timestamp = time
                try item.source.validate()
            }
            item.tags = PodcastGlossaryText.tags(draft.tagsText)
            let value = try item.cleaned()
            let date = now
            let status = draft.status
            let success = change("Saved action", savingDraft: true) { state in
                try state.put(value, now: date)
                try state.setStatus(status, for: [value.id], now: date)
            }
            if success { self.draft = nil }
            return success
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func setStatus(_ status: PodcastActionStatus, for ids: Set<UUID>) -> Bool {
        let date = now
        let success = change("Marked as \(status.rawValue.lowercased())") { state in
            try state.setStatus(status, for: ids, now: date)
        }
        return success
    }

    @discardableResult
    public func toggleCompletion(_ id: UUID) -> Bool {
        guard let item = saved.items.first(where: { $0.id == id }) else { return false }
        return setStatus(item.status == .completed ? .todo : .completed, for: [id])
    }

    @discardableResult
    public func toggleStep(_ stepID: UUID, in id: UUID) -> Bool {
        let date = now
        return change("Updated action step") { state in
            try state.toggleStep(stepID, in: id, now: date)
        }
    }

    @discardableResult
    public func postpone(_ ids: Set<UUID>, days: Int) -> Bool {
        let date = now
        return change("Postponed open actions by \(days) \(days == 1 ? "day" : "days")") { state in
            try state.postpone(ids, days: days, now: date)
        }
    }

    @discardableResult
    public func setPriority(_ priority: PodcastActionPriority, for ids: Set<UUID>) -> Bool {
        let date = now
        return change("Changed priority to \(priority.rawValue.lowercased())") { state in
            try state.setPriority(priority, for: ids, now: date)
        }
    }

    @discardableResult
    public func delete(_ ids: Set<UUID>) -> Bool {
        change("Deleted actions") { state in
            try state.delete(ids)
        }
    }

    @discardableResult
    public func scanTranscripts(trackID: UUID?) -> Bool {
        guard canEdit else { return false }
        let chosen: [AudioTrack]
        if let trackID {
            guard let track = tracks.first(where: { $0.id == trackID }) else {
                errorText = "Choose an episode that is still in the library"
                return false
            }
            chosen = [track]
        } else {
            chosen = tracks
        }
        let date = now
        suggestions = chosen.flatMap { track in
            PodcastActionExtractor.suggestions(cues: transcriptCues(for: track.id), track: track, state: saved, now: date)
        }
        errorText = nil
        statusText = suggestions.isEmpty ? "No new actions found in transcripts" : "Found \(suggestions.count) suggested actions"
        return true
    }

    @discardableResult
    public func reviewSuggestion(_ id: UUID) -> Bool {
        guard allowDraft(), let suggestion = suggestions.first(where: { $0.id == id }) else { return false }
        var item = suggestion.item
        item = PodcastActionItem(title: item.title, quote: item.quote, source: item.source, createdAt: now)
        draft = PodcastActionDraft(item: item)
        errorText = nil
        return true
    }

    @discardableResult
    public func importSuggestions(_ ids: Set<UUID>) -> Bool {
        let chosen = suggestions.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else {
            errorText = "Select at least one suggested action"
            return false
        }
        let date = now
        let success = change("Added \(chosen.count) suggested actions") { state in
            for suggestion in chosen where !state.containsDuplicate(of: suggestion.item) {
                let item = suggestion.item
                try state.put(PodcastActionItem(title: item.title, quote: item.quote, source: item.source, createdAt: date), now: date)
            }
        }
        if success { suggestions.removeAll { ids.contains($0.id) } }
        return success
    }

    public func dismissSuggestion(_ id: UUID) {
        suggestions.removeAll { $0.id == id }
    }

    @discardableResult
    public func undo() -> Bool {
        guard canEdit, let previous = undoStack.last else { return false }
        do {
            try persist(previous)
            saved = previous
            undoStack.removeLast()
            suggestions = []
            repairFilters()
            errorText = nil
            statusText = "Undid the last action change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ source: PodcastGlossarySource) -> Bool {
        guard let track = tracks.first(where: { $0.id == source.trackID }) else { return false }
        return track.duration == 0 || source.timestamp <= track.duration
    }

    @discardableResult
    public func play(_ id: UUID) -> Bool {
        guard let item = saved.items.first(where: { $0.id == id }),
              let player, isAvailable(item.source) else {
            errorText = "This episode moment is no longer available in the library"
            return false
        }
        guard player.playFromLibrary(trackID: item.source.trackID), player.seek(to: item.source.timestamp) else {
            errorText = "Could not play this episode"
            return false
        }
        if !loadFailed { errorText = nil }
        return true
    }

    @discardableResult
    public func export(to url: URL, filteredOnly: Bool = false) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved action items before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
            errorText = "Save this export as a .md file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = Set(tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() })
        if let store {
            protected.insert(store.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            protected.insert(store.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        if let backup = previousBackup {
            protected.insert(backup.fileURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved action data"
            return false
        }
        do {
            var applied = filter
            if !filteredOnly {
                applied = PodcastActionFilter(scope: .all)
                applied.grouping = filter.grouping
                applied.sort = filter.sort
            }
            let content = saved.markdown(applied, now: now)
            try Data(content.utf8).write(to: url, options: .atomic)
            statusText = "Exported action items"
            errorText = nil
            return true
        } catch {
            errorText = "Could not export action items: \(error.localizedDescription)"
            return false
        }
    }

    public var protectedStorageURLs: Set<URL> {
        var result = Set<URL>()
        if let store {
            result.insert(store.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            result.insert(store.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        if let backup = previousBackup {
            result.insert(backup.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            result.insert(backup.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        return result
    }

    @discardableResult
    public func scheduleCarryOver(_ ids: Set<UUID>, from week: ReviewWeek) -> Bool {
        let date = now
        return change("Scheduled carried-over actions") { state in
            try state.scheduleCarryOver(ids, from: week, now: date)
        }
    }

    @discardableResult
    public func addWeeklyFollowUp(_ item: PodcastActionItem) -> Bool {
        let date = now
        return change("Added follow-up action from weekly review") { state in
            try state.put(item, now: date)
        }
    }

    @discardableResult
    public func scheduleMonthlyCarryOver(_ ids: Set<UUID>, from month: ReviewMonth) -> Bool {
        let date = now
        return change("Scheduled actions for next month") { state in
            try state.scheduleMonthlyCarryOver(ids, from: month, now: date)
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
