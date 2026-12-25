import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private func knownTrackForReminder(_ trackID: UUID) -> AudioTrack? {
        library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID }
    }

    private var presentTrackIDsForReminders: Set<UUID> {
        Set((library + controller.queue).map(\.id))
    }

    private func persistListeningReminders() {
        libraryStore?.saveListeningReminders(listeningReminders)
    }

    func dropListeningRemindersForTracksNoLongerPresent() {
        let kept = ListeningReminderLog.keeping(trackIDs: presentTrackIDsForReminders, in: listeningReminders)
        guard kept != listeningReminders else { return }
        listeningReminders = kept
        persistListeningReminders()
    }

    public func listeningReminder(id: UUID) -> ListeningReminder? {
        ListeningReminderLog.reminder(id: id, in: listeningReminders)
    }

    public func openListeningReminder(for trackID: UUID) -> ListeningReminder? {
        ListeningReminderLog.openReminder(for: trackID, in: listeningReminders)
    }

    public func reminderTrack(_ reminder: ListeningReminder) -> AudioTrack? {
        knownTrackForReminder(reminder.trackID)
    }

    public func reminderTrackTitle(_ reminder: ListeningReminder) -> String {
        guard let track = knownTrackForReminder(reminder.trackID) else { return "Missing track" }
        return displayTitle(for: track)
    }

    public func reminderMenuTitle(for trackID: UUID) -> String {
        openListeningReminder(for: trackID) == nil ? "Remind Me…" : "Edit Reminder…"
    }

    public var dueListeningReminderCount: Int {
        ListeningReminderLog.dueCount(listeningReminders, now: currentDate())
    }

    public var openListeningReminderCount: Int {
        ListeningReminderLog.openCount(listeningReminders)
    }

    public var listeningRemindersSidebarTitle: String {
        let due = dueListeningReminderCount
        if due > 0 { return "Reminders (\(due) due)" }
        let open = openListeningReminderCount
        return open == 0 ? "Reminders" : "Reminders (\(open))"
    }

    public var visibleListeningReminders: [ListeningReminder] {
        ListeningReminderLog.filtered(
            listeningReminders,
            filter: listeningReminderFilter,
            now: currentDate(),
            search: listeningReminderSearchText,
            titles: { [self] trackID in
                guard let track = knownTrackForReminder(trackID) else { return nil }
                return displayTitle(for: track) + " " + track.title
            }
        )
    }

    @discardableResult
    public func selectListeningReminders() -> Bool {
        isListeningRemindersSelected = true
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        touch()
        return true
    }

    public func clearListeningReminderStatus() {
        listeningReminderStatusText = nil
        listeningReminderErrorText = nil
        touch()
    }

    public func reminderDateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    public func reminderTimingText(_ reminder: ListeningReminder) -> String {
        if let completedAt = reminder.completedAt {
            return "Done \(reminderDateText(completedAt))"
        }
        if reminder.isDue(at: currentDate()) {
            return "Due \(reminderDateText(reminder.remindAt))"
        }
        return "Remind \(reminderDateText(reminder.remindAt))"
    }

    public func reminderPresetDate(_ preset: ListeningReminderPreset) -> Date {
        preset.date(from: currentDate(), calendar: statisticsCalendar)
    }

    @discardableResult
    public func setListeningReminder(for trackID: UUID, at date: Date, note: String) -> UUID? {
        guard presentTrackIDsForReminders.contains(trackID) else {
            listeningReminderErrorText = ListeningReminderError.trackMissing.message
            touch()
            return nil
        }
        guard date > currentDate() else {
            listeningReminderErrorText = ListeningReminderError.timeNotInFuture.message
            touch()
            return nil
        }
        guard ListeningReminderLog.cleanedNote(note).count <= ListeningReminderLog.maximumNoteLength else {
            listeningReminderErrorText = ListeningReminderError.noteTooLong.message
            touch()
            return nil
        }
        let existing = openListeningReminder(for: trackID)
        let reminder = ListeningReminder(
            id: existing?.id ?? UUID(),
            trackID: trackID,
            remindAt: date,
            note: note,
            createdAt: existing?.createdAt ?? currentDate()
        )
        listeningReminders = ListeningReminderLog.upserting(reminder, in: listeningReminders)
        persistListeningReminders()
        listeningReminderErrorText = nil
        let title = knownTrackForReminder(trackID).map { displayTitle(for: $0) } ?? "track"
        listeningReminderStatusText = "\(existing == nil ? "Reminder set" : "Reminder updated") for \(title) at \(reminderDateText(date))"
        touch()
        return reminder.id
    }

    @discardableResult
    public func setListeningReminder(for trackID: UUID, preset: ListeningReminderPreset) -> UUID? {
        let note = openListeningReminder(for: trackID)?.note ?? ""
        return setListeningReminder(for: trackID, at: reminderPresetDate(preset), note: note)
    }

    @discardableResult
    public func updateListeningReminder(id: UUID, at date: Date, note: String) -> Bool {
        guard let reminder = listeningReminder(id: id) else {
            listeningReminderErrorText = ListeningReminderError.reminderMissing.message
            touch()
            return false
        }
        guard !reminder.isCompleted else {
            listeningReminderErrorText = ListeningReminderError.alreadyCompleted.message
            touch()
            return false
        }
        guard date > currentDate() else {
            listeningReminderErrorText = ListeningReminderError.timeNotInFuture.message
            touch()
            return false
        }
        guard ListeningReminderLog.cleanedNote(note).count <= ListeningReminderLog.maximumNoteLength else {
            listeningReminderErrorText = ListeningReminderError.noteTooLong.message
            touch()
            return false
        }
        var updated = reminder
        updated.remindAt = date
        updated.note = ListeningReminderLog.cleanedNote(note)
        listeningReminders = ListeningReminderLog.upserting(updated, in: listeningReminders)
        persistListeningReminders()
        listeningReminderErrorText = nil
        listeningReminderStatusText = "Reminder updated for \(reminderTrackTitle(updated)) at \(reminderDateText(date))"
        touch()
        return true
    }

    @discardableResult
    public func snoozeListeningReminder(id: UUID, _ snooze: ListeningReminderSnooze) -> Bool {
        guard let reminder = listeningReminder(id: id) else {
            listeningReminderErrorText = ListeningReminderError.reminderMissing.message
            touch()
            return false
        }
        if let open = openListeningReminder(for: reminder.trackID), open.id != reminder.id {
            listeningReminderErrorText = "That track already has an open reminder"
            touch()
            return false
        }
        let snoozed = ListeningReminderLog.snoozed(reminder, by: snooze, now: currentDate())
        listeningReminders = ListeningReminderLog.upserting(snoozed, in: listeningReminders)
        persistListeningReminders()
        listeningReminderErrorText = nil
        listeningReminderStatusText = "Snoozed \(reminderTrackTitle(snoozed)) until \(reminderDateText(snoozed.remindAt))"
        touch()
        return true
    }

    @discardableResult
    public func completeListeningReminder(id: UUID) -> Bool {
        guard let reminder = listeningReminder(id: id) else {
            listeningReminderErrorText = ListeningReminderError.reminderMissing.message
            touch()
            return false
        }
        guard !reminder.isCompleted else {
            listeningReminderErrorText = ListeningReminderError.alreadyCompleted.message
            touch()
            return false
        }
        var done = reminder
        done.completedAt = currentDate()
        listeningReminders = ListeningReminderLog.upserting(done, in: listeningReminders)
        persistListeningReminders()
        listeningReminderErrorText = nil
        listeningReminderStatusText = "Marked the reminder for \(reminderTrackTitle(done)) as done"
        touch()
        return true
    }

    @discardableResult
    public func reopenListeningReminder(id: UUID) -> Bool {
        guard let reminder = listeningReminder(id: id) else {
            listeningReminderErrorText = ListeningReminderError.reminderMissing.message
            touch()
            return false
        }
        guard reminder.isCompleted else {
            listeningReminderErrorText = ListeningReminderError.notCompleted.message
            touch()
            return false
        }
        if openListeningReminder(for: reminder.trackID) != nil {
            listeningReminderErrorText = "That track already has an open reminder"
            touch()
            return false
        }
        var reopened = reminder
        reopened.completedAt = nil
        if reopened.remindAt <= currentDate() {
            reopened.remindAt = currentDate().addingTimeInterval(3600)
        }
        listeningReminders = ListeningReminderLog.upserting(reopened, in: listeningReminders)
        persistListeningReminders()
        listeningReminderErrorText = nil
        listeningReminderStatusText = "Reopened the reminder for \(reminderTrackTitle(reopened))"
        touch()
        return true
    }

    @discardableResult
    public func deleteListeningReminder(id: UUID) -> Bool {
        guard let reminder = listeningReminder(id: id) else {
            listeningReminderErrorText = ListeningReminderError.reminderMissing.message
            touch()
            return false
        }
        listeningReminders = ListeningReminderLog.removing(ids: [id], from: listeningReminders)
        persistListeningReminders()
        listeningReminderErrorText = nil
        listeningReminderStatusText = "Deleted the reminder for \(reminderTrackTitle(reminder))"
        touch()
        return true
    }

    @discardableResult
    public func deleteListeningReminder(for trackID: UUID) -> Bool {
        guard let reminder = openListeningReminder(for: trackID) else {
            listeningReminderErrorText = ListeningReminderError.reminderMissing.message
            touch()
            return false
        }
        return deleteListeningReminder(id: reminder.id)
    }

    public var completedListeningReminderCount: Int {
        listeningReminders.filter(\.isCompleted).count
    }

    @discardableResult
    public func clearCompletedListeningReminders() -> Int {
        let count = completedListeningReminderCount
        guard count > 0 else { return 0 }
        listeningReminders = ListeningReminderLog.removingCompleted(from: listeningReminders)
        persistListeningReminders()
        listeningReminderErrorText = nil
        listeningReminderStatusText = count == 1 ? "Cleared 1 done reminder" : "Cleared \(count) done reminders"
        touch()
        return count
    }

    @discardableResult
    public func playReminderTrack(id: UUID) -> Bool {
        guard let reminder = listeningReminder(id: id), let track = knownTrackForReminder(reminder.trackID) else {
            listeningReminderErrorText = ListeningReminderError.trackMissing.message
            touch()
            return false
        }
        return playFromLibrary(trackID: track.id)
    }

    @discardableResult
    public func playFirstDueReminder() -> Bool {
        let due = ListeningReminderLog.filtered(listeningReminders, filter: .due, now: currentDate(), search: "", titles: { _ in nil })
        for reminder in due where playReminderTrack(id: reminder.id) {
            return true
        }
        listeningReminderStatusText = "No reminders are due"
        touch()
        return false
    }

    public var listeningRemindersEmptyText: String {
        if listeningReminders.isEmpty {
            return "No reminders. Use Remind Me in a track menu to be reminded about a track"
        }
        if !listeningReminderSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No reminders match the search"
        }
        switch listeningReminderFilter {
        case .open: return "No open reminders"
        case .due: return "No reminders are due"
        case .upcoming: return "No upcoming reminders"
        case .done: return "No done reminders"
        }
    }

    public var listeningRemindersSummaryText: String {
        let shown = visibleListeningReminders.count
        let due = dueListeningReminderCount
        let open = openListeningReminderCount
        let base = "\(shown) shown, \(open) open"
        return due > 0 ? "\(base), \(due) due" : base
    }

    public var dueReminderBannerText: String? {
        let due = dueListeningReminderCount
        guard due > 0 else { return nil }
        return due == 1 ? "1 reminder is due" : "\(due) reminders are due"
    }
}
