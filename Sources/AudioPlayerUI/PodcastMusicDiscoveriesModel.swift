import Combine
import Foundation
import AudioPlayerCore

public enum PodcastMusicExportFormat: String, CaseIterable, Identifiable {
    case markdown
    case csv
    case playlist
    case backup

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .markdown: return "Markdown"
        case .csv: return "CSV"
        case .playlist: return "Local Music Playlist"
        case .backup: return "JSON Backup"
        }
    }
    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .csv: return "csv"
        case .playlist: return "m3u8"
        case .backup: return "json"
        }
    }
}

@MainActor
public final class PodcastMusicDiscoveriesModel: ObservableObject {
    @Published public private(set) var saved = PodcastMusicState()
    @Published public var filter = PodcastMusicFilter()
    @Published public var draft: PodcastMusicDiscovery?
    @Published public private(set) var selectedID: UUID?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastMusicState] = []

    private var store: StudyFileStore<PodcastMusicState>?
    private weak var player: PlayerViewModel?

    public init() {}

    private var now: Date { player?.currentDate() ?? Date() }
    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var visible: [PodcastMusicDiscovery] { saved.filtered(filter) }
    public var selected: PodcastMusicDiscovery? { saved.discoveries.first { $0.id == selectedID } }
    public var unidentifiedCount: Int { saved.discoveries.filter { $0.status == .unidentified }.count }

    public func attach(_ store: StudyFileStore<PodcastMusicState>) {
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
            saved = try store.load() ?? PodcastMusicState()
            loadFailed = false
            errorText = nil
            undoStack = []
            repairSelection()
        } catch {
            loadFailed = true
            errorText = "Could not read saved music discoveries: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastMusicState
            do {
                value = try store.load() ?? PodcastMusicState()
            } catch is DecodingError {
                value = PodcastMusicState()
            } catch is PodcastMusicError {
                value = PodcastMusicState()
            } catch is PodcastGlossaryError {
                value = PodcastMusicState()
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            undoStack = []
            repairSelection()
            statusText = "Music discoveries recovered"
            return true
        } catch {
            errorText = "Could not recover music discoveries: \(error.localizedDescription)"
            return false
        }
    }

    private func repairSelection() {
        if !saved.discoveries.contains(where: { $0.id == selectedID }) {
            selectedID = saved.discoveries.first?.id
        }
    }

    @discardableResult
    private func change(_ message: String, _ body: (inout PodcastMusicState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved music discoveries before making changes"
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
        selectedID = id
    }

    @discardableResult
    public func captureCurrent(notes: String = "") -> Bool {
        guard let player, let track = player.currentTrack else {
            errorText = "Choose an episode before capturing music"
            return false
        }
        var captured: UUID?
        let date = now
        let time = player.currentTime
        let success = change("Captured music at the current moment") { state in
            let source = try PodcastGlossarySource(track: track, timestamp: time)
            captured = try state.capture(source, notes: notes, now: date)
        }
        if success { selectedID = captured }
        return success
    }

    @discardableResult
    public func beginNew(trackID: UUID?, timeText: String) -> Bool {
        guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
            errorText = "Choose an episode for this music discovery"
            return false
        }
        do {
            let time = try PodcastGlossaryText.parseTimestamp(timeText)
            let source = try PodcastGlossarySource(track: track, timestamp: time)
            draft = PodcastMusicDiscovery(occurrences: [source], createdAt: now)
            if !loadFailed { errorText = nil }
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func beginEditing(_ id: UUID) {
        guard let item = saved.discoveries.first(where: { $0.id == id }) else {
            errorText = "This music discovery no longer exists"
            return
        }
        draft = item
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard var value = draft else {
            errorText = "Create or edit a music discovery first"
            return false
        }
        if value.status == .unidentified && !PodcastGlossaryText.clean(value.title).isEmpty {
            value.status = .identified
        }
        if let localID = value.localTrackID {
            let previous = saved.discoveries.first(where: { $0.id == value.id })?.localTrackID
            if localID != previous && !tracks.contains(where: { $0.id == localID }) {
                errorText = "The linked music track is no longer in the library"
                return false
            }
        }
        let final = value
        let date = now
        let success = change("Saved music discovery") { try $0.save(final, now: date) }
        if success {
            selectedID = final.id
            draft = nil
        }
        return success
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
                guard let player, player.currentTrack?.id == trackID else {
                    throw PodcastMusicError.invalid("This episode is not currently playing")
                }
                time = player.currentTime
            }
            let source = try PodcastGlossarySource(track: track, timestamp: time)
            if var value = draft, value.id == id {
                var temporary = PodcastMusicState()
                temporary.discoveries = [value]
                try temporary.addOccurrence(source, to: id, now: now)
                guard let updated = temporary.discoveries.first else {
                    throw PodcastMusicError.invalid("Could not add this episode reference")
                }
                value = updated
                draft = value
                if !loadFailed { errorText = nil }
                return true
            }
            let date = now
            return change("Added episode reference") { try $0.addOccurrence(source, to: id, now: date) }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func removeReference(_ reference: UUID, from id: UUID) -> Bool {
        do {
            if let value = draft, value.id == id {
                var temporary = PodcastMusicState()
                temporary.discoveries = [value]
                try temporary.removeOccurrence(reference, from: id, now: now)
                draft = temporary.discoveries.first
                if !loadFailed { errorText = nil }
                return true
            }
        } catch {
            errorText = error.localizedDescription
            return false
        }
        let date = now
        return change("Removed episode reference") { try $0.removeOccurrence(reference, from: id, now: date) }
    }

    @discardableResult
    public func merge(_ source: UUID, into target: UUID) -> Bool {
        let date = now
        let success = change("Merged music discoveries") { try $0.merge(source, into: target, now: date) }
        if success { selectedID = target }
        return success
    }

    @discardableResult
    public func setStatus(_ status: PodcastMusicStatus, for id: UUID) -> Bool {
        let date = now
        return change("Updated music discovery status") { try $0.setStatus(status, for: id, now: date) }
    }

    @discardableResult
    public func toggleFavorite(_ id: UUID) -> Bool {
        let date = now
        return change("Updated favorite") { try $0.toggleFavorite(id, now: date) }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        change("Deleted music discovery") { try $0.remove(id) }
    }

    @discardableResult
    public func linkLocalTrack(_ trackID: UUID?, to id: UUID) -> Bool {
        let date = now
        let available = tracks
        return change(trackID == nil ? "Unlinked local music" : "Linked local music") { state in
            guard let index = state.discoveries.firstIndex(where: { $0.id == id }) else {
                throw PodcastMusicError.invalid("This music discovery no longer exists")
            }
            if let trackID, !available.contains(where: { $0.id == trackID }) {
                throw PodcastMusicError.invalid("The music track is no longer in the library")
            }
            state.discoveries[index].localTrackID = trackID
            state.discoveries[index].updatedAt = date
        }
    }

    @discardableResult
    public func undo() -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved music discoveries before making changes"
            return false
        }
        guard let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            saved = previous
            undoStack.removeLast()
            draft = nil
            repairSelection()
            errorText = nil
            statusText = "Undid the last music discovery change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ trackID: UUID?) -> Bool {
        guard let trackID else { return false }
        return tracks.contains { $0.id == trackID }
    }

    @discardableResult
    public func play(_ source: PodcastGlossarySource) -> Bool {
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
        if !loadFailed { errorText = nil }
        return true
    }

    @discardableResult
    public func playLocal(_ discovery: PodcastMusicDiscovery) -> Bool {
        guard let player, let id = discovery.localTrackID, isAvailable(id) else {
            errorText = "Link a local music track before playing this song"
            return false
        }
        guard player.playFromLibrary(trackID: id), player.seek(to: 0) else {
            errorText = "Could not play the linked music track"
            return false
        }
        if !loadFailed { errorText = nil }
        return true
    }

    @discardableResult
    public func export(to url: URL, format: PodcastMusicExportFormat) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved music discoveries before exporting"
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
            errorText = "Choose another file to avoid overwriting audio or saved music discoveries"
            return false
        }
        do {
            let data: Data
            var message = "Exported music discoveries"
            switch format {
            case .markdown:
                data = Data(PodcastMusicState.markdown(visible).utf8)
            case .csv:
                data = Data(PodcastMusicState.csv(visible).utf8)
            case .playlist:
                let playlist = PodcastMusicState.playlist(visible, tracks: tracks)
                guard playlist.included > 0 else {
                    throw PodcastMusicError.invalid("Link at least one visible discovery to local music before exporting a playlist")
                }
                data = Data(playlist.content.utf8)
                message = "Exported \(playlist.included) songs and skipped \(playlist.skipped) unlinked discoveries"
            case .backup:
                try saved.validate()
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                data = try encoder.encode(saved)
            }
            try data.write(to: url, options: .atomic)
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = "Could not export music discoveries: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func restoreBackup(from url: URL) -> Bool {
        guard url.isFileURL else {
            errorText = "Choose a local music discoveries backup"
            return false
        }
        return change("Restored music discoveries backup") { state in
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 20_000_000 else {
                throw PodcastMusicError.invalid("The backup is larger than 20 MB")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= 20_000_000 else {
                throw PodcastMusicError.invalid("The backup is larger than 20 MB")
            }
            let incoming = try JSONDecoder().decode(PodcastMusicState.self, from: data)
            try incoming.validate()
            state = incoming
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
