import SwiftUI
import AudioPlayerCore

public struct PreviousTrackRestartView: View {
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
                    Text("Previous Restart")
                        .font(.title2.weight(.semibold))
                    Text("Choose what the Previous button does partway into a track")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.isPreviousTrackRestartEnabled ? "On" : "Off")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.isPreviousTrackRestartEnabled ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("previousTrackRestartStateBadge")
            }

            if let warning = model.previousTrackRestartRecoveryWarningText {
                HStack {
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissPreviousTrackRestartRecoveryWarning() }
                }
                .accessibilityIdentifier("previousTrackRestartRecoveryWarning")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Previous restarts the current track")
                    .font(.headline)
                Picker("Previous restarts the current track", selection: Binding(
                    get: { model.previousTrackRestartSettings.threshold },
                    set: { _ = model.setPreviousTrackRestartThreshold($0) }
                )) {
                    ForEach(model.previousTrackRestartThresholdChoices) { threshold in
                        Text(threshold.title).tag(threshold)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("previousTrackRestartThresholdPicker")
            }

            Text(model.previousTrackRestartPreviewText)
                .font(.callout)
                .accessibilityIdentifier("previousTrackRestartPreview")

            Text("Press Previous again right after a restart to go to the previous track. The position before the restart is kept for Back to previous position.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if let status = model.previousTrackRestartStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("previousTrackRestartStatus")
            }

            Divider()

            HStack {
                Text(model.previousTrackRestartSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { _ = model.resetPreviousTrackRestartSettings() }
                    .accessibilityIdentifier("previousTrackRestartResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("previousTrackRestartDoneButton")
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

public struct PreviousTrackRestartMenuContent: View {
    @ObservedObject var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        ForEach(model.previousTrackRestartThresholdChoices) { threshold in
            Button {
                _ = model.setPreviousTrackRestartThreshold(threshold)
            } label: {
                if model.previousTrackRestartSettings.threshold == threshold {
                    Label(threshold == .off ? "Previous Restart Off" : "Previous Restarts \(threshold.title)", systemImage: "checkmark")
                } else {
                    Text(threshold == .off ? "Previous Restart Off" : "Previous Restarts \(threshold.title)")
                }
            }
        }
        Divider()
        Button("Previous Restart Settings…") { model.presentPreviousTrackRestart() }
    }
}
