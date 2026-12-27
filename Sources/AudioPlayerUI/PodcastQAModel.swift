import Combine
import Foundation
import AudioPlayerCore

public struct PodcastQADraft: Identifiable, Equatable {
    public var id: UUID { entry.id }
    public var entry: PodcastQAEntry
    public var tagsText: String

    public init(_ entry: PodcastQAEntry) {
        self.entry = entry
        self.tagsText = entry.tags.joined(separator: ", ")
    }
}

@MainActor
public final class PodcastQAModel: ObservableObject {
    public let storage = SpeakerToolStorage<PodcastQAState>()
    public let playback = SpeakerSequencePlayer()
    @Published public var filter = PodcastQAFilter()
    @Published public var draft: PodcastQADraft?
    @Published public private(set) var awaitingAnswer = false

    private weak var player: PlayerViewModel?
    private var subscriptions = Set<AnyCancellable>()
    private var pauseIndices = Set<Int>()

    public init() {
        storage.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        playback.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &subscriptions)
        playback.onSegmentEnd = { [weak self] _ in
            guard let self else { return false }
            guard self.storage.saved.pauseBetweenQuestionAndAnswer,
                  self.pauseIndices.contains(self.playback.index),
                  self.playback.index + 1 < self.playback.queue.count else { return false }
            self.playback.hold()
            self.awaitingAnswer = true
            return true
        }
        playback.onChange = { [weak self] in self?.awaitingAnswer = false }
        playback.onFinished = { [weak self] in self?.awaitingAnswer = false }
        playback.onInterrupted = { [weak self] in self?.awaitingAnswer = false }
        playback.onStopped = { [weak self] in self?.awaitingAnswer = false }
    }

    public var tracks: [AudioTrack] { player?.portableToolTracks ?? [] }
    public var map: SpeakerMapState { player?.speakerMap.saved ?? SpeakerMapState() }
    public var sourceFailed: Bool { player?.speakerMap.loadFailed ?? false }
    public var canEdit: Bool { !storage.loadFailed && draft == nil }

    public var entries: [PodcastQAEntry] {
        let visible = storage.saved.entries.filter { storage.saved.matches($0, filter: filter, tracks: tracks) }
        return visible.filter { $0.pinned } + visible.filter { !$0.pinned }
    }

    public var suggestions: [PodcastQAEntry] {
        guard !sourceFailed else { return [] }
        let aliases = player?.speakerSearch.storage.saved ?? SpeakerSearchState()
        return storage.saved.suggestions(map: map, tracks: tracks, aliases: aliases)
            .filter { storage.saved.matches($0, filter: filter, tracks: tracks) }
    }

    public func attach(_ store: StudyFileStore<PodcastQAState>) {
        playback.stop()
        storage.attach(store)
        filter = storage.saved.filter
        draft = nil
        awaitingAnswer = false
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        objectWillChange.send()
    }

    public func close() {
        playback.stop()
        awaitingAnswer = false
        draft = nil
        if !storage.loadFailed {
            let value = filter
            storage.change(nil, recordUndo: false) { $0.filter = value }
        }
    }

    public func episodeTurns(_ trackID: UUID?) -> [SpeakerTurn] {
        guard let trackID else { return [] }
        return map.turns(for: trackID)
    }

    public func title(for trackID: UUID) -> String {
        tracks.first(where: { $0.id == trackID })?.title ?? "Missing episode"
    }

    @discardableResult
    public func saveSuggestion(_ entry: PodcastQAEntry) -> Bool {
        guard canEdit, !sourceFailed else { return false }
        return storage.change("Saved question") { state in
            guard !state.entries.contains(where: { $0.id == entry.id || $0.question.id == entry.question.id }) else {
                throw SpeakerMapError.invalid("This question is already in the notebook")
            }
            guard !entry.sourceChanged(in: self.map) else {
                throw SpeakerMapError.invalid("The speaker map changed. Review the updated question before saving")
            }
            try state.put(entry)
        }
    }

    @discardableResult
    public func saveAllSuggestions() -> Bool {
        guard canEdit, !sourceFailed else { return false }
        let values = suggestions
        guard !values.isEmpty else {
            storage.errorText = "There are no new questions to save"
            return false
        }
        return storage.change("Saved \(values.count) questions") { state in
            for value in values { try state.put(value) }
        }
    }

    @discardableResult
    public func dismissSuggestion(_ entry: PodcastQAEntry) -> Bool {
        guard canEdit else { return false }
        return storage.change("Hid this question suggestion") { state in
            if !state.dismissed.contains(entry.question.id) {
                state.dismissed.append(entry.question.id)
            }
        }
    }

    @discardableResult
    public func restoreSuggestions() -> Bool {
        guard canEdit else { return false }
        return storage.change("Restored hidden question suggestions") { $0.dismissed = [] }
    }

    @discardableResult
    public func beginManual(questionID: UUID) -> Bool {
        guard canEdit, !sourceFailed else { return false }
        guard let question = map.turns.first(where: { $0.id == questionID }) else {
            storage.errorText = "Choose a speaker turn for the question"
            return false
        }
        if let existing = storage.saved.entries.first(where: { $0.question.id == questionID }) {
            return edit(existing.id)
        }
        let text = PodcastQAState.questionSentences(question.text) ?? question.text
        draft = PodcastQADraft(PodcastQAEntry(question: question, answers: [], questionText: text))
        storage.dismissError()
        return true
    }

    @discardableResult
    public func edit(_ id: UUID) -> Bool {
        guard canEdit else { return false }
        guard let entry = storage.saved.entries.first(where: { $0.id == id }) else {
            storage.errorText = "This question no longer exists"
            return false
        }
        draft = PodcastQADraft(entry)
        storage.dismissError()
        return true
    }

    public func toggleDraftAnswer(_ turn: SpeakerTurn) {
        guard var value = draft else { return }
        if value.entry.answers.contains(where: { $0.id == turn.id }) {
            value.entry.answers.removeAll { $0.id == turn.id }
        } else {
            guard turn.trackID == value.entry.question.trackID, turn.start >= value.entry.question.end else {
                storage.errorText = "Choose an answer after the question in the same episode"
                return
            }
            value.entry.answers.append(turn)
            value.entry.answers.sort { $0.start < $1.start }
        }
        if value.entry.answers.isEmpty {
            if value.entry.status == .answered { value.entry.status = .unanswered }
        } else if value.entry.status == .unanswered {
            value.entry.status = .answered
        }
        draft = value
        storage.dismissError()
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard let value = draft, !storage.loadFailed else { return false }
        var entry = value.entry
        entry.tags = value.tagsText.components(separatedBy: ",")
        let success = storage.change("Saved question") { try $0.put(entry) }
        if success {
            draft = nil
            playback.stop()
        }
        return success
    }

    public func cancelDraft() {
        draft = nil
        storage.dismissError()
    }

    @discardableResult
    public func update(_ id: UUID, status: PodcastQAStatus) -> Bool {
        guard canEdit else { return false }
        return storage.change("Updated question status") { state in
            guard var entry = state.entries.first(where: { $0.id == id }) else {
                throw SpeakerMapError.invalid("This question no longer exists")
            }
            entry.status = status
            try state.put(entry)
        }
    }

    @discardableResult
    public func togglePin(_ id: UUID) -> Bool {
        guard canEdit else { return false }
        return storage.change("Updated pinned questions") { state in
            guard let index = state.entries.firstIndex(where: { $0.id == id }) else {
                throw SpeakerMapError.invalid("This question no longer exists")
            }
            state.entries[index].pinned.toggle()
        }
    }

    @discardableResult
    public func delete(_ id: UUID) -> Bool {
        guard canEdit else { return false }
        let success = storage.change("Deleted question") { state in
            guard state.entries.contains(where: { $0.id == id }) else {
                throw SpeakerMapError.invalid("This question no longer exists")
            }
            state.entries.removeAll { $0.id == id }
        }
        if success { playback.stop() }
        return success
    }

    @discardableResult
    public func refresh(_ id: UUID) -> Bool {
        guard canEdit, !sourceFailed else { return false }
        let current = map
        let success = storage.change("Updated question from Speaker Map") { try $0.refresh(id, map: current) }
        if success { playback.stop() }
        return success
    }

    @discardableResult
    public func setPauseBetween(_ enabled: Bool) -> Bool {
        guard canEdit else { return false }
        let success = storage.change(nil) { $0.pauseBetweenQuestionAndAnswer = enabled }
        if success && !enabled && awaitingAnswer {
            continueToAnswer()
        }
        return success
    }

    public func continueToAnswer() {
        guard awaitingAnswer else { return }
        awaitingAnswer = false
        playback.next()
    }

    @discardableResult
    public func play(_ values: [PodcastQAEntry], answersOnly: Bool = false) -> Bool {
        guard let player else { return false }
        var queue: [SpeakerTurn] = []
        var pauses = Set<Int>()
        for entry in values {
            if answersOnly {
                queue.append(contentsOf: entry.answers)
            } else {
                queue.append(entry.question)
                if !entry.answers.isEmpty {
                    pauses.insert(queue.count - 1)
                }
                queue.append(contentsOf: entry.answers)
            }
        }
        guard !queue.isEmpty else {
            storage.errorText = answersOnly ? "There are no recorded answers to play" : "There are no questions to play"
            return false
        }
        playback.stop()
        player.speakerMap.stopPlayback()
        pauseIndices = pauses
        awaitingAnswer = false
        storage.dismissError()
        return playback.start(queue, player: player)
    }

    @discardableResult
    public func undo() -> Bool {
        guard canEdit else { return false }
        playback.stop()
        return storage.undo { previous, current in
            previous.filter = current.filter
        }
    }

    @discardableResult
    public func recover() -> Bool {
        playback.stop()
        let success = storage.recover()
        if success {
            draft = nil
            filter = storage.saved.filter
        }
        return success
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        guard let player else { return false }
        return storage.export(PodcastQAState.markdown(entries, tracks: tracks), to: url, tracks: tracks, speakerMap: player.speakerMap)
    }
}
