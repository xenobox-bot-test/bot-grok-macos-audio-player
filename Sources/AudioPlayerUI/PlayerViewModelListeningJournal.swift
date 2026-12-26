import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var visibleListeningJournalEntries: [ListeningJournalEntry] {
        let source: [ListeningJournalEntry]
        if let day = listeningJournalCalendarDayFilter, day == listeningJournalSearchText {
            source = ListeningJournalLog.entries(onDay: day, in: listeningJournal)
        } else {
            source = listeningJournal
        }
        let entries = ListeningJournalLog.matching(search: listeningJournalSearchText, in: source) { [self] trackID in
            journalTrackTitle(trackID)
        }
        guard listeningJournalShowsTodayOnly else { return entries }
        let today = ListeningStatisticsLog.dayKey(for: currentDate())
        return entries.filter { $0.dayKey == today }
    }

    public var listeningJournalSummaryText: String {
        let shown = visibleListeningJournalEntries
        return ListeningJournalLog.summaryText(entryCount: shown.count, dayCount: ListeningJournalLog.dayCount(in: shown))
    }

    public var listeningJournalEmptyText: String {
        if listeningJournal.isEmpty {
            return "No journal entries yet. Write what you thought about today's listening"
        }
        if !listeningJournalSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No journal entries match the search"
        }
        if listeningJournalShowsTodayOnly {
            return "No journal entries for today"
        }
        return "No journal entries to show"
    }

    public var todayJournalEntryCount: Int {
        ListeningJournalLog.entries(onDay: ListeningStatisticsLog.dayKey(for: currentDate()), in: listeningJournal).count
    }

    public var listeningJournalButtonTitle: String {
        let count = todayJournalEntryCount
        return count == 0 ? "Journal" : "Journal (\(count))"
    }

    public func journalTrackTitle(_ trackID: UUID) -> String? {
        guard let track = library.first(where: { $0.id == trackID }) ?? controller.queue.first(where: { $0.id == trackID }) else { return nil }
        return displayTitle(for: track)
    }

    public func listeningJournalEntry(id: UUID) -> ListeningJournalEntry? {
        listeningJournal.first { $0.id == id }
    }

    public func listeningJournalDayText(_ entry: ListeningJournalEntry) -> String {
        let today = ListeningStatisticsLog.dayKey(for: currentDate())
        return entry.dayKey == today ? "Today" : entry.dayKey
    }

    public func listeningJournalTrackText(_ entry: ListeningJournalEntry) -> String? {
        guard let trackID = entry.trackID else { return nil }
        guard let title = journalTrackTitle(trackID) else { return nil }
        return "About \(title)"
    }

    public func dayKey(forJournalDate date: Date) -> String {
        ListeningStatisticsLog.dayKey(for: date)
    }

    public func journalDate(for entry: ListeningJournalEntry) -> Date {
        ListeningStatisticsLog.date(forDayKey: entry.dayKey) ?? entry.createdAt
    }

    @discardableResult
    public func addListeningJournalEntry(text: String, day: Date, trackID: UUID?, position: TimeInterval? = nil) -> UUID? {
        let dayKey = ListeningStatisticsLog.dayKey(for: day)
        if let error = ListeningJournalLog.validate(text: text, dayKey: dayKey) {
            listeningJournalErrorText = error.message
            touch()
            return nil
        }
        if let trackID, journalTrackTitle(trackID) == nil {
            listeningJournalErrorText = ListeningJournalError.trackMissing.message
            touch()
            return nil
        }
        guard listeningJournal.count < ListeningJournalLog.maximumCount else {
            listeningJournalErrorText = "The journal can hold up to \(ListeningJournalLog.maximumCount) entries"
            touch()
            return nil
        }
        let now = currentDate()
        let entry = ListeningJournalEntry(dayKey: dayKey, text: text, trackID: trackID, createdAt: now, position: position)
        listeningJournal = ListeningJournalLog.adding(entry, to: listeningJournal)
        persistListeningJournal()
        listeningJournalErrorText = nil
        listeningJournalStatusText = "Saved journal entry for \(dayKey)"
        touch()
        return entry.id
    }

    @discardableResult
    public func updateListeningJournalEntry(id: UUID, text: String, day: Date) -> Bool {
        guard listeningJournal.contains(where: { $0.id == id }) else {
            listeningJournalErrorText = ListeningJournalError.entryMissing.message
            touch()
            return false
        }
        let dayKey = ListeningStatisticsLog.dayKey(for: day)
        if let error = ListeningJournalLog.validate(text: text, dayKey: dayKey) {
            listeningJournalErrorText = error.message
            touch()
            return false
        }
        listeningJournal = ListeningJournalLog.updating(id: id, text: text, dayKey: dayKey, at: currentDate(), in: listeningJournal)
        persistListeningJournal()
        listeningJournalErrorText = nil
        listeningJournalStatusText = "Updated journal entry"
        touch()
        return true
    }

    @discardableResult
    public func deleteListeningJournalEntry(id: UUID) -> Bool {
        guard listeningJournal.contains(where: { $0.id == id }) else {
            listeningJournalErrorText = ListeningJournalError.entryMissing.message
            touch()
            return false
        }
        listeningJournal = ListeningJournalLog.removing(id: id, from: listeningJournal)
        persistListeningJournal()
        listeningJournalErrorText = nil
        listeningJournalStatusText = "Deleted journal entry"
        touch()
        return true
    }

    @discardableResult
    public func unlinkListeningJournalTrack(id: UUID) -> Bool {
        guard let entry = listeningJournalEntry(id: id) else {
            listeningJournalErrorText = ListeningJournalError.entryMissing.message
            touch()
            return false
        }
        guard entry.trackID != nil else { return false }
        listeningJournal = listeningJournal.map { item in
            var copy = item
            if copy.id == id { copy.trackID = nil }
            return copy
        }
        persistListeningJournal()
        listeningJournalStatusText = "Removed the track from the journal entry"
        touch()
        return true
    }

    @discardableResult
    public func playListeningJournalTrack(id: UUID) -> Bool {
        guard let entry = listeningJournalEntry(id: id), let trackID = entry.trackID, journalTrackTitle(trackID) != nil else {
            listeningJournalErrorText = ListeningJournalError.trackMissing.message
            touch()
            return false
        }
        return playFromLibrary(trackID: trackID)
    }

    public var listeningJournalExportText: String {
        ListeningJournalLog.exportText(visibleListeningJournalEntries) { [self] trackID in
            journalTrackTitle(trackID)
        }
    }

    @discardableResult
    public func copyListeningJournal(to pasteboard: NSPasteboard = .general) -> Bool {
        let text = listeningJournalExportText
        guard !text.isEmpty else {
            listeningJournalStatusText = "No journal entries to copy"
            touch()
            return false
        }
        pasteboard.clearContents()
        let copied = pasteboard.setString(text, forType: .string)
        listeningJournalStatusText = copied ? "Copied journal" : "Could not copy journal"
        touch()
        return copied
    }

    func dropListeningJournalTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = ListeningJournalLog.keepingTracks(present: present, in: listeningJournal)
        guard kept != listeningJournal else { return }
        listeningJournal = kept
        persistListeningJournal()
    }

    func clearListeningJournalDayFilterLeftByCalendar() {
        guard let day = listeningJournalCalendarDayFilter else { return }
        listeningJournalCalendarDayFilter = nil
        if listeningJournalSearchText == day {
            listeningJournalSearchText = ""
        }
    }

    private func persistListeningJournal() {
        libraryStore?.saveListeningJournal(listeningJournal)
    }
}
