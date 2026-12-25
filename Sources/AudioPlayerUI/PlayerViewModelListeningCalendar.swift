import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var listeningCalendarTodayMonth: ListeningCalendarMonth {
        ListeningCalendarMonth(containing: currentDate(), calendar: statisticsCalendar)
    }

    public var listeningCalendarTodayKey: String {
        ListeningStatisticsLog.dayKey(for: currentDate(), calendar: statisticsCalendar)
    }

    public var displayedListeningCalendarMonth: ListeningCalendarMonth {
        guard let viewed = listeningCalendarViewedMonth, viewed.isValid, viewed <= listeningCalendarTodayMonth else {
            return listeningCalendarTodayMonth
        }
        return viewed
    }

    public var listeningCalendarMonthTitle: String {
        ListeningCalendarLog.monthTitle(displayedListeningCalendarMonth, calendar: statisticsCalendar)
    }

    public var listeningCalendarCells: [ListeningCalendarCell] {
        ListeningCalendarLog.cells(
            for: displayedListeningCalendarMonth,
            in: listeningStatistics,
            metric: listeningCalendarPreferences.metric,
            goalMinutes: dailyListeningGoalMinutes,
            today: currentDate(),
            calendar: statisticsCalendar
        )
    }

    public var listeningCalendarWeeks: [[ListeningCalendarCell?]] {
        let blanks = ListeningCalendarLog.leadingBlankCount(
            for: displayedListeningCalendarMonth,
            weekStart: listeningCalendarPreferences.weekStart,
            calendar: statisticsCalendar
        )
        return ListeningCalendarLog.weeks(cells: listeningCalendarCells, leadingBlanks: blanks)
    }

    public var listeningCalendarWeekdaySymbols: [String] {
        ListeningCalendarLog.weekdaySymbols(weekStart: listeningCalendarPreferences.weekStart, calendar: statisticsCalendar)
    }

    public var canShowNextListeningCalendarMonth: Bool {
        displayedListeningCalendarMonth < listeningCalendarTodayMonth
    }

    public var canShowPreviousListeningCalendarMonth: Bool {
        displayedListeningCalendarMonth > ListeningCalendarMonth(year: 1, month: 1)
    }

    public var isShowingCurrentListeningCalendarMonth: Bool {
        displayedListeningCalendarMonth == listeningCalendarTodayMonth
    }

    public var listeningCalendarMonthSummaryText: String {
        ListeningCalendarLog.monthSummaryText(displayedListeningCalendarMonth, in: listeningStatistics, goalMinutes: dailyListeningGoalMinutes)
    }

    public var listeningCalendarBusiestDayText: String? {
        guard let busiest = ListeningCalendarLog.busiestDay(
            displayedListeningCalendarMonth,
            in: listeningStatistics,
            metric: listeningCalendarPreferences.metric
        ) else { return nil }
        return "Busiest day \(ListeningCalendarLog.dayTitle(busiest.day, calendar: statisticsCalendar)), \(ListeningStatisticsFormatting.durationText(busiest.listenedSeconds)), \(ListeningStatisticsFormatting.completedText(busiest.completedCount)) finished"
    }

    public var selectedListeningCalendarCell: ListeningCalendarCell? {
        guard let key = listeningCalendarSelectedDayKey else { return nil }
        return listeningCalendarCells.first { $0.dayKey == key }
    }

    public var listeningCalendarSelectedDayTitle: String {
        guard let cell = selectedListeningCalendarCell else { return "Select a day to see its listening" }
        return ListeningCalendarLog.dayTitle(cell.dayKey, calendar: statisticsCalendar)
    }

    public var listeningCalendarSelectedDayDetailText: String? {
        guard let cell = selectedListeningCalendarCell else { return nil }
        return ListeningCalendarLog.dayDetailText(cell, goalMinutes: dailyListeningGoalMinutes)
    }

    public var listeningCalendarSelectedDayJournalEntries: [ListeningJournalEntry] {
        guard let cell = selectedListeningCalendarCell else { return [] }
        return ListeningJournalLog.entries(onDay: cell.dayKey, in: listeningJournal)
    }

    public var listeningCalendarButtonTitle: String {
        let seconds = ListeningStatisticsLog.listenedSeconds(on: currentDate(), in: listeningStatistics, calendar: statisticsCalendar)
        return seconds > 0 ? "Calendar (\(ListeningStatisticsFormatting.durationText(seconds)) today)" : "Calendar"
    }

    public func presentListeningCalendar() {
        listeningCalendarErrorText = nil
        listeningCalendarStatusText = nil
        if listeningCalendarSelectedDayKey == nil, isShowingCurrentListeningCalendarMonth {
            listeningCalendarSelectedDayKey = listeningCalendarTodayKey
        }
        isListeningCalendarPresented = true
    }

    @discardableResult
    public func showPreviousListeningCalendarMonth() -> Bool {
        listeningCalendarStatusText = nil
        guard canShowPreviousListeningCalendarMonth else {
            return failListeningCalendar(.invalidMonth)
        }
        listeningCalendarViewedMonth = displayedListeningCalendarMonth.adding(months: -1)
        listeningCalendarSelectedDayKey = nil
        listeningCalendarErrorText = nil
        touch()
        return true
    }

    @discardableResult
    public func showNextListeningCalendarMonth() -> Bool {
        listeningCalendarStatusText = nil
        guard canShowNextListeningCalendarMonth else {
            return failListeningCalendar(.futureMonth)
        }
        let next = displayedListeningCalendarMonth.adding(months: 1)
        listeningCalendarViewedMonth = next == listeningCalendarTodayMonth ? nil : next
        listeningCalendarSelectedDayKey = nil
        listeningCalendarErrorText = nil
        touch()
        return true
    }

    public func showCurrentListeningCalendarMonth() {
        listeningCalendarViewedMonth = nil
        listeningCalendarSelectedDayKey = listeningCalendarTodayKey
        listeningCalendarErrorText = nil
        listeningCalendarStatusText = nil
        touch()
    }

    @discardableResult
    public func showListeningCalendarMonth(key: String) -> Bool {
        guard let month = ListeningCalendarMonth.parse(key.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return failListeningCalendar(.invalidMonth)
        }
        guard month <= listeningCalendarTodayMonth else {
            return failListeningCalendar(.futureMonth)
        }
        listeningCalendarViewedMonth = month == listeningCalendarTodayMonth ? nil : month
        listeningCalendarSelectedDayKey = nil
        listeningCalendarErrorText = nil
        listeningCalendarStatusText = nil
        touch()
        return true
    }

    @discardableResult
    public func selectListeningCalendarDay(_ dayKey: String) -> Bool {
        listeningCalendarStatusText = nil
        guard displayedListeningCalendarMonth.contains(dayKey: dayKey),
              listeningCalendarCells.contains(where: { $0.dayKey == dayKey }) else {
            return failListeningCalendar(.dayOutsideMonth)
        }
        guard dayKey <= listeningCalendarTodayKey else {
            return failListeningCalendar(.futureDay)
        }
        listeningCalendarSelectedDayKey = dayKey
        listeningCalendarErrorText = nil
        touch()
        return true
    }

    public func setListeningCalendarMetric(_ metric: ListeningCalendarMetric) {
        guard metric != listeningCalendarPreferences.metric else { return }
        listeningCalendarPreferences.metric = metric
        libraryStore?.saveListeningCalendarPreferences(listeningCalendarPreferences)
        listeningCalendarStatusText = "Calendar colors now follow \(metric.title.lowercased())"
        listeningCalendarErrorText = nil
        touch()
    }

    public func setListeningCalendarWeekStart(_ weekStart: ListeningCalendarWeekStart) {
        guard weekStart != listeningCalendarPreferences.weekStart else { return }
        listeningCalendarPreferences.weekStart = weekStart
        libraryStore?.saveListeningCalendarPreferences(listeningCalendarPreferences)
        listeningCalendarStatusText = "Weeks now start on \(weekStart.title)"
        listeningCalendarErrorText = nil
        touch()
    }

    public var listeningCalendarExportText: String {
        ListeningCalendarLog.exportText(
            displayedListeningCalendarMonth,
            in: listeningStatistics,
            goalMinutes: dailyListeningGoalMinutes,
            calendar: statisticsCalendar
        )
    }

    @discardableResult
    public func copyListeningCalendarMonth(to pasteboard: NSPasteboard = .general) -> Bool {
        let text = listeningCalendarExportText
        guard !text.isEmpty else {
            listeningCalendarStatusText = nil
            return failListeningCalendar(.nothingToCopy)
        }
        pasteboard.clearContents()
        let copied = pasteboard.setString(text, forType: .string)
        listeningCalendarErrorText = copied ? nil : "Could not copy the calendar"
        listeningCalendarStatusText = copied ? "Copied \(listeningCalendarMonthTitle)" : nil
        touch()
        return copied
    }

    public func openListeningJournalFromCalendar() {
        guard let cell = selectedListeningCalendarCell else { return }
        listeningJournalSearchText = cell.dayKey
        listeningJournalCalendarDayFilter = cell.dayKey
        listeningJournalShowsTodayOnly = false
        isListeningCalendarPresented = false
        isListeningJournalPresented = true
    }

    private func failListeningCalendar(_ error: ListeningCalendarError) -> Bool {
        listeningCalendarErrorText = error.message
        touch()
        return false
    }
}
