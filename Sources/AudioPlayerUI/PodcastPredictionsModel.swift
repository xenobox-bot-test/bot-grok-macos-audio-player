import Combine
import Foundation
import AudioPlayerCore

public enum PodcastPredictionsExportFormat: String, CaseIterable, Identifiable {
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
public final class PodcastPredictionsModel: ObservableObject {
    @Published public private(set) var saved = PodcastPredictionState()
    @Published public var filter = PodcastPredictionFilter()
    @Published public var draft: PodcastPrediction?
    @Published public private(set) var selectedID: UUID?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastPredictionState] = []
    private var store: StudyFileStore<PodcastPredictionState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var now: Date { player?.currentDate() ?? Date() }
    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var visible: [PodcastPrediction] { saved.filtered(filter, now: now) }
    public var selected: PodcastPrediction? { saved.items.first { $0.id == selectedID } }

    public func attach(_ store: StudyFileStore<PodcastPredictionState>) {
        self.store = store
        draft = nil
        selectedID = nil
        reload()
    }

    public func open(player: PlayerViewModel) {
        self.player = player
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? PodcastPredictionState()
            loadFailed = false
            errorText = nil
            undoStack = []

            repairSelection()
        } catch {
            loadFailed = true
            errorText = "Could not read the saved predictions: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastPredictionState
            do {
                value = try store.load() ?? PodcastPredictionState()
            } catch is DecodingError {
                value = PodcastPredictionState()
            } catch is PodcastPredictionError {
                value = PodcastPredictionState()
            } catch is PodcastGlossaryError {
                value = PodcastPredictionState()
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            undoStack = []

            repairSelection()
            statusText = "Predictions recovered"
            return true
        } catch {
            errorText = "Could not recover the predictions: \(error.localizedDescription)"
            return false
        }
    }

    private func repairSelection() {
        if !saved.items.contains(where: { $0.id == selectedID }) {
            selectedID = saved.items.first?.id
        }
    }

