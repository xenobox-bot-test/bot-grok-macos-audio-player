import SwiftUI
import AudioPlayerCore

struct ListeningCalendarView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Listening Calendar")
                    .font(.title2)
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
            HStack {
                Button {
                    model.showPreviousListeningCalendarMonth()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!model.canShowPreviousListeningCalendarMonth)
                .help("Previous month")
                .accessibilityIdentifier("listeningCalendarPreviousMonthButton")
                Text(model.listeningCalendarMonthTitle)
                    .font(.headline)
                    .frame(minWidth: 160)
                    .accessibilityIdentifier("listeningCalendarMonthTitle")
                Button {
                    model.showNextListeningCalendarMonth()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!model.canShowNextListeningCalendarMonth)
                .help("Next month")
                .accessibilityIdentifier("listeningCalendarNextMonthButton")
                Button("Today") { model.showCurrentListeningCalendarMonth() }
                    .disabled(model.isShowingCurrentListeningCalendarMonth && model.listeningCalendarSelectedDayKey == model.listeningCalendarTodayKey)
                    .accessibilityIdentifier("listeningCalendarTodayButton")
                Spacer()
                Picker("Color by", selection: Binding(
                    get: { model.listeningCalendarPreferences.metric },
                    set: { model.setListeningCalendarMetric($0) }
                )) {
                    ForEach(ListeningCalendarMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityIdentifier("listeningCalendarMetricPicker")
                Picker("Week starts", selection: Binding(
                    get: { model.listeningCalendarPreferences.weekStart },
                    set: { model.setListeningCalendarWeekStart($0) }
                )) {
                    ForEach(ListeningCalendarWeekStart.allCases) { start in
                        Text(start.title).tag(start)
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityIdentifier("listeningCalendarWeekStartPicker")
                Button("Copy Month") { model.copyListeningCalendarMonth() }
                    .accessibilityIdentifier("listeningCalendarCopyMonthButton")
            }
            .padding(.horizontal)
            if let error = model.listeningCalendarErrorText {
                Text(error)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("listeningCalendarErrorText")
            } else if let status = model.listeningCalendarStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 6)
                    .accessibilityIdentifier("listeningCalendarStatusText")
            }
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(Array(model.listeningCalendarWeekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                        Text(symbol)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(Array(model.listeningCalendarWeeks.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 6) {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, cell in
                            if let cell {
                                dayButton(cell)
                            } else {
                                Color.clear
                                    .frame(maxWidth: .infinity, minHeight: 52)
                            }
                        }
                    }
                }
            }
            .padding()
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(model.listeningCalendarMonthSummaryText)
                    .accessibilityIdentifier("listeningCalendarMonthSummary")
                if let busiest = model.listeningCalendarBusiestDayText {
                    Text(busiest)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("listeningCalendarBusiestDay")
                }
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.listeningCalendarSelectedDayTitle)
                            .font(.headline)
                            .accessibilityIdentifier("listeningCalendarSelectedDayTitle")
                        if let detail = model.listeningCalendarSelectedDayDetailText {
                            Text(detail)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("listeningCalendarSelectedDayDetail")
                        }
                    }
                    Spacer()
                    if !model.listeningCalendarSelectedDayJournalEntries.isEmpty {
                        Button("Open Journal for This Day") { model.openListeningJournalFromCalendar() }
                            .accessibilityIdentifier("listeningCalendarOpenJournalButton")
                    }
                }
                ForEach(model.listeningCalendarSelectedDayJournalEntries) { entry in
                    Text(entry.text)
                        .font(.caption)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .frame(minWidth: 680, minHeight: 560)
    }

    private func dayButton(_ cell: ListeningCalendarCell) -> some View {
        let isSelected = model.listeningCalendarSelectedDayKey == cell.dayKey
        return Button {
            model.selectListeningCalendarDay(cell.dayKey)
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 2) {
                    Text("\(cell.dayNumber)")
                        .font(cell.isToday ? .headline : .body)
                    if cell.metGoal {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption2)
                    }
                }
                Text(cell.hasListening ? ListeningStatisticsFormatting.durationText(cell.listenedSeconds) : " ")
                    .font(.caption2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(fill(for: cell))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isSelected ? Color.accentColor : (cell.isToday ? Color.secondary : Color.clear), lineWidth: isSelected ? 3 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .opacity(cell.isFuture ? 0.4 : 1)
        }
        .buttonStyle(.plain)
        .help("\(ListeningCalendarLog.dayTitle(cell.dayKey)), \(ListeningCalendarLog.dayDetailText(cell, goalMinutes: model.dailyListeningGoalMinutes))")
        .accessibilityIdentifier("listeningCalendarDay-\(cell.dayKey)")
    }

    private func fill(for cell: ListeningCalendarCell) -> Color {
        switch cell.intensity {
        case 0: return Color.secondary.opacity(0.08)
        case 1: return Color.accentColor.opacity(0.18)
        case 2: return Color.accentColor.opacity(0.34)
        case 3: return Color.accentColor.opacity(0.52)
        default: return Color.accentColor.opacity(0.72)
        }
    }
}
