import Combine
import Foundation
import AudioPlayerCore

public struct ReadingAliasDraft: Identifiable, Equatable {
    public let id: UUID
    public var text: String

    public init(id: UUID = UUID(), text: String = "") {
        self.id = id
        self.text = text
    }
}

public struct ReadingDraft: Identifiable, Equatable {
    public var item: ReadingItem
    public var mentionID: UUID
    public var timeText: String
    public var aliases: [ReadingAliasDraft]
    public var id: UUID { item.id }

    public init(item: ReadingItem, mentionID: UUID? = nil) {
        self.item = item
        let mention = item.mentions.first(where: { $0.id == mentionID }) ?? item.mentions.first
        self.mentionID = mention?.id ?? UUID()
        self.timeText = ReadingDraft.format(mention?.source.timestamp ?? 0)
        self.aliases = item.aliases.map { ReadingAliasDraft(text: $0) }
    }

    public static func format(_ seconds: TimeInterval) -> String {
        if seconds.rounded(.towardZero) == seconds {
            return PodcastGlossaryText.timestamp(seconds)
        }
        return String(seconds)
    }

    public var mentionIndex: Int? {
        item.mentions.firstIndex(where: { $0.id == mentionID })
    }
}

@MainActor
public final class PodcastReadingListModel: ObservableObject {
    @Published public private(set) var saved = ReadingListState()
    @Published public var draft: ReadingDraft?
    @Published public var filter = ReadingFilter()
    @Published public private(set) var suggestions: [ReadingSuggestion] = []
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [ReadingListState] = []
    private var store: StudyFileStore<ReadingListState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var currentTrack: AudioTrack? { player?.currentTrack }
    public var canEdit: Bool { !loadFailed && draft == nil }
    public var visibleItems: [ReadingItem] { saved.filtered(filter) }
    private var now: Date { player?.currentDate() ?? Date() }

    public var previousBackup: StudyFileStore<ReadingListState>? {
        guard let store else { return nil }
        return StudyFileStore(fileURL: store.fileURL.appendingPathExtension("previous"))
    }

    public func attach(_ store: StudyFileStore<ReadingListState>) {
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
            saved = try store.load() ?? ReadingListState()
            loadFailed = false
            errorText = nil
            draft = nil
            suggestions = []
            undoStack = []
            repairFilters()
        } catch {
            loadFailed = true
            errorText = "Could not read the saved reading list: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            var value = ReadingListState()
            var message = "Reading list recovered"
            do {
                value = try store.load() ?? ReadingListState()
            } catch {
                guard isCorrupt(error) else { throw error }
                let corrupt = try Data(contentsOf: store.fileURL)
                let archive = store.fileURL.appendingPathExtension("corrupt-\(UUID().uuidString)")
                try corrupt.write(to: archive, options: .atomic)
                if let backup = previousBackup, let restored = try? backup.load() {
                    value = restored
                    message = "Restored the previous reading list and kept the unreadable data in a backup file"
                } else {
                    message = "Started a new reading list and kept the unreadable data in a backup file"
                }
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            draft = nil
            suggestions = []
            undoStack = []
            repairFilters()
            statusText = message
            return true
        } catch {
            errorText = "Could not recover the reading list: \(error.localizedDescription)"
            return false
        }
    }

    private func isCorrupt(_ error: Error) -> Bool {
        error is DecodingError || error is ReadingListError || error is PodcastGlossaryError
    }

    private func persist(_ value: ReadingListState) throws {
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
    }