    @discardableResult
    public func change(_ message: String, savingDraft: Bool = false, _ body: (inout PodcastPredictionState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved predictions before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel the prediction you are editing first"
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

    public func select(_ id: UUID?) {
        guard draft == nil else { return }
        selectedID = id

    }

    @discardableResult
    public func beginNew(trackID: UUID?, timeText: String?) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved predictions before making changes"
            return false
        }
        guard draft == nil else {
            errorText = "Save or cancel the prediction you are editing first"
            return false
        }
        do {
            let source = try makeSource(trackID: trackID, timeText: timeText)
            draft = PodcastPrediction(deadline: now.addingTimeInterval(30 * 86_400), sources: [source], createdAt: now)

            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func makeSource(trackID: UUID?, timeText: String?) throws -> PodcastGlossarySource {
        guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
            throw PodcastPredictionError.invalid("Choose an episode that is still in the library")
        }
        let time: TimeInterval
        if let timeText {
            time = try PodcastGlossaryText.parseTimestamp(timeText)
        } else {
            guard let player, player.currentTrack?.id == trackID else {
                throw PodcastPredictionError.invalid("This episode is not the current episode")
            }
            time = player.currentTime
        }
        return try PodcastGlossarySource(track: track, timestamp: time)
    }

    public func beginEditing(_ id: UUID) {
        guard !loadFailed, draft == nil else { return }
        guard let item = saved.items.first(where: { $0.id == id }) else {
            errorText = "This prediction no longer exists"
            return
        }
        draft = item

        errorText = nil
    }

    public func cancelDraft() {
        draft = nil
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard let value = draft else {
            errorText = "Create or edit a prediction first"
            return false
        }
        let date = now
        let success = change("Saved prediction", savingDraft: true) { try $0.save(value, now: date) }
        if success {
            selectedID = value.id
            draft = nil
        }
        return success
    }

    @discardableResult
    public func addReference(trackID: UUID?, timeText: String?) -> Bool {
        guard var value = draft else {
            errorText = "Edit a prediction before adding an episode reference"
            return false
        }
        do {
            let source = try makeSource(trackID: trackID, timeText: timeText)
            guard !value.sources.contains(where: { $0.trackID == source.trackID && abs($0.timestamp - source.timestamp) < 2 }) else {
                throw PodcastPredictionError.invalid("This episode moment is already linked")
            }
            guard value.sources.count < 100 else {
                throw PodcastPredictionError.invalid("A prediction can have up to 100 episode references")
            }
            value.sources.append(source)
            draft = value
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func removeReference(_ id: UUID) -> Bool {
        guard let value = draft else { return false }
        guard value.sources.count > 1 else {
            errorText = "Keep at least one episode reference"
            return false
        }
        draft?.sources.removeAll { $0.id == id }
        return true
    }

    @discardableResult
    public func resolve(_ id: UUID, outcome: PodcastPredictionOutcome, resolution: String) -> Bool {
        let date = now
        return change("Recorded prediction outcome") {
            try $0.resolve(id, outcome: outcome, resolution: resolution, now: date)
        }
    }

    @discardableResult
    public func snooze(_ id: UUID, days: Int) -> Bool {
        let date = now
        return change("Snoozed prediction review") { try $0.snooze(id, days: days, now: date) }
    }

    @discardableResult
    public func renameSpeaker(_ speaker: String, to replacement: String) -> Bool {
        let date = now
        let success = change("Renamed speaker") {
            _ = try $0.renameSpeaker(speaker, to: replacement, now: date)
        }
        if success {
            if let current = filter.speaker, PodcastGlossaryText.key(current) == PodcastGlossaryText.key(speaker) {
                filter.speaker = PodcastGlossaryText.clean(replacement)
            }
        }
        return success
    }

    @discardableResult
    public func archiveResolved() -> Bool {
        let date = now
        var count = 0
        let success = change("Archived resolved predictions") {
            count = try $0.archiveResolved(now: date)
        }
        if success {
            statusText = "Archived \(count) resolved predictions"
        }
        return success
    }

    @discardableResult
    public func undo() -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved predictions before making changes"
            return false
        }
        guard draft == nil else {
            errorText = "Save or cancel the prediction you are editing first"
            return false
        }
        guard let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            saved = previous
            undoStack.removeLast()

            repairSelection()
            errorText = nil
            statusText = "Undid the last predictions change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ trackID: UUID) -> Bool {
        tracks.contains { $0.id == trackID }
    }

    @discardableResult
    public func play(_ source: PodcastGlossarySource) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved predictions before continuing"
            return false
        }
        guard let player, let track = tracks.first(where: { $0.id == source.trackID }) else {
            errorText = "This episode is no longer in the library"
            return false
        }
        guard track.duration == 0 || source.timestamp <= track.duration else {
            errorText = "The saved timestamp is beyond the end of this episode"
            return false
        }
        guard player.playFromLibrary(trackID: track.id), player.seek(to: source.timestamp) else {
            errorText = "Could not play this episode"
            return false
        }
        errorText = nil
        return true
    }

    @discardableResult
    public func export(to url: URL, format: PodcastPredictionsExportFormat) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved predictions before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == format.fileExtension else {
            errorText = "Save this export as a .\(format.fileExtension) file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() }
        if let store {
            protected += [store.fileURL, store.backupURL].map { $0.standardizedFileURL.resolvingSymlinksInPath() }
        }
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved predictions data"
            return false
        }
        do {
            let data: Data
            switch format {
            case .markdown:
                data = Data(PodcastPredictionState.markdown(visible).utf8)
            case .csv:
                data = Data(PodcastPredictionState.csv(visible).utf8)
            case .backup:
                try saved.validate()
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                data = try encoder.encode(saved)
            }
            try data.write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported predictions data"
            return true
        } catch {
            errorText = "Could not export predictions data: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func restoreBackup(from url: URL) -> Bool {
        guard url.isFileURL else {
            errorText = "Choose a local predictions backup"
            return false
        }
        let success = change("Restored predictions backup") { state in
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 20_000_000 else {
                throw PodcastPredictionError.invalid("The backup is larger than 20 MB")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= 20_000_000 else {
                throw PodcastPredictionError.invalid("The backup is larger than 20 MB")
            }
            let incoming = try JSONDecoder().decode(PodcastPredictionState.self, from: data)
            try incoming.validate()
            state = incoming
        }
        return success
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
