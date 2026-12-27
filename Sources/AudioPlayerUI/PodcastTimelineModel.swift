import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class PodcastTimelineModel: ObservableObject {
    @Published public private(set) var saved = PodcastTimelineState()
    @Published public private(set) var selectedID: UUID?
    @Published public var draft: PodcastTimelineEntry?
    @Published public var filter = PodcastTimelineFilter()
    @Published public private(set) var suggestions: [PodcastTimelineSuggestion] = []
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastTimelineState] = []
    private var store: StudyFileStore<PodcastTimelineState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var currentTrack: AudioTrack? { player?.currentTrack }
    public var selected: PodcastTimeline? { saved.timelines.first { $0.id == selectedID } }
    public var canEdit: Bool { !loadFailed && draft == nil }
    public var visibleEntries: [PodcastTimelineEntry] { selected?.filtered(filter) ?? [] }

    public func attach(_ store: StudyFileStore<PodcastTimelineState>) {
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
            saved = try store.load() ?? PodcastTimelineState()
            loadFailed = false
            errorText = nil
            draft = nil
            undoStack = []
            suggestions = []
            repairSelection()
        } catch {
            loadFailed = true
            errorText = "Could not read the saved timelines: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastTimelineState
            do {
                value = try store.load() ?? PodcastTimelineState()
            } catch is DecodingError {
                value = PodcastTimelineState()
            } catch is PodcastTimelineError {
                value = PodcastTimelineState()
            } catch is PodcastGlossaryError {
                value = PodcastTimelineState()
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            draft = nil
            undoStack = []
            suggestions = []
            repairSelection()
            statusText = "Timelines recovered"
            return true
        } catch {
            errorText = "Could not recover the timelines: \(error.localizedDescription)"
            return false
        }
    }

    private func repairSelection() {
        if !saved.timelines.contains(where: { $0.id == selectedID }) {
            selectedID = saved.timelines.first?.id
            filter = PodcastTimelineFilter()
            suggestions = []
        }
        guard let timeline = selected else { return }
        if let person = filter.person,
           !timeline.people.contains(where: { PodcastTimelineText.key($0) == PodcastTimelineText.key(person) }) {
            filter.person = nil
        }
        if let era = filter.eraID, !timeline.allEras.contains(where: { $0.id == era }) {
            filter.eraID = nil
        }
        if let episode = filter.episodeID, !timeline.episodes.contains(where: { $0.id == episode }) {
            filter.episodeID = nil
        }
    }

    @discardableResult
    private func change(_ message: String, savingDraft: Bool = false, _ body: (inout PodcastTimelineState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved timelines before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel the entry you are editing first"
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
            repairSelection()
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    private func update(_ message: String, savingDraft: Bool = false, _ body: (inout PodcastTimeline) throws -> Void) -> Bool {
        guard let id = selectedID else {
            errorText = "Create or select a timeline first"
            return false
        }
        return change(message, savingDraft: savingDraft) { state in
            let index = try state.index(of: id)
            try body(&state.timelines[index])
        }
    }

    @discardableResult
    public func create(title: String) -> Bool {
        let timeline = PodcastTimeline(title: PodcastGlossaryText.clean(title), createdAt: player?.currentDate() ?? Date())
        let success = change("Created timeline") { state in
            state.timelines.insert(timeline, at: 0)
        }
        if success {
            selectedID = timeline.id
            filter = PodcastTimelineFilter()
            suggestions = []
        }
        return success
    }

    public func select(_ id: UUID) {
        guard canEdit, saved.timelines.contains(where: { $0.id == id }) else { return }
        selectedID = id
        filter = PodcastTimelineFilter()
        suggestions = []
        errorText = nil
        statusText = nil
    }

    @discardableResult
    public func editDetails(title: String, summary: String) -> Bool {
        update("Updated timeline") { timeline in
            timeline.title = PodcastGlossaryText.clean(title)
            timeline.summary = PodcastGlossaryText.clean(summary)
        }
    }

    @discardableResult
    public func deleteSelected() -> Bool {
        guard let id = selectedID else { return false }
        return change("Deleted timeline") { state in
            let index = try state.index(of: id)
            state.timelines.remove(at: index)
        }
    }

    @discardableResult
    public func beginEntry(trackID: UUID?, kind: PodcastTimelineKind = .event) -> Bool {
        guard canEdit, selected != nil else {
            errorText = "Create or select a timeline before adding an entry"
            return false
        }
        do {
            guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
                throw PodcastTimelineError.invalid("Choose an episode that is still in the library")
            }
            var time: TimeInterval = 0
            if let player, player.currentTrack?.id == trackID {
                time = player.currentTime
            }
            draft = PodcastTimelineEntry(kind: kind, source: try PodcastGlossarySource(track: track, timestamp: time))
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func editEntry(_ id: UUID) -> Bool {
        guard canEdit, let entry = selected?.entries.first(where: { $0.id == id }) else { return false }
        draft = entry
        errorText = nil
        return true
    }

    @discardableResult
    public func addAnotherAccount(of id: UUID, trackID: UUID?) -> Bool {
        guard let original = selected?.entries.first(where: { $0.id == id }) else { return false }
        guard beginEntry(trackID: trackID, kind: original.kind) else { return false }
        draft?.title = original.title
        draft?.people = original.people
        draft?.place = original.place
        return true
    }

    public func cancelDraft() {
        draft = nil
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func useCurrentMoment() -> Bool {
        guard var entry = draft else { return false }
        do {
            guard let player, let track = player.currentTrack else {
                throw PodcastTimelineError.invalid("Play an episode to capture the current moment")
            }
            entry.source = try PodcastGlossarySource(track: track, timestamp: player.currentTime)
            draft = entry
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func saveDraft(startText: String, endText: String, peopleText: String, trackID: UUID?, timeText: String) -> Bool {
        guard var entry = draft else { return false }
        do {
            let start = PodcastGlossaryText.clean(startText)
            let end = PodcastGlossaryText.clean(endText)
            entry.start = start.isEmpty ? nil : try PodcastHistoricalDate.parse(start)
            entry.end = end.isEmpty ? nil : try PodcastHistoricalDate.parse(end)
            entry.people = PodcastGlossaryText.unique(peopleText.components(separatedBy: ","))
            let time = try PodcastGlossaryText.parseTimestamp(timeText)
            if trackID == entry.source.trackID {
                if let track = tracks.first(where: { $0.id == trackID }), track.duration > 0, time > track.duration {
                    throw PodcastTimelineError.invalid("The timestamp is beyond the end of this episode")
                }
                entry.source.timestamp = time
            } else if let trackID, let track = tracks.first(where: { $0.id == trackID }) {
                entry.source = try PodcastGlossarySource(track: track, timestamp: time)
            } else {
                throw PodcastTimelineError.invalid("Choose an episode that is still in the library")
            }
            let value = try entry.cleaned()
            let success = update("Saved timeline entry", savingDraft: true) { timeline in
                try timeline.put(value)
            }
            if success {
                draft = nil
                removeSavedSuggestions()
            }
            return success
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func deleteEntry(_ id: UUID) -> Bool {
        update("Deleted timeline entry") { try $0.remove(id) }
    }

    @discardableResult
    public func resolveConflict(key: String, using id: UUID) -> Bool {
        update("Applied the chosen date and kept every source") { timeline in
            try timeline.resolveConflict(key: key, using: id)
        }
    }

    @discardableResult
    public func keepSeparate(key: String) -> Bool {
        update("Kept these accounts as separate events") { timeline in
            try timeline.keepSeparate(key: key)
        }
    }

    @discardableResult
    public func addEra(name: String, start: String, end: String) -> Bool {
        update("Added era") { timeline in
            let first = try PodcastHistoricalDate.parse(start)
            let last = try PodcastHistoricalDate.parse(end)
            guard first.month == nil, last.month == nil, !first.isDecade, !last.isDecade else {
                throw PodcastTimelineError.invalid("Enter the first and last years of this era")
            }
            let era = PodcastTimelineEra(name: PodcastGlossaryText.clean(name), startYear: first.year, endYear: last.year)
            try era.validate()
            timeline.eras.append(era)
        }
    }

    @discardableResult
    public func deleteEra(_ id: UUID) -> Bool {
        update("Deleted era") { timeline in
            timeline.eras.removeAll { $0.id == id }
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

    @discardableResult
    public func scanTranscripts(trackID: UUID?) -> Bool {
        guard canEdit, let timeline = selected else { return false }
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
            PodcastTimelineExtractor.suggestions(cues: transcriptCues(for: track.id), track: track, timeline: timeline)
        }
        errorText = nil
        statusText = suggestions.isEmpty ? "No new dated transcript lines found" : "Found \(suggestions.count) dated transcript lines"
        return true
    }

    @discardableResult
    public func reviewSuggestion(_ id: UUID) -> Bool {
        guard canEdit, let suggestion = suggestions.first(where: { $0.id == id }) else { return false }
        draft = suggestion.entry
        errorText = nil
        return true
    }

    @discardableResult
    public func importSuggestions(_ ids: Set<UUID>) -> Bool {
        let chosen = suggestions.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else {
            errorText = "Select at least one transcript suggestion"
            return false
        }
        let success = update("Added \(chosen.count) entries from transcripts") { timeline in
            for suggestion in chosen {
                try timeline.put(suggestion.entry)
            }
        }
        if success {
            suggestions.removeAll { ids.contains($0.id) }
            removeSavedSuggestions()
        }
        return success
    }

    private func removeSavedSuggestions() {
        guard let timeline = selected else {
            suggestions = []
            return
        }
        suggestions.removeAll { suggestion in
            timeline.entries.contains { entry in
                entry.id == suggestion.entry.id ||
                    (entry.source.trackID == suggestion.entry.source.trackID &&
                     entry.source.timestamp == suggestion.entry.source.timestamp &&
                     entry.start == suggestion.entry.start)
            }
        }
    }

    @discardableResult
    public func beginFromTranscript(trackID: UUID, cue: TranscriptCue) -> Bool {
        guard canEdit, selected != nil else {
            errorText = "Create or select a timeline before adding an entry"
            return false
        }
        do {
            guard let track = tracks.first(where: { $0.id == trackID }) else {
                throw PodcastTimelineError.invalid("Choose an episode that is still in the library")
            }
            let source = try PodcastGlossarySource(track: track, timestamp: cue.startTime)
            let text = PodcastGlossaryText.clean(cue.text)
            draft = PodcastTimelineEntry(
                title: String(text.prefix(300)),
                start: PodcastTimelineExtractor.detectedDates(in: text).first?.date,
                notes: String(text.prefix(3_000)),
                source: source
            )
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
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
            repairSelection()
            errorText = nil
            statusText = "Undid the last timeline change"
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
    public func play(_ source: PodcastGlossarySource) -> Bool {
        guard let player, isAvailable(source) else {
            errorText = "This episode moment is no longer available in the library"
            return false
        }
        guard player.playFromLibrary(trackID: source.trackID), player.seek(to: source.timestamp) else {
            errorText = "Could not play this episode"
            return false
        }
        if !loadFailed { errorText = nil }
        return true
    }

    @discardableResult
    public func playNext(after entryID: UUID?) -> Bool {
        let entries = visibleEntries
        let start: Int
        if let entryID, let index = entries.firstIndex(where: { $0.id == entryID }) {
            start = index + 1
        } else {
            start = 0
        }
        guard start < entries.count else {
            errorText = "There are no more entries to play"
            return false
        }
        guard let next = entries[start...].first(where: { isAvailable($0.source) }) else {
            errorText = "No remaining entry has an available episode"
            return false
        }
        let success = play(next.source)
        if success {
            lastPlayedID = next.id
            statusText = "Playing \(next.title)"
        }
        return success
    }

    @Published public private(set) var lastPlayedID: UUID?

    public func togglePlayback() {
        guard let player else { return }
        _ = player.togglePlayPause()
        objectWillChange.send()
    }

    @discardableResult
    public func exportSelected(to url: URL, filteredOnly: Bool = false) -> Bool {
        guard let timeline = selected else {
            errorText = "Select a timeline to export"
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
            errorText = "Choose another file to avoid overwriting audio or saved timeline data"
            return false
        }
        do {
            let applied = filteredOnly ? filter : PodcastTimelineFilter()
            let content = ext == "csv" ? timeline.csv(filter: applied) : timeline.markdown(filter: applied)
            try Data(content.utf8).write(to: url, options: .atomic)
            statusText = "Exported timeline"
            if !loadFailed { errorText = nil }
            return true
        } catch {
            errorText = "Could not export timeline: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
