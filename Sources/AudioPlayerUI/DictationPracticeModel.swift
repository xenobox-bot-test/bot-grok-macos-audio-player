import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class DictationPracticeModel: ObservableObject {
    @Published public private(set) var saved = DictationPracticeSavedState()
    @Published public private(set) var trackID: UUID?
    @Published public private(set) var episodeTitle = ""
    @Published public private(set) var lines: [DictationLine] = []
    @Published public private(set) var selectedLineID: String?
    @Published public var answer = ""
    @Published public var filter: DictationFilter = .all
    @Published public private(set) var result: DictationResult?
    @Published public private(set) var hintText: String?
    @Published public private(set) var revealedText: String?
    @Published public private(set) var isListening = false
    @Published public private(set) var loadFailed = false
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    private var store: MiniPlayerJSONFileStore<DictationPracticeSavedState>?
    private weak var player: PlayerViewModel?
    private var monitor: Task<Void, Never>?
    private var playbackEnd: TimeInterval = 0

    public init() {}

    public var episode: DictationEpisodeProgress? {
        guard let trackID else { return nil }
        return saved.episodes.first { $0.trackID == trackID }
    }

    public var selectedLine: DictationLine? {
        lines.first { $0.id == selectedLineID }
    }

    public var visibleLines: [DictationLine] {
        DictationPractice.filtered(lines, episode: episode, filter: filter)
    }

    public var summary: DictationSummary {
        DictationPractice.summary(lines: lines, episode: episode)
    }

    public var isAnswerLocked: Bool {
        result != nil || revealedText != nil
    }

    public func attach(_ store: MiniPlayerJSONFileStore<DictationPracticeSavedState>) {
        stopListening()
        self.store = store
        do {
            saved = try store.load() ?? DictationPracticeSavedState()
            loadFailed = false
            errorText = nil
        } catch {
            saved = DictationPracticeSavedState()
            loadFailed = true
            errorText = "Could not read saved dictation practice: \(error.localizedDescription)"
        }
        trackID = nil
        lines = []
        selectedLineID = nil
        clearAttempt()
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            if let loaded = try? store.load() {
                saved = loaded
            } else {
                let empty = DictationPracticeSavedState()
                try store.save(empty)
                saved = empty
            }
            loadFailed = false
            errorText = nil
            statusText = "Dictation practice is available again"
            if let player {
                trackID = nil
                open(player: player)
            }
            return true
        } catch {
            errorText = "Could not recover dictation practice: \(error.localizedDescription)"
            return false
        }
    }

    private func commit(_ next: DictationPracticeSavedState) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved dictation practice before making changes"
            return false
        }
        do {
            try store?.save(next)
        } catch {
            errorText = "Could not save dictation practice: \(error.localizedDescription)"
            return false
        }
        saved = next
        errorText = nil
        return true
    }

    private func currentEpisode() -> DictationEpisodeProgress? {
        guard let trackID else { return nil }
        var value = saved.episode(for: trackID) ?? DictationEpisodeProgress(trackID: trackID, title: episodeTitle)
        value.title = episodeTitle
        return value
    }

    private func stateWithDraft() -> DictationPracticeSavedState {
        var next = saved
        guard var value = currentEpisode() else { return next }
        value.selectedLineID = selectedLineID
        if let selectedLineID {
            if isAnswerLocked || answer.isEmpty {
                value.drafts.removeValue(forKey: selectedLineID)
            } else {
                value.drafts[selectedLineID] = String(answer.prefix(2_000))
            }
        }
        next.setEpisode(value)
        return next
    }

    @discardableResult
    public func saveDraft() -> Bool {
        guard trackID != nil else { return true }
        guard !loadFailed else { return false }
        let next = stateWithDraft()
        if next == saved { return true }
        return commit(next)
    }

    public func open(player: PlayerViewModel, reload: Bool = false) {
        if self.player !== player {
            stopListening()
            self.player = player
        }
        guard let track = player.currentTrack else {
            if trackID != nil {
                _ = saveDraft()
            }
            stopListening()
            trackID = nil
            episodeTitle = ""
            lines = []
            selectedLineID = nil
            clearAttempt()
            if !loadFailed { errorText = nil }
            return
        }
        if trackID == track.id && !reload { return }

        stopListening()
        if trackID != nil && !loadFailed {
            guard saveDraft() else { return }
        }

        let previousLine = trackID == track.id ? selectedLineID : nil
        let document = reload ? player.reloadTranscriptForCurrentTrack() : player.currentTrackTranscript
        trackID = track.id
        episodeTitle = player.displayTitle(for: track)
        lines = DictationPractice.lines(from: document.cues)
        let preferred = previousLine ?? saved.episode(for: track.id)?.selectedLineID
        if let preferred, lines.contains(where: { $0.id == preferred }) {
            selectedLineID = preferred
        } else {
            let currentEpisode = saved.episode(for: track.id)
            selectedLineID = lines.first(where: { currentEpisode?.progress(for: $0.id)?.passed != true })?.id ?? lines.first?.id
        }
        restoreLineState()
        if !loadFailed {
            errorText = lines.isEmpty ? DictationPracticeError.noTranscript.localizedDescription : nil
        }
        statusText = nil
    }

    private func clearAttempt() {
        answer = ""
        result = nil
        hintText = nil
        revealedText = nil
    }

    private func restoreLineState() {
        clearAttempt()
        guard let selectedLineID else { return }
        answer = episode?.drafts[selectedLineID] ?? ""
    }

    @discardableResult
    public func selectLine(_ id: String) -> Bool {
        guard lines.contains(where: { $0.id == id }) else {
            errorText = DictationPracticeError.lineUnavailable.localizedDescription
            return false
        }
        guard id != selectedLineID else { return true }
        guard !loadFailed else {
            errorText = "Recover the saved dictation practice before making changes"
            return false
        }
        var next = stateWithDraft()
        guard var value = trackID.flatMap({ next.episode(for: $0) }) else { return false }
        value.selectedLineID = id
        next.setEpisode(value)
        guard commit(next) else { return false }
        stopListening()
        selectedLineID = id
        restoreLineState()
        statusText = nil
        return true
    }

    public func move(by offset: Int) {
        let visible = visibleLines
        guard !visible.isEmpty else { return }
        if let selectedLineID, let index = visible.firstIndex(where: { $0.id == selectedLineID }) {
            let target = index + offset
            if visible.indices.contains(target) {
                _ = selectLine(visible[target].id)
            }
        } else if let first = visible.first {
            _ = selectLine(first.id)
        }
    }

    @discardableResult
    public func playSelectedLine(startMonitoring: Bool = true) -> Bool {
        guard let player, let trackID, let line = selectedLine else {
            errorText = DictationPracticeError.noEpisode.localizedDescription
            return false
        }
        guard player.currentTrack?.id == trackID else {
            stopListening()
            errorText = "The current episode changed. Open dictation practice for that episode"
            return false
        }
        stopListening()
        let offset = player.currentTranscriptTimingOffset
        let start = TranscriptTimingOffset.playbackTime(forCueTime: line.startTime, offset: offset)
        let end = TranscriptTimingOffset.playbackTime(forCueTime: line.endTime, offset: offset)
        let duration = player.duration
        guard start.isFinite, end.isFinite, end > start, duration <= 0 || start < duration else {
            errorText = DictationPracticeError.playbackFailed.localizedDescription
            return false
        }
        guard player.seek(to: start) else {
            errorText = DictationPracticeError.playbackFailed.localizedDescription
            return false
        }
        if !player.isPlaying {
            _ = player.togglePlayPause()
        }
        guard player.isPlaying else {
            errorText = DictationPracticeError.playbackFailed.localizedDescription
            return false
        }
        playbackEnd = duration > 0 ? min(end, duration) : end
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
        guard let player, player.currentTrack?.id == trackID else {
            finishMonitoring()
            return
        }
        if !player.isPlaying {
            finishMonitoring()
            return
        }
        if player.currentTime >= playbackEnd {
            stopListening()
        }
    }

    public func stopListening() {
        if isListening, let player, player.currentTrack?.id == trackID, player.isPlaying {
            _ = player.controller.pause()
            player.refresh()
        }
        finishMonitoring()
    }

    private func finishMonitoring() {
        monitor?.cancel()
        monitor = nil
        isListening = false
    }

    public func showHint() {
        guard let line = selectedLine else { return }
        hintText = DictationPractice.hint(for: line.text)
    }

    @discardableResult
    public func submit() -> Bool {
        guard let line = selectedLine else {
            errorText = DictationPracticeError.lineUnavailable.localizedDescription
            return false
        }
        guard !isAnswerLocked else {
            errorText = DictationPracticeError.alreadyFinished.localizedDescription
            return false
        }
        do {
            let evaluated = try DictationPractice.evaluate(expected: line.text, answer: answer, preferences: saved.preferences)
            guard var value = currentEpisode() else { return false }
            let now = player?.currentDate() ?? Date()
            var progress = value.progress(for: line.id) ?? DictationProgress(
                lineID: line.id,
                attempts: 0,
                bestAccuracy: 0,
                lastAccuracy: 0,
                lastAnswer: "",
                passed: false,
                revealed: false,
                updatedAt: now
            )
            progress.attempts = min(progress.attempts, 1_000_000) + 1
            progress.bestAccuracy = max(progress.bestAccuracy, evaluated.accuracy)
            progress.lastAccuracy = evaluated.accuracy
            progress.lastAnswer = answer
            progress.passed = progress.passed || evaluated.passed
            progress.updatedAt = now
            progress.lastActionWasReveal = false
            if let index = value.progress.firstIndex(where: { $0.lineID == line.id }) {
                value.progress[index] = progress
            } else {
                value.progress.append(progress)
            }
            value.drafts.removeValue(forKey: line.id)
            value.selectedLineID = line.id
            var next = saved
            next.setEpisode(value)
            guard commit(next) else { return false }
            stopListening()
            recordReviewAttempt(line: line, progress: progress)
            result = evaluated
            statusText = evaluated.passed ? "Passed with \(evaluated.accuracy)%" : "\(evaluated.accuracy)%. Try again or move to another line"
            if evaluated.passed && saved.preferences.autoAdvance {
                let candidates = visibleLines
                if let index = lines.firstIndex(where: { $0.id == line.id }),
                   let following = lines.dropFirst(index + 1).first(where: { candidate in
                       candidates.contains(where: { $0.id == candidate.id })
                   }) {
                    _ = selectLine(following.id)
                }
            }
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func revealAnswer() -> Bool {
        guard let line = selectedLine, var value = currentEpisode() else { return false }
        let now = player?.currentDate() ?? Date()
        var progress = value.progress(for: line.id) ?? DictationProgress(
            lineID: line.id,
            attempts: 0,
            bestAccuracy: 0,
            lastAccuracy: 0,
            lastAnswer: "",
            passed: false,
            revealed: false,
            updatedAt: now
        )
        progress.revealed = true
        progress.updatedAt = now
        progress.lastActionWasReveal = true
        if let index = value.progress.firstIndex(where: { $0.lineID == line.id }) {
            value.progress[index] = progress
        } else {
            value.progress.append(progress)
        }
        value.drafts.removeValue(forKey: line.id)
        var next = saved
        next.setEpisode(value)
        guard commit(next) else { return false }
        stopListening()
        recordReviewAttempt(line: line, progress: progress)
        revealedText = line.text
        statusText = "Answer revealed. Try again to practice this line"
        return true
    }

    private func recordReviewAttempt(line: DictationLine, progress: DictationProgress) {
        guard let player, let trackID else { return }
        let attempt = DictationReviewAttempt(
            trackID: trackID,
            episodeTitle: episodeTitle,
            lineID: line.id,
            startTime: line.startTime,
            endTime: line.endTime,
            text: line.text,
            answer: progress.lastAnswer,
            revealed: progress.lastActionWasReveal ?? progress.revealed,
            attemptNumber: progress.attempts,
            date: progress.updatedAt
        )
        _ = player.dictationReview.receive(attempt, preferences: saved.preferences)
    }

    public func retry() {
        guard selectedLine != nil else { return }
        clearAttempt()
        if !loadFailed { errorText = nil }
        statusText = nil
    }

    @discardableResult
    public func updatePreferences(_ preferences: DictationPreferences) -> Bool {
        guard (50...100).contains(preferences.passingPercentage) else {
            errorText = DictationPracticeError.invalidSettings.localizedDescription
            return false
        }
        var next = stateWithDraft()
        next.preferences = preferences
        return commit(next)
    }

    @discardableResult
    public func resetEpisode() -> Bool {
        guard let trackID else { return false }
        var next = saved
        next.episodes.removeAll { $0.trackID == trackID }
        guard commit(next) else { return false }
        stopListening()
        selectedLineID = lines.first?.id
        clearAttempt()
        statusText = "Reset dictation practice for this episode"
        return true
    }

    @discardableResult
    public func removeSavedEpisode(_ id: UUID) -> Bool {
        if id == trackID { return resetEpisode() }
        var next = saved
        guard next.episodes.contains(where: { $0.trackID == id }) else { return false }
        next.episodes.removeAll { $0.trackID == id }
        guard commit(next) else { return false }
        statusText = "Removed saved dictation practice"
        return true
    }

    @discardableResult
    public func openSavedEpisode(_ id: UUID, player: PlayerViewModel) -> Bool {
        guard player.portableToolTracks.contains(where: { $0.id == id }) else {
            errorText = "This episode is no longer in the library or queue"
            return false
        }
        if player.currentTrack?.id != id {
            stopListening()
            guard saveDraft() || trackID == nil else { return false }
            if !player.controller.queue.contains(where: { $0.id == id }),
               let track = player.library.first(where: { $0.id == id }) {
                _ = player.controller.enqueue(track)
            }
            guard player.selectQueueTrack(id: id) else {
                errorText = "Could not open this episode"
                return false
            }
        }
        open(player: player)
        return trackID == id
    }

    @discardableResult
    public func exportReport(to url: URL) -> Bool {
        guard let episode, !episode.progress.isEmpty else {
            errorText = "Practice at least one line before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
            errorText = "Save the dictation report as a Markdown file"
            return false
        }
        do {
            try Data(DictationPractice.markdown(lines: lines, episode: episode).utf8)
                .write(to: url, options: .atomic)
            if !loadFailed { errorText = nil }
            statusText = "Exported dictation practice"
            return true
        } catch {
            errorText = "Could not export dictation practice: \(error.localizedDescription)"
            return false
        }
    }

    public func close() {
        stopListening()
        if trackID != nil && !loadFailed {
            _ = saveDraft()
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
