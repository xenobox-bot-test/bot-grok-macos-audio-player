import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewReminderModel: ObservableObject {
    @Published public private(set) var state = ReviewReminderState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var lastChecked = Date()

    weak var replay: ReviewReplayModel?
    public var calendar: () -> Calendar = { .current }
    private var store: StudyFileStore<ReviewReminderState>?

    public init() {}

    public var now: Date { replay?.now ?? Date() }

    public var protectedStorageURLs: Set<URL> {
        guard let store else { return [] }
        return [
            store.fileURL.standardizedFileURL.resolvingSymlinksInPath(),
            store.backupURL.standardizedFileURL.resolvingSymlinksInPath()
        ]
    }

    func attach(_ store: StudyFileStore<ReviewReminderState>) {
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        do {
            state = try store.load() ?? ReviewReminderState()
            loadFailed = false
            errorText = nil
        } catch {
            loadFailed = true
            errorText = "Could not read saved review reminders: \(error.localizedDescription)"
        }
    }

    @discardableResult
    public func reset() -> Bool {
        do {
            let value = ReviewReminderState()
            try store?.save(value)
            state = value
            loadFailed = false
            errorText = nil
            return true
        } catch {
            errorText = "Could not reset review reminders: \(error.localizedDescription)"
            return false
        }
    }

    public func summary(at date: Date? = nil, preferences: ReviewReminderPreferences? = nil) -> ReviewReminderSummary {
        guard let replay, !replay.loadFailed else { return ReviewReminderSummary() }
        var value = state
        if let preferences {
            guard (try? value.configure(preferences, at: date ?? now, calendar: calendar())) != nil else {
                return ReviewReminderSummary()
            }
        }
        return value.summary(replay.saved, defaultSpeed: replay.defaultSpeed, at: date ?? now) {
            replay.isAvailable($0)
        }
    }

    public var isBannerVisible: Bool {
        guard let replay, !replay.loadFailed, !loadFailed else { return false }
        let date = now
        return state.showsBanner(at: date, calendar: calendar(), summary: summary(at: date))
    }

    public var isWaitingForPlayback: Bool {
        guard let replay, state.preferences.enabled, state.preferences.deferWhilePlaying,
              state.active == nil, replay.isPlayingForReviewReminder else { return false }
        var copy = state
        copy.evaluate(
            replay: replay.saved,
            defaultSpeed: replay.defaultSpeed,
            at: now,
            calendar: calendar(),
            isPlaying: false
        ) { replay.isAvailable($0) }
        return copy.active != nil
    }

    public func nextReminder() -> Date? {
        guard let replay, !replay.loadFailed else { return nil }
        return state.nextReminder(replay: replay.saved, defaultSpeed: replay.defaultSpeed, at: now, calendar: calendar()) {
            replay.isAvailable($0)
        }
    }

    public func forecast(preferences: ReviewReminderPreferences? = nil) -> [ReviewReminderDay] {
        guard let replay, !replay.loadFailed else { return [] }
        let date = now
        var value = state
        if let preferences {
            do {
                try value.configure(preferences, at: date, calendar: calendar())
            } catch {
                return []
            }
        }
        return value.forecast(replay: replay.saved, defaultSpeed: replay.defaultSpeed, at: date, calendar: calendar()) {
            replay.isAvailable($0)
        }
    }

    public func refresh() {
        guard let replay, !replay.loadFailed, !loadFailed else { return }
        let date = now
        var next = state
        next.evaluate(
            replay: replay.saved,
            defaultSpeed: replay.defaultSpeed,
            at: date,
            calendar: calendar(),
            isPlaying: replay.isPlayingForReviewReminder
        ) { replay.isAvailable($0) }
        if next != state {
            _ = commit(next)
        }
        if state.preferences.enabled {
            lastChecked = date
        }
    }

    @discardableResult
    public func save(_ preferences: ReviewReminderPreferences) -> Bool {
        let date = now
        let c = calendar()
        let success = change { try $0.configure(preferences, at: date, calendar: c) }
        if success { refresh() }
        return success
    }

    @discardableResult
    public func snooze(minutes: Int? = nil) -> Bool {
        let date = now
        let c = calendar()
        let count = summary(at: date).items.count
        let duration = minutes ?? state.preferences.snoozeMinutes
        return change { try $0.snooze(minutes: duration, at: date, calendar: c, count: count) }
    }

    @discardableResult
    public func snoozeUntilTomorrow() -> Bool {
        let date = now
        let c = calendar()
        let count = summary(at: date).items.count
        return change { try $0.snoozeUntilTomorrow(at: date, calendar: c, count: count) }
    }

    @discardableResult
    public func cancelSnooze() -> Bool {
        let date = now
        let success = change { try $0.cancelSnooze(at: date) }
        if success { refresh() }
        return success
    }

    @discardableResult
    public func dismiss() -> Bool {
        let date = now
        let c = calendar()
        let count = summary(at: date).items.count
        return change { try $0.dismiss(at: date, calendar: c, count: count) }
    }

    @discardableResult
    public func openReview() -> Bool {
        guard let replay else { return false }
        guard replay.canEdit else {
            errorText = "Save or cancel your current clip edits before opening the review"
            return false
        }
        guard !summary().items.isEmpty else {
            errorText = "There are no available clips due for review"
            refresh()
            return false
        }
        if let id = state.preferences.playlistID {
            guard replay.select(id) else {
                errorText = "The playlist chosen for review reminders is unavailable"
                return false
            }
        }
        replay.pause()
        if state.active != nil || state.snoozedUntil != nil {
            let date = now
            let c = calendar()
            let count = summary(at: date).items.count
            return change { try $0.dismiss(at: date, calendar: c, count: count, openingReview: true) }
        }
        return true
    }

    @discardableResult
    public func pause(days: Int) -> Bool {
        let date = now
        let c = calendar()
        let count = summary(at: date).items.count
        return change { try $0.pause(days: days, at: date, calendar: c, count: count) }
    }

    @discardableResult
    public func resume() -> Bool {
        let success = change { try $0.resume() }
        if success { refresh() }
        return success
    }

    @discardableResult
    public func rearmToday() -> Bool {
        let success = change { try $0.rearmToday() }
        if success { refresh() }
        return success
    }

    @discardableResult
    public func clearHistory() -> Bool {
        change { $0.clearHistory() }
    }

    private func change(_ body: (inout ReviewReminderState) throws -> Void) -> Bool {
        guard !loadFailed else {
            errorText = "Retry or reset the saved review reminders before making changes"
            return false
        }
        do {
            var next = state
            try body(&next)
            return commit(next)
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func commit(_ next: ReviewReminderState) -> Bool {
        do {
            try next.validate()
            if next != state {
                try store?.save(next)
                state = next
            }
            if errorText != nil { errorText = nil }
            return true
        } catch {
            let message = "Could not save review reminders: \(error.localizedDescription)"
            if errorText != message { errorText = message }
            return false
        }
    }
}
