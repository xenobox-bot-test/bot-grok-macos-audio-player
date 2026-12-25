import SwiftUI
import AudioPlayerCore

struct TimeBudgetsSidebarSection: View {
    @ObservedObject var model: PlayerViewModel

    var body: some View {
        Section("Planner") {
            Label(model.timeBudgetsSidebarTitle, systemImage: "hourglass")
                .tag(LibrarySidebarSelection.timeBudgets)
                .accessibilityIdentifier("sidebarTimeBudgetsRow")
        }
    }
}

struct TimeBudgetsView: View {
    @ObservedObject var model: PlayerViewModel
    @Binding var editorTarget: TimeBudgetEditorTarget?
    @State private var presetPendingDeletion: UUID?

    private let quickMinuteOptions = [15, 30, 45, 60, 90]
    private let overflowOptions = [0, 3, 5, 10, 15]

    var body: some View {
        let plan = model.currentTimeBudgetPlan
        VStack(spacing: 0) {
            plannerControls(plan: plan)
            Divider()
            statusBanner
            List {
                Section("Planned Session (\(plan.items.count))") {
                    if plan.items.isEmpty {
                        Text("No tracks fit within \(model.activeTimeBudgetMinutes) minutes for this source.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(plan.items) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.timeBudgetTrackTitle(for: item))
                                        .font(.body)
                                        .lineLimit(1)
                                    if model.activeTimeBudgetUseEffectiveSpeed && abs(item.playbackRate - 1.0) > 0.01 {
                                        Text("\(TimeFormatting.clock(item.effectiveDuration)) at \(TimeFormatting.rateLabel(PlaybackRate(item.playbackRate))) (raw \(TimeFormatting.clock(item.rawDuration)))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(TimeFormatting.clock(item.rawDuration))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                        }
                    }
                }

                Section {
                    if model.orderedTimeBudgetPresets.isEmpty {
                        HStack {
                            Text("No saved presets yet.")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Add Starter Presets") {
                                model.installBuiltInTimeBudgetPresets()
                            }
                            .accessibilityIdentifier("installStarterTimeBudgetsButton")
                        }
                    } else {
                        ForEach(model.orderedTimeBudgetPresets) { preset in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.name)
                                        .font(.headline)
                                    Text(preset.summaryText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Load") {
                                    model.applyTimeBudgetPreset(id: preset.id)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button {
                                    model.openTimeBudgetEditor(existingPresetID: preset.id)
                                } label: {
                                    Image(systemName: "pencil")
                                }
                                .buttonStyle(.borderless)

                                Button(role: .destructive) {
                                    presetPendingDeletion = preset.id
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    HStack {
                        Text("Saved Presets")
                        Spacer()
                        Button("Starters") {
                            model.installBuiltInTimeBudgetPresets()
                        }
                        .font(.caption)
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .navigationTitle("Time Budgets")
        .sheet(item: $editorTarget) { target in
            TimeBudgetPresetEditorSheet(model: model, target: target) {
                editorTarget = nil
            }
        }
        .confirmationDialog(
            "Delete this time budget preset?",
            isPresented: Binding(
                get: { presetPendingDeletion != nil },
                set: { if !$0 { presetPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Preset", role: .destructive) {
                if let id = presetPendingDeletion {
                    model.deleteTimeBudgetPreset(id: id)
                }
                presetPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                presetPendingDeletion = nil
            }
        }
    }

    private func plannerControls(plan: TimeBudgetPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(quickMinuteOptions, id: \.self) { mins in
                    Button("\(mins)m") {
                        model.activeTimeBudgetMinutes = mins
                    }
                    .buttonStyle(.bordered)
                    .tint(model.activeTimeBudgetMinutes == mins ? .accentColor : nil)
                }
                Stepper("\(model.activeTimeBudgetMinutes) min", value: $model.activeTimeBudgetMinutes, in: TimeBudgetPresetLog.minBudgetMinutes...TimeBudgetPresetLog.maxBudgetMinutes, step: 5)
                    .fixedSize()
                Spacer()
                Button {
                    model.openTimeBudgetEditor()
                } label: {
                    Label("Save Preset", systemImage: "bookmark.fill")
                }
                .accessibilityIdentifier("saveTimeBudgetPresetButton")
            }

            HStack(spacing: 10) {
                Picker("Source", selection: $model.activeTimeBudgetSource) {
                    ForEach(TimeBudgetSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .frame(width: 200)

                Picker("Strategy", selection: $model.activeTimeBudgetStrategy) {
                    ForEach(TimeBudgetStrategy.allCases) { strategy in
                        Text(strategy.title).tag(strategy)
                    }
                }
                .frame(width: 150)

                Picker("Flex", selection: $model.activeTimeBudgetOverflowMinutes) {
                    ForEach(overflowOptions, id: \.self) { mins in
                        Text(mins == 0 ? "Exact" : "+\(mins)m").tag(mins)
                    }
                }
                .frame(width: 110)

                Toggle("Use Speed", isOn: $model.activeTimeBudgetUseEffectiveSpeed)
            }

            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: plan.utilizationFraction)
                HStack {
                    Text("Fitted: \(TimeFormatting.clock(plan.totalEffectiveDuration)) / \(TimeFormatting.clock(plan.budgetSeconds)) (\(Int((plan.utilizationFraction * 100).rounded()))%)")
                        .font(.caption.monospacedDigit())
                    if plan.remainingBudgetSeconds > 0 {
                        Text("· \(TimeFormatting.clock(plan.remainingBudgetSeconds)) spare")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if plan.skippedTooLongCount > 0 {
                        Text("· \(plan.skippedTooLongCount) too long")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Add to Up Next") {
                        model.appendTimeBudgetPlanToQueue()
                    }
                    .disabled(plan.items.isEmpty)
                    .accessibilityIdentifier("appendTimeBudgetButton")

                    Button("Play Session") {
                        model.playTimeBudgetPlan()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(plan.items.isEmpty)
                    .accessibilityIdentifier("playTimeBudgetButton")
                }
            }
        }
        .padding(12)
    }

    @ViewBuilder
    private var statusBanner: some View {
        if let error = model.timeBudgetErrorText {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(error)
                    .font(.caption)
                Spacer()
                Button("Dismiss") { model.clearTimeBudgetStatus() }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.red.opacity(0.1))
        } else if let status = model.timeBudgetStatusText {
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(status)
                    .font(.caption)
                Spacer()
                Button("Dismiss") { model.clearTimeBudgetStatus() }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.green.opacity(0.08))
        }
    }
}

struct TimeBudgetPresetEditorSheet: View {
    @ObservedObject var model: PlayerViewModel
    let target: TimeBudgetEditorTarget
    let onDismiss: () -> Void

    @State private var name: String
    @State private var budgetMinutes: Int
    @State private var overflowMinutes: Int
    @State private var source: TimeBudgetSource
    @State private var strategy: TimeBudgetStrategy
    @State private var useEffectiveSpeed: Bool
    @State private var limitMaxTracks: Bool
    @State private var maxTracks: Int

    init(model: PlayerViewModel, target: TimeBudgetEditorTarget, onDismiss: @escaping () -> Void) {
        self.model = model
        self.target = target
        self.onDismiss = onDismiss
        let existing = target.existingPresetID.flatMap { model.timeBudgetPreset(id: $0) }
        _name = State(initialValue: existing?.name ?? "")
        _budgetMinutes = State(initialValue: existing?.budgetMinutes ?? model.activeTimeBudgetMinutes)
        _overflowMinutes = State(initialValue: existing?.overflowMinutes ?? model.activeTimeBudgetOverflowMinutes)
        _source = State(initialValue: existing?.source ?? model.activeTimeBudgetSource)
        _strategy = State(initialValue: existing?.strategy ?? model.activeTimeBudgetStrategy)
        _useEffectiveSpeed = State(initialValue: existing?.useEffectivePlaybackSpeed ?? model.activeTimeBudgetUseEffectiveSpeed)
        _limitMaxTracks = State(initialValue: (existing?.maxTracks ?? model.activeTimeBudgetMaxTracks) != nil)
        _maxTracks = State(initialValue: existing?.maxTracks ?? model.activeTimeBudgetMaxTracks ?? 5)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(target.existingPresetID == nil ? "Save Time Budget Preset" : "Edit Time Budget Preset")
                .font(.headline)

            TextField("Preset name (e.g. Morning Walk 30m)", text: $name)
                .textFieldStyle(.roundedBorder)

            Stepper("Budget: \(budgetMinutes) minutes", value: $budgetMinutes, in: TimeBudgetPresetLog.minBudgetMinutes...TimeBudgetPresetLog.maxBudgetMinutes, step: 5)

            Stepper("Allowed flex: +\(overflowMinutes) minutes", value: $overflowMinutes, in: 0...TimeBudgetPresetLog.maxOverflowMinutes, step: 1)

            Picker("Source", selection: $source) {
                ForEach(TimeBudgetSource.allCases) { item in
                    Text(item.title).tag(item)
                }
            }

            Picker("Strategy", selection: $strategy) {
                ForEach(TimeBudgetStrategy.allCases) { item in
                    Text(item.title).tag(item)
                }
            }

            Toggle("Account for Playback Speed", isOn: $useEffectiveSpeed)

            HStack {
                Toggle("Limit max episodes", isOn: $limitMaxTracks)
                if limitMaxTracks {
                    Stepper("\(maxTracks)", value: $maxTracks, in: 1...TimeBudgetPresetLog.maxTracksLimit)
                }
            }

            if let error = model.timeBudgetErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") { onDismiss() }
                Button(target.existingPresetID == nil ? "Save Preset" : "Update Preset") {
                    let cap = limitMaxTracks ? maxTracks : nil
                    let succeeded: Bool
                    if let existingID = target.existingPresetID {
                        succeeded = model.updateTimeBudgetPreset(
                            id: existingID,
                            name: name,
                            budgetMinutes: budgetMinutes,
                            overflowMinutes: overflowMinutes,
                            source: source,
                            strategy: strategy,
                            useEffectivePlaybackSpeed: useEffectiveSpeed,
                            maxTracks: cap
                        )
                    } else {
                        succeeded = model.createTimeBudgetPreset(
                            name: name,
                            budgetMinutes: budgetMinutes,
                            overflowMinutes: overflowMinutes,
                            source: source,
                            strategy: strategy,
                            useEffectivePlaybackSpeed: useEffectiveSpeed,
                            maxTracks: cap
                        ) != nil
                    }
                    if succeeded {
                        onDismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 440)
    }
}
