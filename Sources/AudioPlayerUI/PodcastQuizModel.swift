import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class PodcastQuizModel: ObservableObject {
    @Published public private(set) var saved = PodcastQuizState()
    @Published public var selectedID: UUID?
    @Published public var draft: PodcastQuizQuestion?
    @Published public var resultID: UUID?
    @Published public var shuffle = true
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var undoStack: [PodcastQuizState] = []
    private var store: StudyFileStore<PodcastQuizState>?
    private weak var player: PlayerViewModel?

    public init() {}

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var currentTrack: AudioTrack? { player?.currentTrack }
    public var isPlaying: Bool { player?.isPlaying ?? false }
    private var now: Date { player?.currentDate() ?? Date() }

    public var selected: PodcastQuiz? {
        saved.quizzes.first { $0.id == selectedID }
    }

    public var result: PodcastQuizSession? {
        saved.history.first { $0.id == resultID }
    }

    public var canEdit: Bool {
        !loadFailed && saved.active == nil && draft == nil
    }

    public func attach(_ store: StudyFileStore<PodcastQuizState>) {
        self.store = store
        draft = nil
        resultID = nil
        reload()
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        objectWillChange.send()
    }

    public func reload() {
        guard let store else { return }
        do {
            saved = try store.load() ?? PodcastQuizState()
            loadFailed = false
            errorText = nil
            draft = nil
            undoStack = []
            if let active = saved.active { selectedID = active.quizID }
            repairSelection()
        } catch {
            loadFailed = true
            errorText = "Could not read the saved quizzes: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let value: PodcastQuizState
            do {
                value = try store.load() ?? PodcastQuizState()
            } catch is DecodingError {
                value = PodcastQuizState()
            } catch is PodcastQuizError {
                value = PodcastQuizState()
            } catch is PodcastGlossaryError {
                value = PodcastQuizState()
            }
            try store.save(value)
            saved = value
            loadFailed = false
            errorText = nil
            undoStack = []
            repairSelection()
            statusText = "Quizzes recovered"
            return true
        } catch {
            errorText = "Could not recover the quizzes: \(error.localizedDescription)"
            return false
        }
    }

    private func repairSelection() {
        if !saved.quizzes.contains(where: { $0.id == selectedID }) {
            selectedID = saved.quizzes.first?.id
        }
        if let resultID, !saved.history.contains(where: { $0.id == resultID }) {
            self.resultID = nil
        }
    }

    @discardableResult
    private func change(_ message: String?, undoable: Bool = true, savingDraft: Bool = false, _ body: (inout PodcastQuizState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved quizzes before making changes"
            return false
        }
        guard draft == nil || savingDraft else {
            errorText = "Save or cancel the question you are editing first"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            if next != saved {
                try store?.save(next)
                if undoable {
                    undoStack.append(saved)
                    if undoStack.count > 30 { undoStack.removeFirst() }
                } else {
                    undoStack = []
                }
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

    public func uniqueTitle(_ proposed: String) -> String {
        var base = PodcastGlossaryText.clean(proposed)
        if base.isEmpty { base = "Podcast Quiz" }
        base = String(base.prefix(110))
        let existing = Set(saved.quizzes.map { PodcastGlossaryText.key($0.title) })
        if !existing.contains(PodcastGlossaryText.key(base)) { return base }
        var number = 2
        while existing.contains(PodcastGlossaryText.key("\(base) \(number)")) { number += 1 }
        return "\(base) \(number)"
    }

    @discardableResult
    public func create(title: String) -> Bool {
        var created: UUID?
        let date = now
        let success = change("Created quiz") { state in
            created = try state.create(title: title, now: date)
        }
        if success {
            selectedID = created
            resultID = nil
        }
        return success
    }

    public func transcriptCues(for trackID: UUID) -> [TranscriptCue] {
        guard let player, let track = tracks.first(where: { $0.id == trackID }) else { return [] }
        if let cached = player.transcriptsByTrackID[trackID] { return cached.cues }
        return TranscriptSidecarLoader.load(beside: track.url).cues
    }

    @discardableResult
    public func generate(trackID: UUID?, limit: Int) -> Bool {
        guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
            errorText = "Choose an episode to create a quiz"
            return false
        }
        var created: UUID?
        let date = now
        let cues = transcriptCues(for: trackID)
        let title = uniqueTitle("\(track.title) Quiz")
        let success = change("Created quiz from transcript") { state in
            let questions = try PodcastQuizGenerator.generate(from: cues, track: track, limit: limit)
            created = try state.create(title: title, questions: questions, now: date)
        }
        if success {
            selectedID = created
            resultID = nil
        }
        return success
    }

    @discardableResult
    public func rename(title: String) -> Bool {
        guard let id = selectedID else { return false }
        return change("Renamed quiz") { try $0.rename(id, title: title) }
    }

    @discardableResult
    public func deleteSelected() -> Bool {
        guard let id = selectedID else { return false }
        return change("Deleted quiz") { try $0.delete(id) }
    }

    public func select(_ id: UUID) {
        guard canEdit else { return }
        selectedID = id
        resultID = nil
        errorText = nil
    }

    @discardableResult
    public func beginQuestion(trackID: UUID?, timeText: String? = nil) -> Bool {
        guard canEdit, selected != nil else {
            errorText = "Create or select a quiz before adding a question"
            return false
        }
        do {
            guard let trackID, let track = tracks.first(where: { $0.id == trackID }) else {
                throw PodcastQuizError.invalid("Choose an episode that is still in the library")
            }
            let time: TimeInterval
            if let timeText {
                time = try PodcastGlossaryText.parseTimestamp(timeText)
            } else {
                guard let player, player.currentTrack?.id == trackID else {
                    throw PodcastQuizError.invalid("This episode is not the current episode")
                }
                time = player.currentTime
            }
            let source = try PodcastGlossarySource(track: track, timestamp: time)
            draft = PodcastQuizQuestion(source: source)
            resultID = nil
            errorText = nil
            statusText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func editQuestion(_ id: UUID) {
        guard canEdit, let question = selected?.questions.first(where: { $0.id == id }) else { return }
        draft = question
        resultID = nil
        errorText = nil
    }

    @discardableResult
    public func updateDraftSource(trackID: UUID, timeText: String) -> Bool {
        guard var value = draft else { return false }
        do {
            let time = try PodcastGlossaryText.parseTimestamp(timeText)
            if value.source.trackID == trackID && value.source.timestamp == time {
                return true
            }
            guard let track = tracks.first(where: { $0.id == trackID }) else {
                throw PodcastQuizError.invalid("Choose an episode that is still in the library")
            }
            value.source = try PodcastGlossarySource(id: value.source.id, trackID: track.id, episodeTitle: track.title, show: PodcastGlossaryText.show(for: track), timestamp: time)
            _ = try PodcastGlossarySource(track: track, timestamp: time)
            draft = value
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func useCurrentMoment() -> Bool {
        guard var value = draft, let player, let track = player.currentTrack else {
            errorText = "Choose an episode first"
            return false
        }
        do {
            value.source = try PodcastGlossarySource(track: track, timestamp: player.currentTime)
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
        guard let value = draft, let id = selectedID else { return false }
        let success = change("Saved question", savingDraft: true) { try $0.saveQuestion(value, in: id) }
        if success { draft = nil }
        return success
    }

    public func cancelDraft() {
        draft = nil
        if !loadFailed { errorText = nil }
    }

    @discardableResult
    public func deleteQuestion(_ id: UUID) -> Bool {
        guard let quizID = selectedID else { return false }
        return change("Deleted question") { try $0.deleteQuestion(id, from: quizID) }
    }

    @discardableResult
    public func start(retry: UUID? = nil) -> Bool {
        guard let id = selectedID else { return false }
        let date = now
        let shouldShuffle = shuffle
        let success = change(nil, undoable: false) { try $0.start(id, shuffle: shouldShuffle, retry: retry, now: date) }
        if success {
            resultID = nil
            if let player, player.isPlaying {
                _ = player.togglePlayPause()
            }
        }
        return success
    }

    @discardableResult
    public func answer(_ choice: Int) -> Bool {
        change(nil, undoable: false) { try $0.answer(choice) }
    }

    @discardableResult
    public func advance() -> Bool {
        let date = now
        let sessionID = saved.active?.id
        let success = change(nil, undoable: false) { try $0.advance(now: date) }
        if success && saved.active == nil {
            resultID = sessionID
        }
        return success
    }

    @discardableResult
    public func abandon() -> Bool {
        guard saved.active != nil else { return false }
        return change("Abandoned quiz attempt", undoable: false) { $0.active = nil }
    }

    public func showResult(_ id: UUID?) {
        guard canEdit else { return }
        resultID = id
    }

    @discardableResult
    public func clearHistory() -> Bool {
        guard let id = selectedID else { return false }
        return change("Cleared quiz history") { $0.history.removeAll { $0.quizID == id } }
    }

    public func canRetry(_ session: PodcastQuizSession) -> Bool {
        guard let quiz = saved.quizzes.first(where: { $0.id == session.quizID }) else { return false }
        let missed = Set(session.incorrectQuestions.map { $0.id })
        return quiz.questions.contains { missed.contains($0.id) }
    }

    @discardableResult
    public func undo() -> Bool {
        guard canEdit, let previous = undoStack.last else { return false }
        do {
            try store?.save(previous)
            saved = previous
            undoStack.removeLast()
            repairSelection()
            errorText = nil
            statusText = "Undid the last quiz change"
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

    public func togglePlayback() {
        guard let player else { return }
        _ = player.togglePlayPause()
        objectWillChange.send()
    }

    @discardableResult
    public func exportResult(_ session: PodcastQuizSession, to url: URL) -> Bool {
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
        guard !protected.contains(destination) else {
            errorText = "Choose another file to avoid overwriting audio or saved quiz data"
            return false
        }
        do {
            try Data(session.markdown().utf8).write(to: url, options: .atomic)
            statusText = "Exported quiz result"
            if !loadFailed { errorText = nil }
            return true
        } catch {
            errorText = "Could not export quiz result: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
