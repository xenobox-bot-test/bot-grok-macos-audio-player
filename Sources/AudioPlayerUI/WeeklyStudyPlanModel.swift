import Combine
import Foundation
import AudioPlayerCore

public struct WeeklyStudyShow: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct WeeklyStudyTimer: Equatable, Sendable {
    public let goalID: UUID
    public let trackID: UUID?
    public let startedAt: Date
    public var accumulated: TimeInterval
    public var resumedAt: Date?

    public init(goalID: UUID, trackID: UUID?, startedAt: Date) {
        self.goalID = goalID
        self.trackID = trackID
        self.startedAt = startedAt
        self.accumulated = 0
        self.resumedAt = startedAt
    }

    public func elapsed(at date: Date) -> TimeInterval {
        accumulated + (resumedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }
}

@MainActor
public final class WeeklyStudyPlanModel: ObservableObject {
    @Published public private(set) var saved = WeeklyStudyState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var hasUnsavedPlayback = false
    @Published public private(set) var timer: WeeklyStudyTimer?

    private var store: StudyFileStore<WeeklyStudyState>?
    private weak var player: PlayerViewModel?
    private var unsavedSeconds: TimeInterval = 0

    private struct PendingPlayback {
        let track: AudioTrack
        let seconds: TimeInterval
        let completed: Int
        let date: Date
        let calendar: Calendar
    }

    private var pendingRecovery: [PendingPlayback] = []

    public init() {}

    public var now: Date { player?.currentDate() ?? Date() }
    public var calendar: Calendar { player?.statisticsCalendar ?? .current }

    public var selectedGoal: WeeklyStudyGoal? {
        saved.selectedGoalID.flatMap { saved.goal($0) }
    }

    public var progress: WeeklyStudyProgress? {
        selectedGoal.map { saved.progress(for: $0, now: now, calendar: calendar) }
    }

