import Combine
import Foundation
import AudioPlayerCore

public enum DictationReviewFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case due
    case upcoming
    case mastered
    case suspended

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Cards"
        case .due: return "Due"
        case .upcoming: return "Upcoming"
        case .mastered: return "Mastered"
        case .suspended: return "Suspended"
        }
    }
}

@MainActor
public final class DictationReviewModel: ObservableObject {
    @Published public private(set) var saved = DictationReviewState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var isListening = false
    @Published public var answer = ""
    @Published public var filter: DictationReviewFilter = .all
    @Published public var search = ""
    @Published public var onlyCurrentEpisode = false

    private var store: StudyFileStore<DictationReviewState>?
    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private var listeningTrackID: UUID?
    private var listeningEnd: TimeInterval = 0

    public init() {}

    public var now: Date {
        player?.currentDate() ?? Date()
    }

    public var dueCount: Int {
        saved.dueCards(at: now).count
    }

    public var visibleCards: [DictationReviewCard] {
        let date = now
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return saved.cards.filter { card in
            if onlyCurrentEpisode, let player, card.trackID != player.currentTrack?.id {
                return false
            }
            if !query.isEmpty {
                let haystack = [card.target, card.context, card.episodeTitle, card.note].joined(separator: "\n")
                if haystack.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) == nil {
                    return false
                }
            }
            switch filter {
            case .all: return true
            case .due: return card.isDue(at: date)
            case .upcoming: return !card.suspended && card.dueAt > date
            case .mastered: return !card.suspended && card.isMastered
            case .suspended: return card.suspended
            }
        }.sorted {
            if $0.dueAt != $1.dueAt { return $0.dueAt < $1.dueAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    public func attach(_ store: StudyFileStore<DictationReviewState>) {
        stopListening()
        self.store = store
        do {
            saved = try store.load() ?? DictationReviewState()
            loadFailed = false
            errorText = nil
        } catch {
            saved = DictationReviewState()
            loadFailed = true
            errorText = "Could not read saved mistake reviews: \(error.localizedDescription)"
        }
        answer = saved.session?.draft ?? ""
        statusText = nil
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let loaded: DictationReviewState
            do {
                loaded = try store.load() ?? DictationReviewState()
            } catch is DecodingError {
                loaded = DictationReviewState()
                try store.save(loaded)
            } catch is DictationReviewError {
                loaded = DictationReviewState()
                try store.save(loaded)
            }
            saved = loaded
            loadFailed = false
            errorText = nil
            answer = saved.session?.draft ?? ""
            statusText = "Mistake review is available again"
            return true
        } catch {
            errorText = "Could not recover mistake reviews: \(error.localizedDescription)"
            return false
        }
    }

    private func commit(_ next: DictationReviewState) throws {
        guard !loadFailed else {
            throw DictationReviewError.invalid("Recover the saved mistake reviews before making changes")
        }
        try next.validate()
        try store?.save(next)
        saved = next
    }

    @discardableResult
    private func change(_ body: (inout DictationReviewState) throws -> Void) -> Bool {
        do {
            var next = saved
            try body(&next)
            if next != saved {
                try commit(next)
            } else if loadFailed {
                throw DictationReviewError.invalid("Recover the saved mistake reviews before making changes")
            }
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func open(player: PlayerViewModel) {
        if self.player !== player {
            stopListening()
            self.player = player
        }
        if loadFailed { return }
        if saved.settings.collectAutomatically {
            _ = synchronize(silent: true)
        }
    }

    @discardableResult
    public func receive(_ attempt: DictationReviewAttempt, preferences: DictationPreferences) -> Bool {
        guard saved.settings.collectAutomatically || loadFailed else { return true }
        let previousID = saved.currentCard?.id
        let previousAnswer = answer
        let success = change { state in
            _ = try state.collect(attempt, preferences: preferences)
        }
        if success {
            if previousID == saved.currentCard?.id {
                answer = previousAnswer
            } else {
                restoreAnswerIfChanged(from: previousID)
            }
        }
        return success
    }

    @discardableResult
    public func synchronize(silent: Bool = false) -> Bool {
        guard let player else {
            errorText = "Open the player before collecting dictation mistakes"
            return false
        }
        let practice = player.dictationPractice
        guard !practice.loadFailed else {
            errorText = "Recover saved dictation practice before collecting mistakes"
            return false
        }
        var added = 0
        var unavailable = 0
        let tracks = player.portableToolTracks
        let preferences = practice.saved.preferences
        let success = change { state in
            for episode in practice.saved.episodes {
                let pending = episode.progress.filter {
                    ($0.attempts > 0 || $0.revealed) && !Self.wasProcessed($0, trackID: episode.trackID, state: state)
                }
                guard !pending.isEmpty else { continue }
                guard let track = tracks.first(where: { $0.id == episode.trackID }) else {
                    unavailable += pending.count
                    continue
                }
                let document: TranscriptDocument
                if player.currentTrack?.id == track.id {
                    document = player.currentTrackTranscript
                } else {
                    document = TranscriptSidecarLoader.load(beside: track.url)
                }
                let lines = DictationPractice.lines(from: document.cues)
                for progress in pending {
                    guard let line = lines.first(where: { $0.id == progress.lineID }) else {
                        unavailable += 1
                        continue
                    }
                    if progress.attempts == 0 && !progress.revealed { continue }
                    if !progress.revealed && progress.lastAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        continue
                    }
                    let attempt = Self.attempt(episode: episode, progress: progress, line: line)
                    do {
                        added += try state.collect(attempt, preferences: preferences)
                    } catch is DictationPracticeError {
                        unavailable += 1
                    }
                }
            }
        }
        if success {
            if !silent || added > 0 {
                statusText = "Collected \(added) new review cards"
            }
            if unavailable > 0 && !silent {
                statusText = "Collected \(added) new review cards. \(unavailable) saved lines could not be read because their episode or transcript is unavailable"
            }
        }
        return success
    }

    private static func attempt(episode: DictationEpisodeProgress, progress: DictationProgress, line: DictationLine) -> DictationReviewAttempt {
        DictationReviewAttempt(
            trackID: episode.trackID,
            episodeTitle: episode.title,
            lineID: line.id,
            startTime: line.startTime,
            endTime: line.endTime,
            text: line.text,
            answer: progress.lastAnswer,
            revealed: progress.lastActionWasReveal ?? progress.revealed,
            attemptNumber: progress.attempts,
            date: progress.updatedAt
        )
    }

    private static func wasProcessed(_ progress: DictationProgress, trackID: UUID, state: DictationReviewState) -> Bool {
        let key = "\(trackID.uuidString)|\(progress.attempts)|\(progress.lastActionWasReveal ?? progress.revealed)|\(progress.updatedAt.timeIntervalSinceReferenceDate)|\(progress.lineID)"
        return state.processedSources.contains(key)
    }

    private func restoreAnswerIfChanged(from previousID: UUID?) {
        if previousID != saved.currentCard?.id {
            stopListening()
        }
        answer = saved.session?.draft ?? ""
    }

    @discardableResult
    private func sessionChange(_ body: (inout DictationReviewState) throws -> Void) -> Bool {
        let success = change(body)
        if success {
            answer = saved.session?.draft ?? ""
        }
        return success
    }

    @discardableResult
    public func startSession() -> Bool {
        var trackID: UUID?
        if onlyCurrentEpisode {
            guard let current = player?.currentTrack else {
                errorText = "Choose an episode or review cards from all episodes"
                return false
            }
            trackID = current.id
        }
        let date = now
        let success = sessionChange { state in
            try state.startSession(now: date, trackID: trackID)
        }
        if success { statusText = nil }
        return success
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard !loadFailed else { return false }
        guard let session = saved.session, session.currentCardID != nil, session.feedback == nil else { return true }
        let draft = String(answer.prefix(2_000))
        guard draft != session.draft else { return true }
        return change { state in
            state.session?.draft = draft
        }
    }

    @discardableResult
    public func showHint() -> Bool {
        guard let session = saved.session, session.currentCardID != nil, session.feedback == nil else { return false }
        let draft = String(answer.prefix(2_000))
        return change { state in
            state.session?.draft = draft
            state.session?.usedHint = true
        }
    }

    @discardableResult
    public func checkAnswer(reveal: Bool = false) -> Bool {
        let value = answer
        let success = sessionChange { state in
            try state.checkAnswer(value, reveal: reveal)
        }
        if success { stopListening() }
        return success
    }

    @discardableResult
    public func grade(_ grade: DictationReviewGrade) -> Bool {
        let date = now
        let success = sessionChange { state in
            try state.grade(grade, now: date)
        }
        if success {
            stopListening()
            statusText = saved.session?.isFinished == true ? "Review session finished" : nil
        }
        return success
    }

    @discardableResult
    public func undoLastReview() -> Bool {
        let success = sessionChange { state in
            try state.undoLastReview()
        }
        if success {
            stopListening()
            statusText = "Undid the last review"
        }
        return success
    }

    @discardableResult
    public func endSession() -> Bool {
        let success = sessionChange { state in
            state.session = nil
            state.undo = nil
        }
        if success {
            stopListening()
            statusText = nil
        }
        return success
    }

    @discardableResult
    public func skipCurrent() -> Bool {
        guard let session = saved.session, let id = session.currentCardID else { return false }
        guard session.cardIDs.count - session.index > 1 else {
            errorText = "This is the last card in the session. Answer it or end the session"
            return false
        }
        let success = sessionChange { state in
            guard var value = state.session else { return }
            value.cardIDs.remove(at: value.index)
            value.cardIDs.append(id)
            value.draft = ""
            value.feedback = nil
            value.usedHint = false
            state.session = value
            state.undo = nil
        }
        if success { stopListening() }
        return success
    }

    @discardableResult
    public func addManual(target: String, context: String, attachToCurrentEpisode: Bool) -> Bool {
        let track = attachToCurrentEpisode ? player?.currentTrack : nil
        if attachToCurrentEpisode && track == nil {
            errorText = "Choose an episode before linking this card"
            return false
        }
        let title = track.flatMap { player?.displayTitle(for: $0) } ?? "Manual Cards"
        let date = now
        let success = change { state in
            _ = try state.addManual(target: target, context: context, trackID: track?.id, episodeTitle: title, now: date)
        }
        if success { statusText = "Added review card" }
        return success
    }

    @discardableResult
    public func remove(_ id: UUID) -> Bool {
        let previous = saved.currentCard?.id
        let preserve = answer
        let success = change { try $0.removeCard(id) }
        if success {
            if previous == saved.currentCard?.id {
                answer = preserve
            } else {
                restoreAnswerIfChanged(from: previous)
            }
        }
        return success
    }

    @discardableResult
    public func setSuspended(_ id: UUID, _ suspended: Bool) -> Bool {
        let previous = saved.currentCard?.id
        let preserve = answer
        let success = change { try $0.setSuspended(id, suspended: suspended) }
        if success {
            if previous == saved.currentCard?.id {
                answer = preserve
            } else {
                restoreAnswerIfChanged(from: previous)
            }
        }
        return success
    }

    @discardableResult
    public func postpone(_ id: UUID, days: Int = 1) -> Bool {
        let previous = saved.currentCard?.id
        let preserve = answer
        let date = now
        let success = change { try $0.postpone(id, days: days, now: date) }
        if success {
            if previous == saved.currentCard?.id {
                answer = preserve
            } else {
                restoreAnswerIfChanged(from: previous)
            }
        }
        return success
    }

    @discardableResult
    public func updateNote(_ id: UUID, note: String) -> Bool {
        change { try $0.updateNote(id, note: note) }
    }

    @discardableResult
    public func updateSettings(_ settings: DictationReviewSettings) -> Bool {
        change { $0.settings = settings }
    }

    @discardableResult
    public func play(_ card: DictationReviewCard, startMonitoring: Bool = true) -> Bool {
        stopListening()
        guard let player, let trackID = card.trackID,
              let track = player.portableToolTracks.first(where: { $0.id == trackID }) else {
            errorText = "The audio for this card is no longer in the library or queue"
            return false
        }
        guard card.endTime > card.startTime else {
            errorText = "This card is not linked to an audio segment"
            return false
        }
        if player.currentTrack?.id != trackID {
            if !player.controller.queue.contains(where: { $0.id == trackID }) {
                _ = player.controller.enqueue(track)
            }
            guard player.selectQueueTrack(id: trackID) else {
                errorText = "Could not open the episode for this card"
                return false
            }
        }
        let offset = player.currentTranscriptTimingOffset
        let start = TranscriptTimingOffset.playbackTime(forCueTime: card.startTime, offset: offset)
        let end = TranscriptTimingOffset.playbackTime(forCueTime: card.endTime, offset: offset)
        let duration = player.duration
        guard start.isFinite, end.isFinite, end > start, duration <= 0 || start < duration,
              player.seek(to: start) else {
            errorText = "Could not play this review segment"
            return false
        }
        if !player.isPlaying {
            _ = player.togglePlayPause()
        }
        guard player.isPlaying else {
            errorText = "Could not play this review segment"
            return false
        }
        listeningTrackID = trackID
        listeningEnd = duration > 0 ? min(end, duration) : end
        isListening = true
        if !loadFailed { errorText = nil }
        if startMonitoring {
            monitor = Task { [weak self] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: 80_000_000)
                    } catch {
                        return
                    }
                    guard let self, !Task.isCancelled else { return }
                    self.checkPlayback()
                    if !self.isListening { return }
                }
            }
        }
        return true
    }

    public func checkPlayback() {
        guard isListening else { return }
        guard let player, player.currentTrack?.id == listeningTrackID, player.isPlaying else {
            clearMonitoring()
            return
        }
        if player.currentTime >= listeningEnd {
            stopListening()
        }
    }

    public func stopListening() {
        if isListening, let player, player.currentTrack?.id == listeningTrackID, player.isPlaying {
            _ = player.controller.pause()
            player.refresh()
        }
        clearMonitoring()
    }

    private func clearMonitoring() {
        monitor?.cancel()
        monitor = nil
        isListening = false
        listeningTrackID = nil
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        guard !saved.cards.isEmpty else {
            errorText = "Collect review cards before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
            errorText = "Save the review collection as a Markdown file"
            return false
        }
        do {
            try Data(saved.markdown().utf8).write(to: url, options: .atomic)
            if !loadFailed { errorText = nil }
            statusText = "Exported review collection"
            return true
        } catch {
            errorText = "Could not export review collection: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func close() -> Bool {
        stopListening()
        if loadFailed { return true }
        return saveDraft()
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
