import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class PodcastRecommendationsModel: ObservableObject {
    @Published public private(set) var saved = PodcastRecommendationState()
    @Published public var contactDraft: PodcastRecommendationContact?
    @Published public var interestText = ""
    @Published public var draft: PodcastRecommendation?
    @Published public var draftTime = "0:00"
    @Published public var query = ""
    @Published public var contactFilter: UUID?
    @Published public var directionFilter: PodcastRecommendationDirection?
    @Published public var filter: PodcastRecommendationFilter = .all
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastRecommendationState] = []

    private var store: StudyFileStore<PodcastRecommendationState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var now: Date { player?.currentDate() ?? Date() }
    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }

    public var visible: [PodcastRecommendation] {
        saved.filtered(query: query, contactID: contactFilter, direction: directionFilter, filter: filter, now: now)
    }

    public var dueCount: Int {
        let date = now
        return saved.recommendations.filter { $0.isDue(at: date) }.count
    }

    public var suggestions: [PodcastRecommendationSuggestion] {
        guard let contactFilter else { return [] }
        return saved.suggestions(for: contactFilter, tracks: tracks)
    }

    public func attach(_ store: StudyFileStore<PodcastRecommendationState>) {
        self.store = store
        contactDraft = nil
        draft = nil
        reload()
    }

    public func open(player: PlayerViewModel) {
        self.player = player
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? PodcastRecommendationState()
            loadFailed = false
            errorText = nil
            undoStack = []
            repairFilter()
        } catch {
            loadFailed = true
            errorText = "Could not read saved recommendations: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastRecommendationState
            do {
                value = try store.load() ?? PodcastRecommendationState()
            } catch is DecodingError {
                value = PodcastRecommendationState()
            } catch is PodcastRecommendationError {
                value = PodcastRecommendationState()
            } catch is PodcastGlossaryError {
                value = PodcastRecommendationState()
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            undoStack = []
            repairFilter()
            statusText = "Recommendations recovered"
            return true
        } catch {
            errorText = "Could not recover recommendations: \(error.localizedDescription)"
            return false
        }
    }

    private func repairFilter() {
        if let contactFilter, saved.contact(contactFilter) == nil {
            self.contactFilter = nil
        }
    }

    @discardableResult
    private func change(_ message: String, _ body: (inout PodcastRecommendationState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved recommendations before making changes"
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
            repairFilter()
            errorText = nil
            statusText = message
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func beginContact(_ id: UUID? = nil) {
        if let id {
            guard let contact = saved.contact(id) else {
                errorText = "This person no longer exists"
                return
            }
            contactDraft = contact
        } else {
            contactDraft = PodcastRecommendationContact()
        }
        interestText = contactDraft?.interests.joined(separator: ", ") ?? ""
    }

    @discardableResult
    public func saveContact() -> Bool {
        guard var contact = contactDraft else {
            errorText = "Add or edit a person first"
            return false
        }
        contact.interests = PodcastGlossaryText.tags(interestText)
        let value = contact
        let success = change("Saved person") { try $0.saveContact(value) }
        if success {
            contactDraft = nil
            interestText = ""
            if draft == nil && contactFilter == nil {
                contactFilter = value.id
            }
        }
        return success
    }

    @discardableResult
    public func deleteContact(_ id: UUID) -> Bool {
        change("Deleted person and their recommendations") { try $0.removeContact(id) }
    }

    @discardableResult
    public func beginRecommendation(trackID: UUID? = nil, contactID: UUID? = nil) -> Bool {
        guard let person = contactID ?? contactFilter ?? saved.contacts.first?.id,
              saved.contact(person) != nil else {
            errorText = "Add a person before creating a recommendation"
            return false
        }
        let selectedTrack: AudioTrack?
        if let trackID {
            selectedTrack = tracks.first { $0.id == trackID }
        } else {
            selectedTrack = player?.currentTrack ?? tracks.first
        }
        guard let track = selectedTrack else {
            errorText = "Add an episode to the library before creating a recommendation"
            return false
        }
        do {
            let source = try PodcastGlossarySource(track: track, timestamp: 0)
            draft = PodcastRecommendation(contactID: person, source: source, createdAt: now)
            draftTime = "0:00"
            if !loadFailed { errorText = nil }
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func beginEditing(_ id: UUID) {
        guard let item = saved.recommendations.first(where: { $0.id == id }) else {
            errorText = "This recommendation no longer exists"
            return
        }
        draft = item
        draftTime = editableTime(item.source.timestamp)
    }

    public func chooseTrack(_ id: UUID) {
        guard var value = draft else { return }
        guard let track = tracks.first(where: { $0.id == id }) else {
            errorText = "This episode is no longer in the library"
            return
        }
        do {
            value.source = try PodcastGlossarySource(track: track, timestamp: 0)
            draft = value
            draftTime = "0:00"
        } catch {
            errorText = error.localizedDescription
        }
    }

    public func useCurrentMoment() {
        guard let value = draft, let player, player.currentTrack?.id == value.source.trackID else {
            errorText = "Play the recommended episode to use the current moment"
            return
        }
        draftTime = editableTime(player.currentTime)
    }

    private func editableTime(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0, time <= 1_000_000 else { return "0" }
        return String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), floor(time * 1_000) / 1_000)
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard var value = draft else {
            errorText = "Create or edit a recommendation first"
            return false
        }
        do {
            let time = try PodcastGlossaryText.parseTimestamp(draftTime)
            if let track = tracks.first(where: { $0.id == value.source.trackID }) {
                let source = try PodcastGlossarySource(track: track, timestamp: time)
                value.source = PodcastGlossarySource(id: value.source.id, trackID: source.trackID, episodeTitle: source.episodeTitle, show: source.show, timestamp: time)
            } else {
                value.source.timestamp = time
            }
            if let existing = saved.recommendations.first(where: { $0.id == value.id }) {
                value.status = existing.status
                value.rating = existing.rating
                value.feedback = existing.feedback
                value.exchangedAt = existing.exchangedAt
                value.discussedAt = existing.discussedAt
            }
            let final = value
            let success = change("Saved recommendation") { try $0.save(final) }
            if success { draft = nil }
            return success
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func markExchanged(_ id: UUID, followUpDays: Int = 3) -> Bool {
        let date = now
        return change("Marked as exchanged") { try $0.markExchanged(id, now: date, followUpDays: followUpDays) }
    }

    @discardableResult
    public func recordFeedback(_ id: UUID, rating: Int, feedback: String) -> Bool {
        let date = now
        return change("Saved feedback") { try $0.recordFeedback(id, rating: rating, feedback: feedback, now: date) }
    }

    @discardableResult
    public func snooze(_ id: UUID, days: Int = 1) -> Bool {
        let date = now
        return change("Postponed follow-up") { try $0.snooze(id, days: days, now: date) }
    }

    @discardableResult
    public func decline(_ id: UUID, reason: String = "") -> Bool {
        change("Marked recommendation as declined") { try $0.decline(id, reason: reason) }
    }

    @discardableResult
    public func reopen(_ id: UUID) -> Bool {
        change("Moved recommendation back to planned") { try $0.reopen(id) }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        change("Deleted recommendation") { try $0.remove(id) }
    }

    @discardableResult
    public func undo() -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved recommendations before making changes"
            return false
        }
        guard let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            saved = previous
            undoStack.removeLast()
            draft = nil
            contactDraft = nil
            repairFilter()
            errorText = nil
            statusText = "Undid the last recommendation change"
            return true
        } catch {
            errorText = "Could not undo the change: \(error.localizedDescription)"
            return false
        }
    }

    public func isAvailable(_ item: PodcastRecommendation) -> Bool {
        tracks.contains { $0.id == item.source.trackID }
    }

    @discardableResult
    public func play(_ item: PodcastRecommendation) -> Bool {
        guard let player, let track = tracks.first(where: { $0.id == item.source.trackID }) else {
            errorText = "This episode is no longer in the library"
            return false
        }
        guard track.duration == 0 || item.source.timestamp <= track.duration else {
            errorText = "The saved timestamp is beyond the end of this episode"
            return false
        }
        guard player.playFromLibrary(trackID: track.id), player.seek(to: item.source.timestamp) else {
            errorText = "Could not play this recommendation"
            return false
        }
        if !loadFailed { errorText = nil }
        return true
    }

    @discardableResult
    public func export(to url: URL, backup: Bool = false) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved recommendations before exporting"
            return false
        }
        let expected = backup ? "json" : "md"
        guard url.isFileURL, url.pathExtension.lowercased() == expected else {
            errorText = "Save this export as a .\(expected) file"
            return false
        }
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        var protected = tracks.map { $0.url.standardizedFileURL.resolvingSymlinksInPath() }
        if let store {
            protected += [store.fileURL, store.backupURL].map { $0.standardizedFileURL.resolvingSymlinksInPath() }
        }
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved recommendations"
            return false
        }
        do {
            let data: Data
            if backup {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try saved.validate()
                data = try encoder.encode(saved)
            } else {
                data = Data(saved.report(visible).utf8)
            }
            try data.write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported recommendations"
            return true
        } catch {
            errorText = "Could not export recommendations: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func restoreBackup(from url: URL) -> Bool {
        guard url.isFileURL else {
            errorText = "Choose a local recommendations backup"
            return false
        }
        return change("Restored recommendations backup") { state in
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 20_000_000 else {
                throw PodcastRecommendationError.invalid("The backup is larger than 20 MB")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= 20_000_000 else {
                throw PodcastRecommendationError.invalid("The backup is larger than 20 MB")
            }
            let incoming = try JSONDecoder().decode(PodcastRecommendationState.self, from: data)
            try incoming.validate()
            state = incoming
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
