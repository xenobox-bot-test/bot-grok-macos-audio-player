import SwiftUI
import AudioPlayerCore

public struct SpeedTrainerView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    private let startRateOptions: [Float] = [0.75, 1.0, 1.1, 1.2, 1.25, 1.5]
    private let targetRateOptions: [Float] = [1.25, 1.5, 1.75, 2.0]
    private let stepIncrementOptions: [Float] = [0.05, 0.1, 0.15, 0.25]
    private let stepIntervalOptions: [Int] = [1, 5, 10, 15, 20, 30]

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Gradual Speed Trainer")
                        .font(.title2.bold())
                    Text("Ease into faster podcast listening by stepping speed up over time")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeSpeedTrainerButton")
            }

            if let warning = model.speedTrainerRecoveryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissSpeedTrainerRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            GroupBox("Progress") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Toggle("Enable Speed Trainer", isOn: Binding(
                            get: { model.speedTrainerState.isEnabled },
                            set: { model.setSpeedTrainerEnabled($0) }
                        ))
                        .accessibilityIdentifier("speedTrainerEnableToggle")
                        Spacer()
                        Text(model.speedTrainerProgressText)
                            .font(.subheadline.monospacedDigit())
                            .accessibilityIdentifier("speedTrainerProgressText")
                    }
                    ProgressView(value: model.speedTrainerState.progressFraction)
                    HStack {
                        Text(model.speedTrainerNextStepText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Trained: \(SpeedTrainerEngine.formatDuration(model.speedTrainerState.totalTrainedSeconds))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)
            }

            GroupBox("Ramp Settings") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Picker("Start Speed", selection: Binding(
                            get: { model.speedTrainerState.startRate },
                            set: { newStart in
                                _ = model.configureSpeedTrainer(
                                    startRate: newStart,
                                    targetRate: model.speedTrainerState.targetRate,
                                    stepIncrement: model.speedTrainerState.stepIncrement,
                                    stepIntervalMinutes: model.speedTrainerState.stepIntervalMinutes
                                )
                            }
                        )) {
                            ForEach(startRateOptions, id: \.self) { rate in
                                Text(SpeedTrainerEngine.formatRate(rate)).tag(rate)
                            }
                        }

                        Picker("Target Speed", selection: Binding(
                            get: { model.speedTrainerState.targetRate },
                            set: { newTarget in
                                _ = model.configureSpeedTrainer(
                                    startRate: model.speedTrainerState.startRate,
                                    targetRate: newTarget,
                                    stepIncrement: model.speedTrainerState.stepIncrement,
                                    stepIntervalMinutes: model.speedTrainerState.stepIntervalMinutes
                                )
                            }
                        )) {
                            ForEach(targetRateOptions, id: \.self) { rate in
                                Text(SpeedTrainerEngine.formatRate(rate)).tag(rate)
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        Picker("Step Size", selection: Binding(
                            get: { model.speedTrainerState.stepIncrement },
                            set: { newStep in
                                _ = model.configureSpeedTrainer(
                                    startRate: model.speedTrainerState.startRate,
                                    targetRate: model.speedTrainerState.targetRate,
                                    stepIncrement: newStep,
                                    stepIntervalMinutes: model.speedTrainerState.stepIntervalMinutes
                                )
                            }
                        )) {
                            ForEach(stepIncrementOptions, id: \.self) { step in
                                Text("+\(SpeedTrainerEngine.formatRate(step))").tag(step)
                            }
                        }

                        Picker("Every", selection: Binding(
                            get: { model.speedTrainerState.stepIntervalMinutes },
                            set: { newInterval in
                                _ = model.configureSpeedTrainer(
                                    startRate: model.speedTrainerState.startRate,
                                    targetRate: model.speedTrainerState.targetRate,
                                    stepIncrement: model.speedTrainerState.stepIncrement,
                                    stepIntervalMinutes: newInterval
                                )
                            }
                        )) {
                            ForEach(stepIntervalOptions, id: \.self) { mins in
                                Text("\(mins) min").tag(mins)
                            }
                        }
                    }

                    HStack {
                        Toggle("Pause trainer if I change speed manually", isOn: Binding(
                            get: { model.speedTrainerState.pausesOnManualRateChange },
                            set: { model.setSpeedTrainerPausesOnManualRateChange($0) }
                        ))
                        Spacer()
                        Button("Reset Progress") {
                            model.resetSpeedTrainerProgress()
                        }
                        .accessibilityIdentifier("resetSpeedTrainerButton")
                    }
                }
                .padding(.top, 4)
            }

            if let error = model.speedTrainerErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("speedTrainerErrorText")
            } else if let status = model.speedTrainerStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("speedTrainerStatusText")
            }

            if !model.speedTrainerState.milestones.isEmpty {
                GroupBox("Recent Milestones") {
                    List(Array(model.speedTrainerState.milestones.reversed())) { milestone in
                        HStack {
                            Text("Reached \(SpeedTrainerEngine.formatRate(milestone.reachedRate))")
                                .font(.subheadline)
                            Spacer()
                            Text("after \(SpeedTrainerEngine.formatDuration(milestone.totalTrainedSeconds))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listStyle(.inset)
                    .frame(minHeight: 90, maxHeight: 140)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 540, minHeight: 420)
        .accessibilityIdentifier("speedTrainerSheet")
    }
}
