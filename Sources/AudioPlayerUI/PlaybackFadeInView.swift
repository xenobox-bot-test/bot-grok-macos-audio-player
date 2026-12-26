import SwiftUI
import AudioPlayerCore

public struct PlaybackFadeInView: View {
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
                    Text("Playback Fade-In")
                        .font(.title2.weight(.semibold))
                    Text("Ease the volume up gently each time playback starts")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.playbackFadeInLiveStateText)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.controller.isPlaybackFadingIn ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("playbackFadeInStateBadge")
            }

            if let warning = model.playbackFadeInRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissPlaybackFadeInRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("playbackFadeInRecoveryWarning")
            }

            Toggle("Fade in when playback starts", isOn: Binding(
                get: { model.isPlaybackFadeInEnabled },
                set: { _ = model.setPlaybackFadeInEnabled($0) }
            ))
            .toggleStyle(.switch)
            .accessibilityIdentifier("playbackFadeInEnableToggle")

            VStack(alignment: .leading, spacing: 6) {
                Text("Fade length")
                    .font(.headline)
                Picker("Fade length", selection: Binding(
                    get: { model.playbackFadeInSettings.duration },
                    set: { _ = model.setPlaybackFadeInDuration($0) }
                )) {
                    ForEach(PlaybackFadeInDuration.allCases) { duration in
                        Text(duration.title).tag(duration)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("playbackFadeInDurationPicker")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Start volume")
                    .font(.headline)
                Picker("Start volume", selection: Binding(
                    get: { model.playbackFadeInSettings.startLevel },
                    set: { _ = model.setPlaybackFadeInStartLevel($0) }
                )) {
                    ForEach(PlaybackFadeInStartLevel.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("playbackFadeInStartLevelPicker")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Apply fade-in")
                    .font(.headline)
                Picker("Apply fade-in", selection: Binding(
                    get: { model.playbackFadeInSettings.trigger },
                    set: { _ = model.setPlaybackFadeInTrigger($0) }
                )) {
                    ForEach(PlaybackFadeInTrigger.allCases) { trigger in
                        Text(trigger.title).tag(trigger)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .accessibilityIdentifier("playbackFadeInTriggerPicker")
            }

            ProgressView(value: Double(model.playbackFadeInGainPercent), total: 100) {
                Text("Current output level: \(model.playbackFadeInGainPercent)%")
                    .font(.caption)
            }
            .accessibilityIdentifier("playbackFadeInProgress")

            if let status = model.playbackFadeInStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("playbackFadeInStatus")
            }

            Divider()

            HStack {
                Text(model.playbackFadeInSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { _ = model.resetPlaybackFadeInSettings() }
                    .accessibilityIdentifier("playbackFadeInResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("playbackFadeInDoneButton")
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