    @discardableResult
    private func change(_ message: String, savingDraft: Bool = false, _ body: (inout ReadingListState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved reading list before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel the reading item you are editing first"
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
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func beginCurrent() -> Bool {
        guard let player, let track = player.currentTrack else {
            errorText = "Play an episode to save reading at the current moment"
            return false
        }
        let time = player.currentTime
        let cue = transcriptCues(for: track.id).last(where: { $0.startTime <= time })
        let quote: String
        var recommender = ""
        if let cue, time <= cue.endTime || time - cue.startTime <= 10 {
            let parsed = PodcastReadingExtractor.speaker(in: cue.text)
            quote = parsed.body
            recommender = parsed.name
        } else {
            quote = ""
        }
        let success = beginNew(trackID: track.id, timestamp: time, quote: quote)
        if success, var value = draft, let index = value.mentionIndex {
            value.item.mentions[index].recommender = recommender
            draft = value
        }
        return success
    }

    @discardableResult
    public func beginNew(trackID: UUID?, timestamp: TimeInterval? = nil, quote: String = "") -> Bool {
        guard canEdit else {
            errorText = loadFailed ? "Recover the saved reading list before making changes" : "Save or cancel the reading item you are editing first"
            return false
        }
        do {
            guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
                throw ReadingListError.invalid("Choose an episode that is still in the library")
            }
            var time = timestamp ?? 0
            if timestamp == nil, let player, player.currentTrack?.id == trackID {
                time = player.currentTime
            }
            let parsed = PodcastReadingExtractor.speaker(in: ReadingText.clean(quote))
            let mention = ReadingMention(
                source: try PodcastGlossarySource(track: track, timestamp: time),
                recommender: parsed.name,
                quote: String(parsed.body.prefix(5_000))
            )
            draft = ReadingDraft(item: ReadingItem(mentions: [mention], createdAt: now))
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func edit(_ id: UUID, mentionID: UUID? = nil) -> Bool {
        guard canEdit, let item = saved.items.first(where: { $0.id == id }) else { return false }
        draft = ReadingDraft(item: item, mentionID: mentionID)
        errorText = nil
        return true
    }

    public func cancelDraft() {
        draft = nil
        if !loadFailed { errorText = nil }
    }

    public var draftDuplicate: ReadingItem? {
        guard let draft, !ReadingText.key(draft.item.title).isEmpty,
              let index = saved.matchingIndex(for: draft.item, excluding: draft.item.id) else { return nil }
        return saved.items[index]
    }

    @discardableResult
    public func saveDraft(combineExisting: Bool = false) -> Bool {
        guard let draft else { return false }
        do {
            var item = draft.item
            guard let index = item.mentions.firstIndex(where: { $0.id == draft.mentionID }) else {
                throw ReadingListError.invalid("The episode mention being edited no longer exists")
            }
            let time = try PodcastGlossaryText.parseTimestamp(draft.timeText)
            var source = item.mentions[index].source
            if let track = tracks.first(where: { $0.id == source.trackID }) {
                if source.timestamp != time || source.episodeTitle.isEmpty {
                    source = try PodcastGlossarySource(track: track, timestamp: time)
                }
            } else {
                source.timestamp = time
                try source.validate()
            }
            item.mentions[index].source = source
            item.aliases = draft.aliases.map(\.text)
            let value = try item.cleaned()
            let date = now
            let success = change("Saved reading item", savingDraft: true) { state in
                if combineExisting, let target = state.matchingIndex(for: value, excluding: value.id) {
                    let targetID = state.items[target].id
                    try state.put(value, now: date)
                    try state.merge(value.id, into: targetID, now: date)
                } else {
                    try state.put(value, now: date)
                }
            }
            if success {
                self.draft = nil
                suggestions = []
            }
            return success
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func changeDraftEpisode(_ trackID: UUID) -> Bool {
        guard var value = draft, let index = value.mentionIndex,
              let track = tracks.first(where: { $0.id == trackID }) else { return false }
        do {
            value.item.mentions[index].source = try PodcastGlossarySource(track: track, timestamp: 0)
            value.timeText = "0:00"
            draft = value
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func update(_ id: UUID, message: String = "Updated reading item", _ body: (inout ReadingItem) throws -> Void) -> Bool {
        let date = now
        return change(message) { state in
            let index = try state.index(of: id)
            var item = state.items[index]
            try body(&item)
            item = try item.cleaned()
            if item != state.items[index] {
                item.updatedAt = date
                state.items[index] = item
            }
        }
    }

    @discardableResult
    public func setStatus(_ status: ReadingStatus, for id: UUID) -> Bool {
        update(id, message: "Marked as \(status.rawValue.lowercased())") { $0.setStatus(status) }
    }

    @discardableResult
    public func setProgress(_ progress: Int, for id: UUID) -> Bool {
        update(id, message: "Updated reading progress") { try $0.setProgress(progress) }
    }

    @discardableResult
    public func setRating(_ rating: Int, for id: UUID) -> Bool {
        update(id, message: "Updated rating") { item in
            guard (0...5).contains(rating) else {
                throw ReadingListError.invalid("Choose a rating between 1 and 5 stars, or clear the rating")
            }
            item.rating = rating
        }
    }

    @discardableResult
    public func addTakeaway(_ text: String, to id: UUID) -> Bool {
        let date = now
        return update(id, message: "Added takeaway") { item in
            let cleaned = ReadingText.clean(text)
            guard !cleaned.isEmpty else { throw ReadingListError.invalid("Enter a takeaway") }
            item.takeaways.append(ReadingTakeaway(text: cleaned, createdAt: date))
        }
    }

    @discardableResult
    public func editTakeaway(_ takeawayID: UUID, text: String, in id: UUID) -> Bool {
        update(id, message: "Updated takeaway") { item in
            guard let index = item.takeaways.firstIndex(where: { $0.id == takeawayID }) else {
                throw ReadingListError.invalid("This takeaway no longer exists")
            }
            item.takeaways[index].text = text
        }
    }

    @discardableResult
    public func removeTakeaway(_ takeawayID: UUID, from id: UUID) -> Bool {
        update(id, message: "Removed takeaway") { item in
            item.takeaways.removeAll { $0.id == takeawayID }
        }
    }

    @discardableResult
    public func addCurrentMention(to id: UUID) -> Bool {
        guard let player, let track = player.currentTrack else {
            errorText = "Play an episode to capture the current moment"
            return false
        }
        do {
            let source = try PodcastGlossarySource(track: track, timestamp: player.currentTime)
            let cue = transcriptCues(for: track.id).last(where: { $0.startTime <= source.timestamp })
            var mention = ReadingMention(source: source)
            if let cue, source.timestamp <= cue.endTime || source.timestamp - cue.startTime <= 10 {
                let parsed = PodcastReadingExtractor.speaker(in: cue.text)
                mention.recommender = parsed.name
                mention.quote = String(parsed.body.prefix(5_000))
            }
            return update(id, message: "Added the current moment") { item in
                if item.mentions.contains(where: { $0.sameMoment(as: mention) }) {
                    throw ReadingListError.invalid("This moment is already saved for this reading item")
                }
                item.append(mention)
            }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func removeMention(_ mentionID: UUID, from id: UUID) -> Bool {
        update(id, message: "Removed episode mention") { item in
            guard item.mentions.count > 1 else {
                throw ReadingListError.invalid("Keep at least one episode mention, or delete the reading item")
            }
            item.mentions.removeAll { $0.id == mentionID }
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        let success = change("Deleted reading item") { state in
            state.items.remove(at: try state.index(of: id))
        }
        if success { suggestions = [] }
        return success
    }

    @discardableResult
    public func merge(_ sourceID: UUID, into targetID: UUID) -> Bool {
        let date = now
        let success = change("Merged reading items and kept their episode mentions") { state in
            try state.merge(sourceID, into: targetID, now: date)
        }
        if success { suggestions = [] }
        return success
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
                !ReadingText.clean($0.text).isEmpty
        }.sorted { $0.startTime < $1.startTime }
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
        suggestions = chosen.flatMap { track in
            PodcastReadingExtractor.suggestions(cues: transcriptCues(for: track.id), track: track, state: saved)
        }
        errorText = nil
        statusText = suggestions.isEmpty ? "No new reading recommendations found in transcripts" : "Found \(suggestions.count) reading recommendations"
        return true
    }

    @discardableResult
    public func reviewSuggestion(_ id: UUID) -> Bool {
        guard canEdit, let suggestion = suggestions.first(where: { $0.id == id }) else { return false }
        var item = suggestion.item
        var mentionID = item.mentions.first?.id
        if let index = saved.matchingIndex(for: item), let mention = item.mentions.first {
            var existing = saved.items[index]
            if existing.author.isEmpty { existing.author = item.author }
            if existing.category == .other { existing.category = item.category }
            existing.mentions.append(mention)
            item = existing
            mentionID = mention.id
        }
        draft = ReadingDraft(item: item, mentionID: mentionID)
        errorText = nil
        return true
    }

    @discardableResult
    public func importSuggestions(_ ids: Set<UUID>) -> Bool {
        let chosen = suggestions.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else {
            errorText = "Select at least one reading recommendation"
            return false
        }
        let date = now
        let success = change("Added \(chosen.count) reading recommendations from transcripts") { state in
            for suggestion in chosen {
                var item = suggestion.item
                if !state.items.contains(where: { $0.matches(item) }) {
                    item = ReadingItem(
                        id: item.id, title: item.title, author: item.author, kind: item.kind,
                        category: item.category, mentions: item.mentions, createdAt: date
                    )
                }
                try state.collect(item, now: date)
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
            statusText = "Undid the last reading list change"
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
    public func play(_ mention: ReadingMention) -> Bool {
        guard let player, isAvailable(mention.source) else {
            errorText = "This episode moment is no longer available in the library"
            return false
        }
        guard player.playFromLibrary(trackID: mention.source.trackID), player.seek(to: mention.source.timestamp) else {
            errorText = "Could not play this episode"
            return false
        }
        if !loadFailed { errorText = nil }
        return true
    }

    @discardableResult
    public func export(to url: URL, filteredOnly: Bool = false) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved reading list before exporting"
            return false
        }
        let ext = url.pathExtension.lowercased()
        guard url.isFileURL, ext == "md" || ext == "csv" else {
            errorText = "Save this export as a .md or .csv file"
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
            errorText = "Choose another file to avoid overwriting audio or saved reading data"
            return false
        }
        do {
            let applied = filteredOnly ? filter : ReadingFilter()
            let content = ext == "csv" ? saved.csv(filter: applied) : saved.markdown(filter: applied)
            try Data(content.utf8).write(to: url, options: .atomic)
            statusText = "Exported reading list"
            errorText = nil
            return true
        } catch {
            errorText = "Could not export reading list: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
