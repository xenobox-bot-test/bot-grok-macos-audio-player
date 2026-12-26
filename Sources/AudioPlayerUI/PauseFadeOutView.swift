import SwiftUI
import AudioPlayerCore

public struct PauseFadeOutView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pause Fade-Out")
                        .font(.title2.weight(.semibold))
                    Text("Ease the volume down before playback pauses")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.pauseFadeOutLiveStateText)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.isPauseFadingOut ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("pauseFadeOutStateBadge")
            }

            if let warning = model.pauseFadeOutRecoveryWarningText {
                HStack {
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissPauseFadeOutRecoveryWarning() }
                }
                .accessibilityIdentifier("pauseFadeOutRecoveryWarning")
            }

            Toggle("Fade out when pausing", isOn: Binding(
                get: { model.isPauseFadeOutEnabled },
                set: { _ = model.setPauseFadeOutEnabled($0) }
            ))
            .accessibilityIdentifier("pauseFadeOutEnableToggle")

            VStack(alignment: .leading, spacing: 6) {
                Text("Fade-out length")
                    .font(.headline)
                Picker("Fade-out length", selection: Binding(
                    get: { model.pauseFadeOutSettings.duration },
                    set: { _ = model.setPauseFadeOutDuration($0) }
                )) {
                    ForEach(model.pauseFadeOutDurationChoices) { duration in
                        Text(duration.title).tag(duration)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(!model.isPauseFadeOutEnabled)
                .accessibilityIdentifier("pauseFadeOutDurationPicker")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("When pause is pressed again during the fade")
                    .font(.headline)
                Picker("When pause is pressed again during the fade", selection: Binding(
                    get: { model.pauseFadeOutSettings.secondPress },
                    set: { _ = model.setPauseFadeOutSecondPress($0) }
                )) {
                    ForEach(model.pauseFadeOutSecondPressChoices) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .disabled(!model.isPauseFadeOutEnabled)
                .accessibilityIdentifier("pauseFadeOutSecondPressPicker")
            }

            ProgressView(value: Double(model.pauseFadeOutGainPercent), total: 100) {
                Text("Current output level: \(model.pauseFadeOutGainPercent)%")
                    .font(.caption)
            }
            .accessibilityIdentifier("pauseFadeOutProgress")

            if model.isPauseFadingOut {
                HStack {
                    Button("Pause Now") { _ = model.pauseNowEndingPauseFadeOut() }
                        .accessibilityIdentifier("pauseFadeOutPauseNowButton")
                    Button("Keep Playing") { _ = model.keepPlayingEndingPauseFadeOut() }
                        .accessibilityIdentifier("pauseFadeOutKeepPlayingButton")
                }
            }

            if let status = model.pauseFadeOutStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("pauseFadeOutStatus")
            }

            Text("Sleep timers, track gaps and output disconnects still pause right away.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Divider()

            HStack {
                Text(model.pauseFadeOutSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { _ = model.resetPauseFadeOutSettings() }
                    .accessibilityIdentifier("pauseFadeOutResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("pauseFadeOutDoneButton")
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
