import SwiftUI
import AudioPlayerCore

struct ReviewStudySessionPlannerView: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var library: ReviewNotesLibraryModel
    @StateObject private var model: ReviewStudySessionPlannerModel
    let onClose: () -> Void

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel, onClose: @escaping () -> Void) {
        self.replay = replay
        self.library = library
        self.onClose = onClose
        _model = StateObject(wrappedValue: ReviewStudySessionPlannerModel(replay: replay, library: library))
    }

    var body: some View {
        let currentPlan = model.plan
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Study Session Planner", systemImage: "timer")
                        .font(.title3.bold())
                    Text("Build a time-budgeted review playlist prioritized by recall due date, impact, length, or episode balance.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Save Defaults") { model.savePreferences() }
                    .disabled(!model.canCreatePlaylist)
                Button("Done") { onClose() }
            }

            controls

            if let error = model.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    Button("Dismiss") { model.dismissError() }
                }
                .font(.callout)
            }

            if let status = model.statusText {
                Text(status)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityIdentifier("reviewStudyPlannerStatus")
            }

            if let currentPlan {
                summaryCard(currentPlan)
                if currentPlan.selected.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "clock.badge.exclamationmark")
                            .font(.title2)
                            .foregroundColor(.secondary)
                        Text("No clips fit inside \(model.preferences.budgetMinutes) minutes with these settings.")
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(currentPlan.selected.enumerated()), id: \.element.id) { index, entry in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(index + 1).")
                                        .font(.caption.monospacedDigit())
                                        .foregroundColor(.secondary)
                                        .frame(width: 24, alignment: .trailing)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.clip.title).font(.subheadline.bold())
                                        HStack(spacing: 8) {
                                            Text(entry.clip.source.episodeTitle)
                                            Text(ReviewReplayTime.format(entry.clip.duration))
                                            if let impact = entry.clip.impact {
                                                Text("Impact \(impact)/5")
                                            }
                                        }
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(6)
                                .background(Color.secondary.opacity(0.05))
                                .cornerRadius(6)
                            }
                        }
                        .padding(.trailing, 4)
                    }
                }
            }

            Divider()

            HStack {
                TextField("Optional playlist title", text: $model.customTitle)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("reviewStudyPlannerTitleField")
                Button("Create Playlist") {
                    _ = model.createSessionPlaylist(play: false)
                }
                .disabled(!model.canCreatePlaylist || (currentPlan?.selected.isEmpty ?? true))
                .accessibilityIdentifier("reviewStudyPlannerCreateButton")
                Button("Create & Play") {
                    if model.createSessionPlaylist(play: true) != nil {
                        onClose()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canCreatePlaylist || (currentPlan?.selected.isEmpty ?? true))
                .accessibilityIdentifier("reviewStudyPlannerPlayButton")
            }
        }
        .padding(16)
        .frame(minWidth: 700, minHeight: 540)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Budget:").font(.caption.bold())
                ForEach(ReviewStudySessionPlannerModel.presetMinutes, id: \.self) { minutes in
                    Button("\(minutes)m") {
                        model.preferences.budgetMinutes = minutes
                    }
                    .buttonStyle(.bordered)
                    .tint(model.preferences.budgetMinutes == minutes ? .accentColor : .secondary)
                }
                Stepper("\(model.preferences.budgetMinutes) min", value: $model.preferences.budgetMinutes, in: 1...240)
                    .frame(width: 130)
            }

            HStack(spacing: 12) {
                Picker("Strategy", selection: $model.preferences.strategy) {
                    ForEach(ReviewStudyStrategy.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                Picker("Source", selection: $model.preferences.sourceScope) {
                    ForEach(ReviewStudySourceScope.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
            }

            HStack(spacing: 12) {
                Picker("Speed", selection: $model.preferences.playbackSpeed) {
                    Text("Main Player (\(ReviewReplayTime.speed(replay.defaultSpeed)))").tag(Double?.none)
                    ForEach(ReviewStudySessionPlannerModel.speedOptions, id: \.self) { speed in
                        Text(ReviewReplayTime.speed(speed)).tag(Optional(speed))
                    }
                }
                .frame(width: 220)

                Stepper("Plays: \(model.preferences.repetitions)x", value: $model.preferences.repetitions, in: 1...5)
                    .frame(width: 120)

                Stepper(
                    model.preferences.maxClipsPerEpisode == 0
                        ? "Episode Cap: Off"
                        : "Max \(model.preferences.maxClipsPerEpisode)/ep",
                    value: $model.preferences.maxClipsPerEpisode,
                    in: 0...50
                )
                .frame(width: 160)

                Toggle("Skip Completed", isOn: $model.preferences.skipCompleted)
            }
        }
        .controlSize(.small)
    }

    private func summaryCard(_ plan: ReviewStudySessionPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(plan.selected.count) \(plan.selected.count == 1 ? "clip" : "clips") planned")
                    .font(.headline)
                Spacer()
                Text("\(ReviewReplayTime.format(plan.listeningDuration)) of \(model.preferences.budgetMinutes):00 at \(ReviewReplayTime.speed(plan.effectiveSpeed))")
                    .font(.subheadline.monospacedDigit())
            }
            ProgressView(value: plan.utilizationRatio)
            HStack(spacing: 12) {
                Text("\(plan.uniqueEpisodeCount) \(plan.uniqueEpisodeCount == 1 ? "episode" : "episodes")")
                Text("\(plan.dueCount) due")
                Text("\(plan.missingAnnotationCount) unfinished")
                if plan.excludedByBudget > 0 {
                    Text("\(plan.excludedByBudget) skipped by budget")
                }
                if plan.excludedByEpisodeCap > 0 {
                    Text("\(plan.excludedByEpisodeCap) skipped by episode cap")
                }
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }
}