    public var shows: [WeeklyStudyShow] {
        guard let player else { return [] }
        var seen: Set<String> = []
        var result: [WeeklyStudyShow] = []
        for track in player.portableToolTracks {
            let key = WeeklyStudyState.showKey(for: track)
            if seen.insert(key).inserted {
                result.append(WeeklyStudyShow(id: key, name: ShowIdentity.name(for: track) ?? "No Show or Artist"))
            }
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func tracks(for goal: WeeklyStudyGoal) -> [AudioTrack] {
        (player?.portableToolTracks ?? []).filter {
            goal.matches(showKey: WeeklyStudyState.showKey(for: $0))
        }
    }

    public var selectedEntries: [WeeklyStudyEntry] {
        guard let goal = selectedGoal else { return [] }
        return saved.entries(for: goal).sorted { $0.date > $1.date }
    }

    public func attach(_ store: StudyFileStore<WeeklyStudyState>) {
        self.store = store
        timer = nil
        pendingRecovery = []
        unsavedSeconds = 0
        hasUnsavedPlayback = false
        do {
            saved = try store.load() ?? WeeklyStudyState()
            loadFailed = false
            errorText = nil
        } catch {
            saved = WeeklyStudyState()
            loadFailed = true
            errorText = "Could not read the saved study plan: \(error.localizedDescription)"
        }
    }

    public func open(player: PlayerViewModel) {
        self.player = player
        if hasUnsavedPlayback && !loadFailed {
            _ = flush()
        }
    }

    @discardableResult
    public func recover() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            var loaded: WeeklyStudyState
            do {
                loaded = try store.load() ?? WeeklyStudyState()
            } catch is DecodingError {
                loaded = WeeklyStudyState()
            } catch is WeeklyStudyError {
                loaded = WeeklyStudyState()
            }
            for pending in pendingRecovery {
                _ = try loaded.recordAutomatic(
                    track: pending.track,
                    seconds: pending.seconds,
                    completed: pending.completed,
                    now: pending.date,
                    calendar: pending.calendar
                )
            }
            try store.save(loaded)
            saved = loaded
            pendingRecovery = []
            loadFailed = false
            hasUnsavedPlayback = false
            unsavedSeconds = 0
            errorText = nil
            statusText = "Study plan is available again"
            return true
        } catch {
            errorText = "Could not recover the study plan: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func change(_ body: (inout WeeklyStudyState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved study plan before making changes"
            return false
        }
        do {
            var next = saved
            try body(&next)
            try next.validate()
            try store?.save(next)
            saved = next
            hasUnsavedPlayback = false
            unsavedSeconds = 0
            errorText = nil
            return true
        } catch {
            errorText = "Could not save study plan: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func flush() -> Bool {
        guard hasUnsavedPlayback else { return !loadFailed }
        guard !loadFailed else { return false }
        do {
            try store?.save(saved)
            hasUnsavedPlayback = false
            unsavedSeconds = 0
            errorText = nil
            return true
        } catch {
            errorText = "Could not save recorded listening: \(error.localizedDescription). The activity is kept until you retry"
            return false
        }
    }

    public func recordPlayback(track: AudioTrack, seconds: TimeInterval, completed: Int = 0, date: Date, calendar: Calendar) {
        if loadFailed {
            pendingRecovery.append(PendingPlayback(track: track, seconds: seconds, completed: completed, date: date, calendar: calendar))
            if pendingRecovery.count > 10_000 {
                pendingRecovery.removeFirst(pendingRecovery.count - 10_000)
            }
            return
        }
        do {
            var next = saved
            guard try next.recordAutomatic(track: track, seconds: seconds, completed: completed, now: date, calendar: calendar) else { return }
            saved = next
            hasUnsavedPlayback = true
            unsavedSeconds += seconds
            if unsavedSeconds >= 15 || completed > 0 {
                _ = flush()
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    @discardableResult
    public func select(_ id: UUID) -> Bool {
        guard saved.goal(id) != nil else {
            errorText = "This study goal no longer exists"
            return false
        }
        if saved.selectedGoalID == id { return true }
        return change { $0.selectedGoalID = id }
    }

    @discardableResult
    public func saveGoal(_ goal: WeeklyStudyGoal) -> Bool {
        let success = change { try $0.saveGoal(goal) }
        if success {
            if let timer, timer.goalID == goal.id, goal.paused {
                self.timer = nil
            }
            statusText = "Saved study goal for \(goal.showName)"
        }
        return success
    }

    @discardableResult
    public func deleteGoal(_ id: UUID) -> Bool {
        let success = change { try $0.deleteGoal(id) }
        if success {
            if timer?.goalID == id { timer = nil }
            statusText = "Deleted study goal"
        }
        return success
    }

    @discardableResult
    public func setPaused(_ id: UUID, paused: Bool) -> Bool {
        if paused, timer?.goalID == id {
            guard finishTimer() else { return false }
        }
        let success = change { try $0.setPaused(id, paused: paused) }
        if success {
            statusText = paused ? "Paused study goal" : "Resumed study goal"
        }
        return success
    }

    @discardableResult
    public func setAutomaticRecording(_ enabled: Bool) -> Bool {
        change { $0.recordPlaybackAutomatically = enabled }
    }

    @discardableResult
    public func log(
        entryID: UUID? = nil,
        activity: WeeklyStudyActivity,
        minutesText: String,
        date: Date,
        trackID: UUID?,
        completed: Bool,
        note: String
    ) -> Bool {
        guard let goal = selectedGoal else {
            errorText = "Create a study goal before logging activity"
            return false
        }
        let normalized = minutesText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let minutes = Double(normalized), minutes.isFinite, minutes > 0, minutes <= 1_440 else {
            errorText = "Enter minutes greater than zero and no more than 1,440"
            return false
        }
        var track: AudioTrack?
        if let trackID {
            track = tracks(for: goal).first { $0.id == trackID }
            if track == nil {
                errorText = "This episode is unavailable or belongs to a different show"
                return false
            }
        }
        let entry = WeeklyStudyEntry(
            id: entryID ?? UUID(),
            date: date,
            trackID: track?.id,
            trackTitle: track.map { player?.displayTitle(for: $0) ?? $0.title } ?? goal.showName,
            showKey: track.map { WeeklyStudyState.showKey(for: $0) } ?? goal.showKey ?? WeeklyStudyState.unknownShowKey,
            activity: activity,
            seconds: minutes * 60,
            completedEpisodes: completed ? 1 : 0,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let current = now
        let success = change { try $0.saveManualEntry(entry, goalID: goal.id, now: current) }
        if success { statusText = entryID == nil ? "Logged activity" : "Updated activity" }
        return success
    }

    @discardableResult
    public func deleteEntry(_ id: UUID) -> Bool {
        let success = change { try $0.deleteEntry(id) }
        if success { statusText = "Deleted activity" }
        return success
    }

    @discardableResult
    public func startTimer(trackID: UUID? = nil) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved study plan before starting a study timer"
            return false
        }
        guard timer == nil else {
            errorText = "Finish the current study timer first"
            return false
        }
        guard let goal = selectedGoal, !goal.paused else {
            errorText = "Choose or resume a study goal before starting the timer"
            return false
        }
        if let trackID, !tracks(for: goal).contains(where: { $0.id == trackID }) {
            errorText = "This episode is unavailable or belongs to a different show"
            return false
        }
        timer = WeeklyStudyTimer(goalID: goal.id, trackID: trackID, startedAt: now)
        errorText = nil
        statusText = nil
        return true
    }

    public func toggleTimerPause() {
        guard var value = timer else { return }
        if let resumed = value.resumedAt {
            value.accumulated += max(0, now.timeIntervalSince(resumed))
            value.resumedAt = nil
        } else {
            value.resumedAt = now
        }
        timer = value
    }

    @discardableResult
    public func finishTimer() -> Bool {
        guard let value = timer else { return true }
        let elapsed = value.elapsed(at: now)
        guard elapsed >= 1 else {
            errorText = "Study for at least one second or discard the timer"
            return false
        }
        guard let goal = saved.goal(value.goalID) else {
            errorText = "The study goal for this timer no longer exists"
            return false
        }
        let track = value.trackID.flatMap { id in tracks(for: goal).first { $0.id == id } }
        let entry = WeeklyStudyEntry(
            date: now,
            trackID: track?.id,
            trackTitle: track?.title ?? goal.showName,
            showKey: track.map { WeeklyStudyState.showKey(for: $0) } ?? goal.showKey ?? WeeklyStudyState.unknownShowKey,
            activity: .study,
            seconds: elapsed
        )
        let current = now
        let success = change { try $0.saveManualEntry(entry, goalID: goal.id, now: current) }
        if success {
            timer = nil
            statusText = "Saved timed study session"
        }
        return success
    }

    public func discardTimer() {
        timer = nil
        statusText = "Discarded study timer"
    }

    @discardableResult
    public func play(_ trackID: UUID) -> Bool {
        guard let player, let goal = selectedGoal,
              tracks(for: goal).contains(where: { $0.id == trackID }) else {
            errorText = "This episode is no longer available for the selected goal"
            return false
        }
        guard !goal.paused else {
            errorText = "Resume this study goal before starting an episode"
            return false
        }
        guard player.playFromLibrary(trackID: trackID) else {
            errorText = "Could not play this episode"
            return false
        }
        if !loadFailed { errorText = nil }
        statusText = "Started listening"
        return true
    }

    @discardableResult
    public func export(to url: URL) -> Bool {
        guard let goal = selectedGoal else {
            errorText = "Choose a study goal before exporting"
            return false
        }
        guard url.isFileURL, url.pathExtension.lowercased() == "md" else {
            errorText = "Save the study plan as a Markdown file"
            return false
        }
        do {
            try Data(saved.report(for: goal, now: now, calendar: calendar).utf8).write(to: url, options: .atomic)
            if !loadFailed { errorText = nil }
            statusText = "Exported weekly study plan"
            return true
        } catch {
            errorText = "Could not export weekly study plan: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }
}
