import SwiftUI
import AudioPlayerCore

struct CatchUpPlannerView: View {
    @ObservedObject var model: PlayerViewModel
    let onDismiss: () -> Void
    @State private var customDailyMinutesText = ""

    var body: some View {
        let plan = model.catchUpPlan
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Catch-Up Planner")
                        .font(.title2.weight(.semibold))
                    Text(model.catchUpSummaryText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("catchUpSummaryText")
                }
                Spacer()
                Button("Copy Plan") { model.copyCatchUpPlan() }
                    .disabled(plan.isEmpty)
                    .accessibilityIdentifier("catchUpCopyPlanButton")
                Button("Queue Today") { _ = model.queueTodayCatchUpPlan() }
                    .disabled(!model.canQueueTodayCatchUpPlan)
                    .accessibilityIdentifier("catchUpQueueTodayButton")
                Button("Done") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            if let error = model.catchUpPlannerErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("catchUpErrorText")
            } else if let status = model.catchUpPlannerStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("catchUpStatusText")
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Picker("Include", selection: Binding(
                        get: { model.catchUpPlannerPreferences.scope },
                        set: { model.setCatchUpScope($0) }
                    )) {
                        ForEach(CatchUpScope.allCases) { scope in
                            Text(scope.title).tag(scope)
                        }
                    }
                    .frame(maxWidth: 260)

                    Picker("Order", selection: Binding(
                        get: { model.catchUpPlannerPreferences.priority },
                        set: { model.setCatchUpPriority($0) }
                    )) {
                        ForEach(CatchUpPriority.allCases) { priority in
                            Text(priority.title).tag(priority)
                        }
                    }
                    .frame(maxWidth: 240)

                    Spacer()

                    Toggle("Use show speeds", isOn: Binding(
                        get: { model.catchUpPlannerPreferences.usePlaybackSpeeds },
                        set: { model.setCatchUpUsePlaybackSpeeds($0) }
                    ))
                    .toggleStyle(.checkbox)
                }

                HStack(spacing: 8) {
                    Text("Daily pace:")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    ForEach(CatchUpPlanner.dailyMinutePresets, id: \.self) { preset in
                        Button("\(preset)m") {
                            _ = model.setCatchUpDailyMinutes(preset)
                        }
                        .buttonStyle(.bordered)
                        .tint(model.catchUpPlannerPreferences.dailyMinutes == preset ? .accentColor : nil)
                    }
                    TextField("Minutes", text: $customDailyMinutesText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .onSubmit {
                            if model.applyCatchUpDailyMinutesText(customDailyMinutesText) {
                                customDailyMinutesText = ""
                            }
                        }
                    Button("Set") {
                        if model.applyCatchUpDailyMinutesText(customDailyMinutesText) {
                            customDailyMinutesText = ""
                        }
                    }
                    .disabled(customDailyMinutesText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if model.canUseDailyGoalForCatchUp {
                        Button("Use Daily Goal (\(model.dailyListeningGoalMinutes)m)") {
                            _ = model.useDailyGoalForCatchUp()
                        }
                        .accessibilityIdentifier("catchUpUseDailyGoalButton")
                    }
                    Spacer()
                }
            }

            HStack(spacing: 12) {
                summaryCard(
                    title: "Unfinished",
                    value: "\(plan.episodes.count)",
                    detail: "\(plan.inProgressCount) in progress · \(plan.unplayedCount) unplayed"
                )
                summaryCard(
                    title: "Remaining Time",
                    value: CatchUpPlanner.formatDuration(plan.totalEffectiveRemainingSeconds),
                    detail: model.catchUpTimeSavedBySpeedText ?? "Original duration \(CatchUpPlanner.formatDuration(plan.totalRawRemainingSeconds))"
                )
                summaryCard(
                    title: "Target Finish",
                    value: plan.estimatedDays == 0 ? "Caught Up" : "\(plan.estimatedDays) \(plan.estimatedDays == 1 ? "day" : "days")",
                    detail: model.catchUpProjectedFinishText
                )
            }

            Divider()

            if plan.shows.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("No unfinished episodes match this filter")
                        .font(.headline)
                    Text("Import more podcasts or switch the filter to plan your next listening sessions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Shows")
                            .font(.headline)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                showRow(
                                    title: "All Shows",
                                    subtitle: "\(plan.shows.reduce(0) { $0 + $1.totalEpisodeCount }) episodes",
                                    isSelected: model.catchUpPlannerSelectedShowKey == nil
                                ) {
                                    model.selectCatchUpShow(nil)
                                }
                                ForEach(plan.shows) { show in
                                    showRow(
                                        title: show.showName,
                                        subtitle: "\(show.totalEpisodeCount) ep · \(CatchUpPlanner.formatDuration(show.effectiveRemainingSeconds)) · \(show.estimatedDays)d",
                                        isSelected: model.catchUpPlannerSelectedShowKey == show.showKey
                                    ) {
                                        model.selectCatchUpShow(show.showKey)
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 220)

                    Divider()

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Day-by-Day Schedule")
                                .font(.headline)
                            Spacer()
                            Button("Play First") { _ = model.playFirstCatchUpEpisode() }
                                .disabled(plan.isEmpty)
                                .accessibilityIdentifier("catchUpPlayFirstButton")
                        }
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 12) {
                                ForEach(plan.days) { day in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(model.catchUpDayTitle(for: day))
                                                .font(.subheadline.weight(.semibold))
                                            Spacer()
                                            Text(CatchUpPlanner.formatDuration(day.scheduledSeconds))
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        ForEach(day.slices) { slice in
                                            HStack(spacing: 8) {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    HStack(spacing: 6) {
                                                        Text(slice.title)
                                                            .font(.callout)
                                                            .lineLimit(1)
                                                        if slice.isSplit {
                                                            Text("Part \(slice.partNumber)/\(slice.totalParts)")
                                                                .font(.caption2)
                                                                .padding(.horizontal, 5)
                                                                .padding(.vertical, 1)
                                                                .background(Color.accentColor.opacity(0.15))
                                                                .clipShape(Capsule())
                                                        }
                                                    }
                                                    Text(slice.showName)
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }
                                                Spacer()
                                                Text(CatchUpPlanner.formatDuration(slice.allocatedSeconds))
                                                    .font(.caption.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                                Button {
                                                    _ = model.playCatchUpEpisode(trackID: slice.trackID)
                                                } label: {
                                                    Image(systemName: "play.fill")
                                                }
                                                .buttonStyle(.borderless)
                                                .help("Play episode")
                                            }
                                            .padding(.vertical, 3)
                                        }
                                    }
                                    .padding(10)
                                    .background(Color.primary.opacity(0.04))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(18)
        .frame(minWidth: 720, minHeight: 540)
    }

    private func summaryCard(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func showRow(title: String, subtitle: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}
