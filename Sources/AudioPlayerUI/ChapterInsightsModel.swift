import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ChapterInsightsModel: ObservableObject {
    @Published public private(set) var state = ChapterInsightsState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var hasUnsavedChanges = false

    private struct Sample {
        let trackID: UUID
        let position: TimeInterval
        let date: Date
        let playing: Bool
        let seekCount: Int
        let finishedCount: Int
        let rate: Float
        let playlist: ChapterPlaylist?
    }

    private var store: StudyFileStore<ChapterInsightsState>?
    private weak var player: PlayerViewModel?
    private var previous: Sample?
    private var monitor: Task<Void, Never>?
    private var lastSaved = Date.distantPast
    private let now: () -> Date
    public var calendar: Calendar

    public init(now: @escaping () -> Date = Date.init, calendar: Calendar = .current) {
        self.now = now
        self.calendar = calendar
    }

    deinit {
        monitor?.cancel()
    }

    public func attach(_ store: StudyFileStore<ChapterInsightsState>) {
        attach(store, discardUnsavedChanges: false)
    }

    func attach(_ store: StudyFileStore<ChapterInsightsState>, discardUnsavedChanges: Bool) {
        if hasUnsavedChanges && !discardUnsavedChanges { _ = flush() }
        self.store = store
        previous = nil
        hasUnsavedChanges = false
        do {
            state = try store.load() ?? ChapterInsightsState()
            loadFailed = false
            errorText = nil
        } catch {
            state = ChapterInsightsState()
            loadFailed = true
            errorText = "Could not read chapter listening insights: \(error.localizedDescription)"
        }
    }

    public func startMonitoring(player: PlayerViewModel) {
        if self.player !== player {
            stopMonitoring()
            self.player = player
        }
        guard monitor == nil else { return }
        sample()
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.sample()
            }
        }
    }

    public func connect(player: PlayerViewModel) {
        if self.player !== player {
            if hasUnsavedChanges { _ = flush() }
            previous = nil
            self.player = player
        }
    }

    public func stopMonitoring() {
        sample()
        monitor?.cancel()
        monitor = nil
        _ = flush()
        previous = nil
    }

    public var summary: ChapterInsightsSummary {
        ChapterInsights.summary(state: state, now: now(), calendar: calendar)
    }

    public var currentDate: Date { now() }

    public var episodes: [ChapterNotebookEpisode] {
        var seen = Set<UUID>()
        var result: [ChapterNotebookEpisode] = []
        for record in state.records where seen.insert(record.trackID).inserted {
            let title: String
            if let player, let track = player.batchTranscriptChapterTrack(record.trackID) {
                title = player.displayTitle(for: track)
            } else {
                title = record.episodeTitle
            }
            result.append(ChapterNotebookEpisode(id: record.trackID, title: title))
        }
        return result.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    public func sample() {
        guard let player else { return }
        let date = now()
        let controller = player.controller
        guard let track = player.currentTrack else {
            previous = nil
            if hasUnsavedChanges { _ = flush() }
            return
        }

        var playlist: ChapterPlaylist?
        let playlists = player.chapterPlaylists
        if playlists.isActive, playlists.activeEntry?.trackID == track.id {
            playlist = playlists.activePlaylist
        }
        let position = player.currentTime
        let current = Sample(
            trackID: track.id,
            position: position,
            date: date,
            playing: player.isPlaying,
            seekCount: controller.userSeekCount,
            finishedCount: controller.finishedPlaybackCount,
            rate: controller.rate.value,
            playlist: playlist
        )
        defer { previous = current }

        guard !loadFailed, state.recordingEnabled, let old = previous else { return }
        let elapsed = date.timeIntervalSince(old.date)
        if old.playing, elapsed > 0, elapsed <= 30, old.seekCount == current.seekCount {
            if old.trackID == current.trackID {
                if old.position.isFinite, position.isFinite, position > old.position {
                    let maximum = elapsed * Double(max(old.rate, current.rate, 1)) + 1.5
                    if position - old.position <= maximum {
                        record(trackID: old.trackID, from: old.position, to: position, sample: old, date: date)
                    }
                }
            } else if current.finishedCount != old.finishedCount,
                      let finished = player.batchTranscriptChapterTrack(old.trackID),
                      finished.duration > old.position {
                let remaining = finished.duration - old.position
                if remaining <= elapsed * Double(max(old.rate, 1)) + 1.5 {
                    record(trackID: old.trackID, from: old.position, to: finished.duration, sample: old, date: date)
                }
            }
        }

        if hasUnsavedChanges {
            if !current.playing || date.timeIntervalSince(lastSaved) >= 10 {
                _ = flush()
            }
        }
    }

    private func record(trackID: UUID, from start: TimeInterval, to end: TimeInterval, sample: Sample, date: Date) {
        guard let player, let track = player.batchTranscriptChapterTrack(trackID) else { return }
        var duration = track.duration
        if duration <= 0, player.currentTrack?.id == trackID {
            duration = player.controller.duration
        }
        let source = duration == track.duration ? track : AudioTrack(
            id: track.id, url: track.url, title: track.title, artist: track.artist,
            album: track.album, duration: duration, kind: track.kind
        )
        let segments = ChapterInsights.segments(
            track: source,
            episodeTitle: player.displayTitle(for: track),
            candidates: player.chapterPlaylists.candidates(for: trackID, player: player)
        )
        var next = state
        ChapterInsights.record(
            from: start, to: end, segments: segments, date: date,
            rate: sample.rate, playlist: sample.playlist,
            calendar: calendar, into: &next
        )
        if next != state {
            state = next
            hasUnsavedChanges = true
        }
    }

    @discardableResult
    public func flush() -> Bool {
        guard !loadFailed else { return false }
        guard hasUnsavedChanges else { return true }
        var next = state
        if let cutoff = calendar.date(byAdding: .day, value: -730, to: now()) {
            let key = ChapterInsights.dayKey(cutoff, calendar: calendar)
            next.records.removeAll { $0.day < key }
        }
        do {
            try store?.save(next)
            state = next
            hasUnsavedChanges = false
            lastSaved = now()
            errorText = nil
            return true
        } catch {
            lastSaved = now()
            errorText = "Could not save chapter listening insights: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func setPeriod(_ period: ChapterInsightsPeriod) -> Bool {
        change { next in
            next.period = period
            if period == .custom {
                let today = calendar.startOfDay(for: now())
                if next.customStart == nil || next.customEnd == nil {
                    next.customStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
                    next.customEnd = today
                }
            }
        }
    }

    @discardableResult
    public func setCustomRange(start: Date, end: Date) -> Bool {
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        guard first <= last else {
            errorText = "Choose a start date that is on or before the end date"
            return false
        }
        return change {
            $0.period = .custom
            $0.customStart = first
            $0.customEnd = last
        }
    }

    @discardableResult
    public func setSource(_ source: ChapterInsightsSource) -> Bool {
        change { $0.source = source }
    }

    @discardableResult
    public func setTrackFilter(_ trackID: UUID?) -> Bool {
        change { $0.trackFilter = trackID }
    }

    @discardableResult
    public func resetFilters() -> Bool {
        change {
            $0.period = .sevenDays
            $0.source = .all
            $0.trackFilter = nil
        }
    }

    @discardableResult
    public func setGoals(minutes: String, chapters: String, thresholdPercent: Double) -> Bool {
        guard let minuteValue = Int(minutes.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...10_080).contains(minuteValue) else {
            errorText = "Enter a weekly listening goal between 1 and 10,080 minutes"
            return false
        }
        guard let chapterValue = Int(chapters.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...1_000).contains(chapterValue) else {
            errorText = "Enter a weekly chapter goal between 1 and 1,000 chapters"
            return false
        }
        guard thresholdPercent.isFinite, thresholdPercent >= 50, thresholdPercent <= 100 else {
            errorText = "Choose a completion threshold between 50 and 100 percent"
            return false
        }
        let saved = change {
            $0.weeklyMinutesGoal = minuteValue
            $0.weeklyChaptersGoal = chapterValue
            $0.completionThreshold = thresholdPercent / 100
        }
        if saved { statusText = "Saved weekly goals" }
        return saved
    }

    @discardableResult
    public func setRecordingEnabled(_ enabled: Bool) -> Bool {
        sample()
        let saved = change { $0.recordingEnabled = enabled }
        if saved {
            previous = nil
            statusText = enabled ? "Recording chapter listening" : "Chapter listening recording is paused"
        }
        return saved
    }

    @discardableResult
    public func clearHistory() -> Bool {
        let saved = change {
            $0.records = []
            $0.trackFilter = nil
        }
        if saved {
            previous = nil
            statusText = "Cleared chapter listening history"
        }
        return saved
    }

    @discardableResult
    public func removeEpisodeHistory(_ trackID: UUID) -> Bool {
        let saved = change {
            $0.records.removeAll { $0.trackID == trackID }
            if $0.trackFilter == trackID { $0.trackFilter = nil }
        }
        if saved {
            previous = nil
            statusText = "Removed this episode from chapter listening history"
        }
        return saved
    }

    @discardableResult
    public func createUnfinishedPlaylist(includeUnheard: Bool = false) -> UUID? {
        guard let player else {
            errorText = "The player is not available"
            return nil
        }
        let playlists = player.chapterPlaylists
        guard !playlists.loadFailed else {
            errorText = "Recover the saved chapter playlists before creating a playlist"
            return nil
        }
        let current = summary
        let byKey = Dictionary(current.chapters.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var candidates: [ChapterPlaylistCandidate] = []
        var unavailable = 0

        if includeUnheard {
            for track in player.library where track.kind == .podcast {
                if let filter = state.trackFilter, track.id != filter { continue }
                for candidate in playlists.candidates(for: track.id, player: player) where candidate.isPlayable {
                    let key = track.id.uuidString + ":" + candidate.chapter.id.uuidString
                    if byKey[key]?.completed != true {
                        candidates.append(candidate)
                    }
                }
            }
        } else {
            for chapter in current.chapters where !chapter.completed {
                guard let chapterID = chapter.chapterID,
                      player.library.contains(where: { $0.id == chapter.trackID }),
                      let candidate = playlists.candidates(for: chapter.trackID, player: player)
                        .first(where: { $0.chapter.id == chapterID }),
                      candidate.isPlayable else {
                    unavailable += 1
                    continue
                }
                candidates.append(candidate)
            }
        }

        guard !candidates.isEmpty else {
            errorText = unavailable > 0
                ? "The unfinished chapters are no longer available in your library"
                : "There are no unfinished chapters to add"
            return nil
        }
        let name = playlists.uniqueName("Unfinished Chapters")
        guard let id = playlists.create(name: name, candidates: candidates) else {
            errorText = playlists.errorText ?? "Could not create the chapter playlist"
            return nil
        }
        errorText = nil
        statusText = "Created \(name) with \(candidates.count) \(candidates.count == 1 ? "chapter" : "chapters")"
        if unavailable > 0 {
            statusText? += ". \(unavailable) unavailable \(unavailable == 1 ? "chapter was" : "chapters were") left out"
        }
        return id
    }

    @discardableResult
    public func continueListening(_ chapter: ChapterInsightsChapter) -> Bool {
        guard let player else { return false }
        guard let track = player.batchTranscriptChapterTrack(chapter.trackID) else {
            errorText = "This episode is no longer in your library"
            return false
        }
        let records = state.records.filter { $0.chapterKey == chapter.id }
        let intervals = ChapterListeningInterval.merged(records.flatMap { $0.intervals })
        var position = chapter.start
        if !chapter.completed {
            for interval in intervals {
                if interval.start <= position + 0.5 {
                    position = max(position, interval.end)
                } else {
                    break
                }
            }
        }
        if track.duration > 0 && position >= track.duration {
            position = chapter.start
        }
        player.chapterPlaylists.pendingAlerts.quickChoices.stopPreview(resume: false)
        if player.chapterPlaylists.isActive {
            player.chapterPlaylists.stop()
        }
        sample()
        guard player.playFromLibrary(trackID: track.id), player.seek(to: position) else {
            errorText = "Could not play \(chapter.title). Check that the audio file is available"
            previous = nil
            return false
        }
        previous = nil
        errorText = nil
        statusText = "Playing \(chapter.title) from \(SharedChapterPlaylist.timestamp(position))"
        return true
    }

    @discardableResult
    public func exportCSV(to url: URL) -> Bool {
        let current = summary
        guard !current.chapters.isEmpty else {
            errorText = "There is no chapter listening history to export"
            return false
        }
        do {
            if let store, store.fileURL.standardizedFileURL == url.standardizedFileURL {
                throw ChapterPlaylistError.invalid("Choose a different file. This file stores your listening history")
            }
            try Data(ChapterInsights.csv(current).utf8).write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported chapter listening insights to \(url.lastPathComponent)"
            return true
        } catch {
            errorText = "Could not export chapter listening insights: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func recoverUnreadableHistory() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = ChapterInsightsState()
            try store.save(empty)
            state = empty
            previous = nil
            hasUnsavedChanges = false
            loadFailed = false
            errorText = nil
            statusText = "Chapter listening insights were reset and the unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover chapter listening insights: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    private func change(_ update: (inout ChapterInsightsState) -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover chapter listening insights before making changes"
            return false
        }
        var next = state
        update(&next)
        do {
            try store?.save(next)
            state = next
            hasUnsavedChanges = false
            lastSaved = now()
            errorText = nil
            return true
        } catch {
            errorText = "Could not save chapter listening insights: \(error.localizedDescription)"
            return false
        }
    }
}
