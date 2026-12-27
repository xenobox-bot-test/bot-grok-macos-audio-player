import Combine
import Foundation
import AudioPlayerCore
#if canImport(AVFoundation)
import AVFoundation
#endif

public enum PodcastGlossaryExportFormat: String, CaseIterable, Identifiable {
    case markdown
    case csv
    case backup

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .markdown: return "Markdown"
        case .csv: return "CSV"
        case .backup: return "JSON Backup"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .csv: return "csv"
        case .backup: return "json"
        }
    }
}

@MainActor
public final class PodcastGlossaryModel: ObservableObject {
    @Published public private(set) var saved = PodcastGlossaryState()
    @Published public var filter = PodcastGlossaryFilter()
    @Published public var draft: PodcastGlossaryEntry?
    @Published public var draftShows = ""
    @Published public private(set) var selectedID: UUID?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastGlossaryState] = []

    private var store: StudyFileStore<PodcastGlossaryState>?
    private weak var player: PlayerViewModel?
    #if canImport(AVFoundation)
    private var synthesizer: AVSpeechSynthesizer?
    #endif

    public init() {}

    private var now: Date { player?.currentDate() ?? Date() }
    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var currentTrack: AudioTrack? { player?.currentTrack }
    public var visibleEntries: [PodcastGlossaryEntry] { saved.filtered(filter) }
    public var selected: PodcastGlossaryEntry? { saved.entries.first { $0.id == selectedID } }

    public func attach(_ store: StudyFileStore<PodcastGlossaryState>) {
        self.store = store
        undoStack = []
        draft = nil
        selectedID = nil
        reload()
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? PodcastGlossaryState()
            loadFailed = false
            errorText = nil
            undoStack = []
            if !saved.entries.contains(where: { $0.id == selectedID }) {
                selectedID = saved.entries.first?.id
            }
        } catch {
            loadFailed = true
            errorText = "Could not read the saved glossary: \(error.localizedDescription)"
        }
    }

    public func open(player: PlayerViewModel) {
        self.player = player
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastGlossaryState
            do {
                value = try store.load() ?? PodcastGlossaryState()
            } catch is DecodingError {
                value = PodcastGlossaryState()
            } catch is PodcastGlossaryError {
                value = PodcastGlossaryState()
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            undoStack = []
            selectedID = value.entries.first?.id
            statusText = "Glossary recovered. Any unreadable data was preserved in a backup"
            return true
        } catch {
            errorText = "Could not recover the glossary: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func change(_ message: String, _ body: (inout PodcastGlossaryState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved glossary before making changes"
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
            if !saved.entries.contains(where: { $0.id == selectedID }) {
                selectedID = saved.entries.first?.id
            }
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func select(_ id: UUID?) {
        selectedID = id
    }

    public func beginNew() {
        let date = now
        var entry = PodcastGlossaryEntry(createdAt: date)
        if let track = player?.currentTrack {
            entry.shows = [PodcastGlossaryText.show(for: track)]
            if let source = try? PodcastGlossarySource(track: track, timestamp: player?.currentTime ?? 0) {
                entry.sources = [source]
            }
        }
        draft = entry
        draftShows = entry.shows.joined(separator: ", ")
        if !loadFailed { errorText = nil }
    }

    public func beginEditing(_ id: UUID) {
        guard let entry = saved.entries.first(where: { $0.id == id }) else {
            errorText = "The glossary entry no longer exists"
            return
        }
        draft = entry
        draftShows = entry.shows.joined(separator: ", ")
        if !loadFailed { errorText = nil }
    }

    public func cancelDraft() {
        draft = nil
        draftShows = ""
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard var entry = draft else {
            errorText = "Create or edit a glossary entry first"
            return false
        }
        entry.shows = PodcastGlossaryText.tags(draftShows)
        let value = entry
        let date = now
        let success = change("Saved glossary entry") { state in
            try state.upsert(value, now: date)
        }
        if success {
            selectedID = value.id
            draft = nil
            draftShows = ""
        }
        return success
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        let success = change("Deleted glossary entry") { try $0.remove(id) }
        if success && draft?.id == id { cancelDraft() }
        return success
    }

    @discardableResult
    public func toggleFavorite(_ id: UUID) -> Bool {
        let date = now
        return change("Updated favorite") { state in
            guard let index = state.entries.firstIndex(where: { $0.id == id }) else {
                throw PodcastGlossaryError.invalid("The glossary entry no longer exists")
            }
            state.entries[index].favorite.toggle()
            state.entries[index].updatedAt = date
        }
    }

    @discardableResult
    public func addReference(to id: UUID, trackID: UUID?, timeText: String?) -> Bool {
        guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
            errorText = "Choose an episode that is still in the library"
            return false
        }
        do {
            let time: TimeInterval
            if let timeText {
                time = try PodcastGlossaryText.parseTimestamp(timeText)
            } else {
                guard player?.currentTrack?.id == trackID else {
                    errorText = "This episode is not currently playing"
                    return false
                }
                time = player?.currentTime ?? 0
            }
            let source = try PodcastGlossarySource(track: track, timestamp: time)
            if draft?.id == id {
                guard var value = draft else { return false }
                if value.sources.contains(where: { $0.trackID == trackID && abs($0.timestamp - time) < 1 }) {
                    errorText = "This moment is already linked to the glossary entry"
                    return false
                }
                guard value.sources.count < 200 else {
                    errorText = "A glossary entry can contain up to 200 episode references"
                    return false
                }
                value.sources.append(source)
                draft = value
                errorText = nil
                return true
            }
            let date = now
            return change("Added episode reference") { try $0.addSource(source, to: id, now: date) }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func removeReference(_ sourceID: UUID, from id: UUID) -> Bool {
        if var value = draft, value.id == id {
            guard value.sources.contains(where: { $0.id == sourceID }) else {
                errorText = "The episode reference no longer exists"
                return false
            }
            value.sources.removeAll { $0.id == sourceID }
            draft = value
            return true
        }
        let date = now
        return change("Removed episode reference") { try $0.removeSource(sourceID, from: id, now: date) }
    }

    @discardableResult
    public func merge(_ sourceID: UUID, into targetID: UUID) -> Bool {
        let date = now
        let success = change("Merged glossary entries") { try $0.merge(sourceID, into: targetID, now: date) }
        if success { selectedID = targetID }
        return success
    }

    @discardableResult
    public func undo() -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved glossary before making changes"
            return false
        }
        guard let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            saved = previous
            undoStack.removeLast()
            draft = nil
            draftShows = ""
            if !saved.entries.contains(where: { $0.id == selectedID }) {
                selectedID = saved.entries.first?.id
            }
            errorText = nil
            statusText = "Undid the last glossary change"
            return true
        } catch {
            errorText = "Could not undo the glossary change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ source: PodcastGlossarySource) -> Bool {
        tracks.contains { $0.id == source.trackID }
    }

    @discardableResult
    public func play(_ source: PodcastGlossarySource) -> Bool {
        guard let player, let track = tracks.first(where: { $0.id == source.trackID }) else {
            errorText = "This episode is no longer in the library"
            return false
        }
        guard source.timestamp.isFinite, source.timestamp >= 0,
              track.duration == 0 || source.timestamp <= track.duration else {
            errorText = "The saved timestamp is no longer valid for this episode"
            return false
        }
        stopSpeaking()
        guard player.playFromLibrary(trackID: track.id), player.seek(to: source.timestamp) else {
            errorText = "Could not play this episode reference"
            return false
        }
        if !loadFailed { errorText = nil }
        return true
    }

    @discardableResult
    public func speak(_ entry: PodcastGlossaryEntry) -> Bool {
        let text = PodcastGlossaryText.clean(entry.term)
        guard !text.isEmpty else {
            errorText = "Enter a term before listening to its pronunciation"
            return false
        }
        #if canImport(AVFoundation)
        guard let voice = AVSpeechSynthesisVoice(language: entry.language) else {
            errorText = "No speech voice is available for \(entry.language)"
            return false
        }
        stopSpeaking()
        let speech = synthesizer ?? AVSpeechSynthesizer()
        synthesizer = speech
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
        speech.speak(utterance)
        if !loadFailed { errorText = nil }
        return true
        #else
        errorText = "Speech playback is not available on this system"
        return false
        #endif
    }

    public func stopSpeaking() {
        #if canImport(AVFoundation)
        synthesizer?.stopSpeaking(at: .immediate)
        #endif
    }

    @discardableResult
    public func importBackup(from url: URL) -> Bool {
        guard url.isFileURL else {
            errorText = "Choose a local glossary backup"
            return false
        }
        var result: PodcastGlossaryImportResult?
        let success = change("Imported glossary backup") { state in
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 20_000_000 else {
                throw PodcastGlossaryError.invalid("The glossary backup is larger than 20 MB")
            }
            let data = try Data(contentsOf: url)
            result = try state.importBackup(data)
        }
        if success, let result {
            statusText = "Imported \(result.added) entries and skipped \(result.skipped) existing entries"
        }
        return success
    }

    @discardableResult
    public func export(to url: URL, format: PodcastGlossaryExportFormat) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved glossary before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == format.fileExtension else {
            errorText = "Save the glossary as a .\(format.fileExtension) file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() }
        if let store {
            protected.append(store.fileURL.standardizedFileURL.resolvingSymlinksInPath())
            protected.append(store.backupURL.standardizedFileURL.resolvingSymlinksInPath())
        }
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved glossary data"
            return false
        }
        do {
            let data: Data
            switch format {
            case .markdown:
                data = Data(PodcastGlossaryState.markdown(visibleEntries).utf8)
            case .csv:
                data = Data(PodcastGlossaryState.csv(visibleEntries).utf8)
            case .backup:
                data = try saved.backup()
            }
            try data.write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported glossary"
            return true
        } catch {
            errorText = "Could not export the glossary: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
