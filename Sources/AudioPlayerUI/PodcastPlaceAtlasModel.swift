import Combine
import Foundation
import AudioPlayerCore

public struct PodcastAtlasDraftInput {
    public var place: PodcastAtlasPlace
    public var aliases: String
    public var latitude: String
    public var longitude: String
    public var trackID: UUID?
    public var timeText: String
    public var excerpt: String

    public init(place: PodcastAtlasPlace, aliases: String, latitude: String, longitude: String, trackID: UUID?, timeText: String, excerpt: String) {
        self.place = place
        self.aliases = aliases
        self.latitude = latitude
        self.longitude = longitude
        self.trackID = trackID
        self.timeText = timeText
        self.excerpt = excerpt
    }
}

@MainActor
public final class PodcastPlaceAtlasModel: ObservableObject {
    @Published public private(set) var saved = PodcastAtlasState()
    @Published public var draft: PodcastAtlasPlace?
    @Published public private(set) var draftMentionID: UUID?
    @Published public var filter = PodcastAtlasFilter()
    @Published public private(set) var suggestions: [PodcastAtlasSuggestion] = []
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastAtlasState] = []
    @Published public private(set) var lastPlayedMentionID: UUID?
    private var store: StudyFileStore<PodcastAtlasState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var currentTrack: AudioTrack? { player?.currentTrack }
    public var canEdit: Bool { !loadFailed && draft == nil }
    public var visiblePlaces: [PodcastAtlasPlace] { saved.filtered(filter) }
    public var now: Date { player?.currentDate() ?? Date() }

    public func attach(_ store: StudyFileStore<PodcastAtlasState>) {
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
            saved = try store.load() ?? PodcastAtlasState()
            loadFailed = false
            errorText = nil
            clearTransient()
            undoStack = []
            repairFilters()
        } catch {
            loadFailed = true
            errorText = "Could not read the saved place atlas: \(error.localizedDescription)"
        }
    }

    private func clearTransient() {
        draft = nil
        draftMentionID = nil
        suggestions = []
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastAtlasState
            var reset = false
            do {
                value = try store.load() ?? PodcastAtlasState()
            } catch is DecodingError {
                value = PodcastAtlasState()
                reset = true
            } catch is PodcastAtlasError {
                value = PodcastAtlasState()
                reset = true
            } catch is PodcastGlossaryError {
                value = PodcastAtlasState()
                reset = true
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            clearTransient()
            undoStack = []
            repairFilters()
            statusText = reset ? "Started a new atlas and kept the unreadable data in a backup file" : "Place atlas recovered"
            return true
        } catch {
            errorText = "Could not recover the place atlas: \(error.localizedDescription)"
            return false
        }
    }

    private func repairFilters() {
        if let region = filter.region,
           !saved.regions.contains(where: { PodcastGlossaryText.key($0) == PodcastGlossaryText.key(region) }) {
            filter.region = nil
        }
        if let country = filter.country,
           !saved.countries.contains(where: { PodcastGlossaryText.key($0) == PodcastGlossaryText.key(country) }) {
            filter.country = nil
        }
        if let episode = filter.episodeID, !saved.episodes.contains(where: { $0.id == episode }) {
            filter.episodeID = nil
        }
    }

    @discardableResult
    private func change(_ message: String, savingDraft: Bool = false, _ body: (inout PodcastAtlasState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved place atlas before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel the place you are editing first"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            if next != saved {
                try store?.save(next)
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

    private func begin(_ place: PodcastAtlasPlace, mentionID: UUID?) {
        draftMentionID = mentionID ?? place.mentions.first?.id
        draft = place
        errorText = nil
    }

    @discardableResult
    public func beginCurrent() -> Bool {
        guard let player, let track = player.currentTrack else {
            errorText = "Play an episode to save a place at the current moment"
            return false
        }
        return beginNew(trackID: track.id, timestamp: player.currentTime)
    }

    @discardableResult
    public func beginNew(trackID: UUID?, timestamp: TimeInterval? = nil, excerpt: String = "") -> Bool {
        guard canEdit else {
            errorText = loadFailed ? "Recover the saved place atlas before making changes" : "Save or cancel the place you are editing first"
            return false
        }
        do {
            guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
                throw PodcastAtlasError.invalid("Choose an episode that is still in the library")
            }
            var time = timestamp ?? 0
            if timestamp == nil, let player, player.currentTrack?.id == trackID {
                time = player.currentTime
            }
            let mention = PodcastAtlasMention(
                source: try PodcastGlossarySource(track: track, timestamp: time),
                excerpt: String(PodcastGlossaryText.clean(excerpt).prefix(3_000))
            )
            begin(PodcastAtlasPlace(mentions: [mention]), mentionID: mention.id)
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func edit(_ id: UUID) -> Bool {
        guard canEdit, let place = saved.places.first(where: { $0.id == id }) else { return false }
        begin(place, mentionID: place.mentions.first?.id)
        return true
    }

    public func cancelDraft() {
        draft = nil
        draftMentionID = nil
        if !loadFailed { errorText = nil }
    }

    public func currentSource() -> PodcastGlossarySource? {
        do {
            guard let player, let track = player.currentTrack else {
                throw PodcastAtlasError.invalid("Play an episode to capture the current moment")
            }
            return try PodcastGlossarySource(track: track, timestamp: player.currentTime)
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    private func source(trackID: UUID?, time: TimeInterval, previous: PodcastGlossarySource?) throws -> PodcastGlossarySource {
        if var previous, previous.trackID == trackID {
            guard time.isFinite, time >= 0, time <= 1_000_000 else {
                throw PodcastAtlasError.invalid("Enter a valid timestamp")
            }
            if let track = tracks.first(where: { $0.id == trackID }), track.duration > 0, time > track.duration {
                throw PodcastAtlasError.invalid("The timestamp is beyond the end of this episode")
            }
            previous.timestamp = time
            return previous
        }
        guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
            throw PodcastAtlasError.invalid("Choose an episode that is still in the library")
        }
        return try PodcastGlossarySource(track: track, timestamp: time)
    }

    @discardableResult
    public func saveDraft(_ input: PodcastAtlasDraftInput, combineExisting: Bool = false) -> Bool {
        guard draft != nil else { return false }
        do {
            var place = input.place
            place.aliases = PodcastGlossaryText.tags(input.aliases)
            place.coordinate = try PodcastAtlasCoordinate.parse(latitude: input.latitude, longitude: input.longitude)
            guard let index = place.mentions.firstIndex(where: { $0.id == draftMentionID }) else {
                throw PodcastAtlasError.invalid("The episode mention being edited no longer exists")
            }
            let time = try PodcastGlossaryText.parseTimestamp(input.timeText)
            place.mentions[index].source = try source(trackID: input.trackID, time: time, previous: place.mentions[index].source)
            place.mentions[index].excerpt = input.excerpt
            if place.status == .visited {
                if place.visitedAt == nil { place.visitedAt = now }
            } else {
                place.visitedAt = nil
            }
            let value = try place.cleaned()
            let isNew = !saved.places.contains(where: { $0.id == value.id })
            let success = change("Saved place", savingDraft: true) { state in
                if combineExisting && isNew {
                    if let target = state.matchingIndex(for: value) {
                        try state.collect(value, targetID: state.places[target].id)
                        if !value.notes.isEmpty && state.places[target].notes != value.notes {
                            state.places[target].notes = [state.places[target].notes, value.notes]
                                .filter { !$0.isEmpty }.joined(separator: "\n\n")
                        }
                        if value.status != .mentioned {
                            state.places[target].status = value.status
                            state.places[target].visitedAt = value.visitedAt
                        }
                        state.places[target].aliases = PodcastGlossaryText.unique(state.places[target].aliases + value.aliases)
                    } else {
                        try state.put(value)
                    }
                } else {
                    try state.put(value)
                }
            }
            if success {
                draft = nil
                draftMentionID = nil
                removeSavedSuggestions()
            }
            return success
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        change("Deleted place") { state in
            state.places.remove(at: try state.index(of: id))
        }
    }

    @discardableResult
    public func setStatus(_ status: PodcastAtlasVisitStatus, for id: UUID, note: String = "") -> Bool {
        let date = now
        return change("Marked place as \(status.title.lowercased())") { state in
            let index = try state.index(of: id)
            if status == .visited {
                if state.places[index].status != .visited || state.places[index].visitedAt == nil {
                    state.places[index].visitedAt = date
                }
            } else {
                state.places[index].visitedAt = nil
            }
            state.places[index].status = status
            let cleaned = PodcastGlossaryText.clean(note)
            if !cleaned.isEmpty {
                state.places[index].notes = [state.places[index].notes, cleaned]
                    .filter { !$0.isEmpty }.joined(separator: "\n\n")
            }
        }
    }

    @discardableResult
    public func addCurrentMention(to id: UUID) -> Bool {
        guard let source = currentSource() else { return false }
        return change("Added the current moment to this place") { state in
            let index = try state.index(of: id)
            let mention = PodcastAtlasMention(source: source)
            if state.places[index].mentions.contains(where: { $0.sameMoment(as: mention) }) {
                throw PodcastAtlasError.invalid("This moment is already saved for this place")
            }
            state.places[index].append(mention)
        }
    }

    @discardableResult
    public func removeMention(_ mentionID: UUID, from id: UUID) -> Bool {
        change("Removed episode mention") { state in
            let index = try state.index(of: id)
            guard state.places[index].mentions.count > 1 else {
                throw PodcastAtlasError.invalid("Keep at least one episode mention, or delete the place")
            }
            guard state.places[index].mentions.contains(where: { $0.id == mentionID }) else {
                throw PodcastAtlasError.invalid("This episode mention no longer exists")
            }
            state.places[index].mentions.removeAll { $0.id == mentionID }
        }
    }

    @discardableResult
    public func merge(_ sourceID: UUID, into targetID: UUID) -> Bool {
        let success = change("Merged places and kept their episode mentions") { state in
            try state.merge(sourceID, into: targetID)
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
                !PodcastGlossaryText.clean($0.text).isEmpty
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
            PodcastAtlasExtractor.suggestions(cues: transcriptCues(for: track.id), track: track, state: saved)
        }
        errorText = nil
        statusText = suggestions.isEmpty ? "No new place mentions found in transcripts" : "Found \(suggestions.count) place mentions"
        return true
    }

    @discardableResult
    public func reviewSuggestion(_ id: UUID) -> Bool {
        guard canEdit, let suggestion = suggestions.first(where: { $0.id == id }) else { return false }
        if let target = suggestion.targetID {
            guard var existing = saved.places.first(where: { $0.id == target }),
                  let mention = suggestion.place.mentions.first else {
                errorText = "This place no longer exists. Scan the transcripts again"
                return false
            }
            existing.append(mention)
            begin(existing, mentionID: mention.id)
        } else {
            begin(suggestion.place, mentionID: suggestion.place.mentions.first?.id)
        }
        return true
    }

    @discardableResult
    public func importSuggestions(_ ids: Set<UUID>, status: PodcastAtlasVisitStatus = .mentioned) -> Bool {
        let chosen = suggestions.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else {
            errorText = "Select at least one place mention"
            return false
        }
        let date = now
        let success = change("Added \(chosen.count) place mentions from transcripts") { state in
            for suggestion in chosen {
                var place = suggestion.place
                let existing = suggestion.targetID != nil || state.matchingIndex(for: place) != nil
                if !existing {
                    place.status = status
                    place.visitedAt = status == .visited ? date : nil
                }
                try state.collect(place, targetID: suggestion.targetID)
            }
        }
        if success {
            suggestions.removeAll { ids.contains($0.id) }
            removeSavedSuggestions()
        }
        return success
    }

    public func dismissSuggestion(_ id: UUID) {
        suggestions.removeAll { $0.id == id }
    }

    private func removeSavedSuggestions() {
        let state = saved
        suggestions.removeAll { suggestion in
            guard let mention = suggestion.place.mentions.first else { return true }
            let target: PodcastAtlasPlace?
            if let id = suggestion.targetID {
                target = state.places.first { $0.id == id }
            } else if let index = state.matchingIndex(for: suggestion.place) {
                target = state.places[index]
            } else {
                target = nil
            }
            return target?.mentions.contains(where: { $0.sameMoment(as: mention) }) ?? false
        }
    }

    @discardableResult
    public func undo() -> Bool {
        guard canEdit, let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            saved = previous
            undoStack.removeLast()
            suggestions = []
            repairFilters()
            errorText = nil
            statusText = "Undid the last place atlas change"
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
    public func play(_ mention: PodcastAtlasMention) -> Bool {
        guard let player, isAvailable(mention.source) else {
            errorText = "This episode moment is no longer available in the library"
            return false
        }
        guard player.playFromLibrary(trackID: mention.source.trackID), player.seek(to: mention.source.timestamp) else {
            errorText = "Could not play this episode"
            return false
        }
        lastPlayedMentionID = mention.id
        if !loadFailed { errorText = nil }
        return true
    }

    @discardableResult
    public func playNextMention() -> Bool {
        let mentions = visiblePlaces.flatMap { place in
            place.mentions.filter { filter.episodeID == nil || $0.source.trackID == filter.episodeID }
        }
        var start = 0
        if let lastPlayedMentionID, let index = mentions.firstIndex(where: { $0.id == lastPlayedMentionID }) {
            start = index + 1
        }
        guard start < mentions.count,
              let next = mentions[start...].first(where: { isAvailable($0.source) }) else {
            lastPlayedMentionID = nil
            errorText = "There are no more available place mentions. Play again to start from the beginning"
            return false
        }
        return play(next)
    }

    @discardableResult
    public func export(to url: URL, filteredOnly: Bool = false) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved place atlas before exporting"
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
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved atlas data"
            return false
        }
        do {
            let applied = filteredOnly ? filter : PodcastAtlasFilter()
            let content = ext == "csv" ? saved.csv(filter: applied) : saved.markdown(filter: applied)
            try Data(content.utf8).write(to: url, options: .atomic)
            statusText = "Exported place atlas"
            errorText = nil
            return true
        } catch {
            errorText = "Could not export place atlas: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
