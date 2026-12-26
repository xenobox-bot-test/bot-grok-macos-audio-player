import SwiftUI
import AudioPlayerCore

public struct ShowCadenceView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            controlsBar
            Divider()
            entriesList
            footerBar
        }
        .padding(16)
        .frame(minWidth: 760, minHeight: 540)
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Show Cadence & Backlog Forecast")
                    .font(.title2.bold())
                Text(model.showCadenceSummaryText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Refresh") {
                model.refreshShowCadenceReport()
            }
            .accessibilityIdentifier("showCadenceRefreshButton")
            Button("Copy Forecast") {
                model.copyShowCadenceMarkdown()
            }
            .accessibilityIdentifier("showCadenceCopyButton")
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("showCadenceDoneButton")
        }
    }

    private var controlsBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("Filter", selection: $model.showCadenceFilter) {
                    ForEach(ShowCadenceFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)

                Picker("Sort", selection: Binding(
                    get: { model.showCadencePreferences.sortOrder },
                    set: { model.setShowCadenceSortOrder($0) }
                )) {
                    ForEach(ShowCadenceSortOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
                .frame(maxWidth: 220)
            }

            HStack(spacing: 12) {
                Stepper(
                    "Lookback: \(model.showCadencePreferences.lookbackWeeks)w",
                    value: Binding(
                        get: { model.showCadencePreferences.lookbackWeeks },
                        set: { model.setShowCadenceLookbackWeeks($0) }
                    ),
                    in: 1...12
                )
                .frame(width: 155)

                TextField("Filter shows or cadence", text: $model.showCadenceSearchText)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var entriesList: some View {
        Group {
            if model.visibleShowCadenceEntries.isEmpty {
                VStack(spacing: 6) {
                    Text("No shows match the current cadence filter.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.visibleShowCadenceEntries) { entry in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(entry.showName)
                                    .font(.body.weight(.medium))
                                Text(entry.health.title)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(healthBadgeColor(entry.health).opacity(0.18))
                                    .clipShape(Capsule())
                            }
                            Text(detailSubtitle(for: entry))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Picker("Cadence", selection: Binding(
                            get: { entry.effectiveCadence },
                            set: { newCadence in
                                model.setShowCadenceOverride(
                                    showKey: entry.showKey,
                                    showName: entry.showName,
                                    cadence: newCadence,
                                    isOnHiatus: newCadence == .hiatus
                                )
                            }
                        )) {
                            ForEach(ShowReleaseCadence.allCases) { cadence in
                                Text(cadence.title).tag(cadence)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 130)

                        if entry.hasOverride {
                            Button("Auto") {
                                model.clearShowCadenceOverride(showKey: entry.showKey)
                            }
                        }

                        if entry.oldestUnplayedTrackID != nil {
                            Button("Queue Oldest") {
                                model.queueOldestUnplayedFromCadenceShow(showKey: entry.showKey)
                            }
                            Button("Play") {
                                model.playOldestUnplayedFromCadenceShow(showKey: entry.showKey)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var footerBar: some View {
        HStack {
            if let errorText = model.showCadenceErrorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let statusText = model.showCadenceStatusText {
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("Total backlog: \(LibraryShowGrouping.durationText(model.showCadenceReport.totalUnplayedDuration))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func detailSubtitle(for entry: ShowCadenceEntry) -> String {
        let incoming = Int(entry.incomingMinutesPerWeek.rounded())
        let listened = Int(entry.listenedMinutesPerWeek.rounded())
        let drift = Int(entry.netWeeklyDriftMinutes.rounded())
        let driftText = drift >= 0 ? "+\(drift)m/wk" : "\(drift)m/wk"
        var parts = [
            "\(entry.unplayedCount) unplayed (\(LibraryShowGrouping.durationText(entry.unplayedEffectiveDuration)))",
            "In \(incoming)m / Out \(listened)m (\(driftText))"
        ]
        if let catchUpDays = entry.projectedCatchUpDays {
            parts.append("Catch up ~\(catchUpDays)d")
        } else if let days = entry.daysSinceLatestEpisode, entry.health == .overdue {
            parts.append("Silent \(days)d")
        }
        return parts.joined(separator: " | ")
    }

    private func healthBadgeColor(_ health: ShowBacklogHealth) -> Color {
        switch health {
        case .growing: return .orange
        case .overdue: return .purple
        case .hiatus: return .gray
        case .keepingUp, .caughtUp: return .green
        }
    }
}
