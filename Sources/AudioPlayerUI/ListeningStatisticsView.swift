import SwiftUI
import AudioPlayerCore

public struct ListeningStatisticsView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var isConfirmingClear = false
    @State private var customGoalText = ""
    @State private var customGoalError: String?
    @State private var customWeeklyTargetText = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Listening Statistics", systemImage: "chart.bar.xaxis")
                    .font(.title2.weight(.semibold))
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }

            if let empty = model.listeningStatisticsEmptyText {
                Text(empty)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
                    .accessibilityIdentifier("listeningStatisticsEmptyText")
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                statisticTile(title: "Total listened", value: model.totalListenedText, identifier: "statisticsTotalListened")
                statisticTile(title: "Today", value: model.listenedTodayText, identifier: "statisticsToday")
                statisticTile(title: "Last 7 days", value: model.listenedLastSevenDaysText, identifier: "statisticsLastSevenDays")
                statisticTile(title: "Finished", value: model.completedEpisodeText, identifier: "statisticsFinished")
                statisticTile(title: "Current streak", value: model.currentListeningStreakText, identifier: "statisticsCurrentStreak")
                statisticTile(title: "Longest streak", value: model.longestListeningStreakText, identifier: "statisticsLongestStreak")
            }

            dailyGoalSection

            weeklyTargetSection

            VStack(alignment: .leading, spacing: 8) {
                Text("Last 7 days")
                    .font(.headline)
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(model.lastSevenDaysListening) { record in
                        VStack(spacing: 4) {
                            Text(ListeningStatisticsFormatting.durationText(record.listenedSeconds))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(record.listenedSeconds > 0 ? Color.accentColor : Color.secondary.opacity(0.25))
                                .frame(height: max(4, 80 * model.lastSevenDaysFraction(for: record)))
                            HStack(spacing: 2) {
                                Text(model.weekdayLabel(for: record))
                                    .font(.caption)
                                if model.didMeetDailyListeningGoal(record) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Color.accentColor)
                                        .help("Daily goal met")
                                        .accessibilityIdentifier("statisticsGoalMetMark")
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .help("\(record.day): \(ListeningStatisticsFormatting.durationText(record.listenedSeconds))")
                    }
                }
                .frame(height: 120, alignment: .bottom)
                .accessibilityIdentifier("statisticsWeekChart")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Top shows")
                    .font(.headline)
                if model.topListenedShows.isEmpty {
                    Text("No shows tracked yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.topListenedShows) { show in
                        HStack {
                            Text(show.showName)
                                .lineLimit(1)
                            Spacer()
                            Text(model.showListeningDetailText(for: show))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .accessibilityIdentifier("statisticsTopShows")

            HStack {
                Text("\(model.activeListeningDayCount) listening days, \(model.uniqueCompletedTrackCount) different tracks finished")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear Statistics", role: .destructive) { isConfirmingClear = true }
                    .disabled(!model.canClearListeningStatistics)
            }
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 520)
        .onAppear { model.flushListeningStatistics() }
        .confirmationDialog("Clear all listening statistics?", isPresented: $isConfirmingClear) {
            Button("Clear Statistics", role: .destructive) { model.clearListeningStatistics() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var weeklyTargetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Weekly target")
                    .font(.headline)
                Text(model.weeklyListeningTargetWeekStartText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Menu(model.weeklyListeningTargetMenuTitle) {
                    ForEach(model.weeklyListeningTargetPresets, id: \.self) { minutes in
                        Button {
                            model.setWeeklyListeningTarget(minutes: minutes)
                            customWeeklyTargetText = ""
                        } label: {
                            if model.isWeeklyListeningTargetPresetSelected(minutes) {
                                Label(model.weeklyListeningTargetPresetLabel(minutes), systemImage: "checkmark")
                            } else {
                                Text(model.weeklyListeningTargetPresetLabel(minutes))
                            }
                        }
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("weeklyListeningTargetMenu")
            }
            HStack {
                TextField("Custom minutes, 10 to 4200", text: $customWeeklyTargetText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .onSubmit(applyCustomWeeklyTarget)
                    .accessibilityIdentifier("weeklyListeningTargetCustomField")
                Button("Set Target", action: applyCustomWeeklyTarget)
                    .disabled(customWeeklyTargetText.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("weeklyListeningTargetSetButton")
                if model.isWeeklyListeningTargetCustom {
                    Text("Custom target \(model.weeklyListeningTargetPresetLabel(model.weeklyListeningTargetMinutes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            if let error = model.weeklyListeningTargetErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("weeklyListeningTargetError")
            } else if let message = model.weeklyListeningTargetStatusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("weeklyListeningTargetMessage")
            }
            if let empty = model.weeklyListeningTargetEmptyText {
                Text(empty)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("weeklyListeningTargetEmptyText")
            }
            if let status = model.weeklyListeningTargetStatusText {
                ProgressView(value: model.weeklyListeningTargetProgressFraction)
                    .accessibilityIdentifier("weeklyListeningTargetProgress")
                HStack {
                    Text(status)
                        .accessibilityIdentifier("weeklyListeningTargetStatus")
                    Spacer()
                    Text(model.weeklyListeningTargetPercentText)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("weeklyListeningTargetPercent")
                }
                .font(.callout)
                if let summary = model.weeklyListeningTargetHistorySummaryText {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("weeklyListeningTargetHistorySummary")
                }
                ForEach(model.recentWeeklyListeningTargetWeeks) { week in
                    HStack(spacing: 8) {
                        Text(model.weeklyListeningTargetWeekTitle(week))
                            .frame(width: 170, alignment: .leading)
                        ProgressView(value: week.progressFraction)
                            .frame(maxWidth: 120)
                        Text(model.weeklyListeningTargetWeekDetail(week))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        if let result = model.weeklyListeningTargetWeekResultText(week) {
                            Text(result)
                                .foregroundStyle(week.isTargetMet ? Color.accentColor : Color.secondary)
                        }
                    }
                    .font(.caption)
                    .accessibilityIdentifier("weeklyListeningTargetWeekRow")
                }
            }
        }
        .accessibilityIdentifier("weeklyListeningTargetSection")
    }

    private func applyCustomWeeklyTarget() {
        if model.setWeeklyListeningTarget(customText: customWeeklyTargetText) {
            customWeeklyTargetText = ""
        }
    }

    private var dailyGoalSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Daily goal")
                    .font(.headline)
                Spacer()
                Menu(model.dailyListeningGoalMenuTitle) {
                    ForEach(model.dailyListeningGoalPresets, id: \.self) { minutes in
                        Button {
                            model.setDailyListeningGoal(minutes: minutes)
                            customGoalError = nil
                        } label: {
                            if model.isDailyListeningGoalPresetSelected(minutes) {
                                Label(model.dailyListeningGoalPresetLabel(minutes), systemImage: "checkmark")
                            } else {
                                Text(model.dailyListeningGoalPresetLabel(minutes))
                            }
                        }
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("dailyListeningGoalMenu")
            }
            HStack {
                TextField("Custom minutes, 1 to 600", text: $customGoalText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .onSubmit(applyCustomGoal)
                    .accessibilityIdentifier("dailyListeningGoalCustomField")
                Button("Set Goal", action: applyCustomGoal)
                    .disabled(customGoalText.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("dailyListeningGoalSetButton")
                if model.isDailyListeningGoalCustom {
                    Text("Custom goal \(model.dailyListeningGoalPresetLabel(model.dailyListeningGoalMinutes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            if let customGoalError {
                Text(customGoalError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("dailyListeningGoalError")
            }
            if let status = model.dailyListeningGoalStatusText {
                ProgressView(value: model.dailyListeningGoalProgressFraction)
                    .accessibilityIdentifier("dailyListeningGoalProgress")
                HStack {
                    Text(status)
                        .accessibilityIdentifier("dailyListeningGoalStatus")
                    Spacer()
                    Text(model.dailyListeningGoalPercentText)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("dailyListeningGoalPercent")
                }
                .font(.callout)
                HStack(spacing: 12) {
                    if let week = model.dailyListeningGoalWeekSummaryText {
                        Text(week)
                    }
                    if let streak = model.dailyListeningGoalStreakText {
                        Text(streak)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                Text("Set a daily goal to see today's progress and how many days you reached it")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("dailyListeningGoalSection")
    }

    private func applyCustomGoal() {
        guard !customGoalText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if model.setDailyListeningGoal(customText: customGoalText) {
            customGoalError = nil
            customGoalText = ""
        } else {
            customGoalError = "Enter whole minutes from 1 to 600"
        }
    }

    private func statisticTile(title: String, value: String, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.medium))
                .accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.1)))
    }
}
