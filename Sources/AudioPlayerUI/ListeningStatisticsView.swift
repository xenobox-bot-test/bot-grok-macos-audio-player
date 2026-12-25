import SwiftUI
import AudioPlayerCore

public struct ListeningStatisticsView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var isConfirmingClear = false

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
                            Text(model.weekdayLabel(for: record))
                                .font(.caption)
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
