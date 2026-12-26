import SwiftUI
import AudioPlayerCore

public struct TrackGapView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var customSecondsText = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Track Gap")
                        .font(.title2.weight(.semibold))
                    Text("Add a short pause before the next track starts automatically")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.isTrackGapEnabled ? "On" : "Off")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.isTrackGapEnabled ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("trackGapStateBadge")
            }

            if let warning = model.trackGapRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissTrackGapRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("trackGapRecoveryWarning")
            }

            Toggle("Pause between tracks", isOn: Binding(
                get: { model.isTrackGapEnabled },
                set: { _ = model.setTrackGapEnabled($0) }
            ))
            .toggleStyle(.switch)
            .accessibilityIdentifier("trackGapEnableToggle")

            VStack(alignment: .leading, spacing: 6) {
                Text("Pause length: \(model.trackGapSecondsText)")
                    .font(.caption)
                HStack {
                    ForEach(TrackGapSettings.presets, id: \.self) { seconds in
                        Button(TrackGapPlanner.secondsText(seconds)) { _ = model.setTrackGapSeconds(seconds) }
                            .buttonStyle(.bordered)
                            .tint(model.trackGapSettings.seconds == seconds ? Color.accentColor : nil)
                    }
                }
                .accessibilityIdentifier("trackGapPresetButtons")
                HStack {
                    TextField("Custom seconds", text: $customSecondsText)
                        .frame(width: 140)
                        .accessibilityIdentifier("trackGapCustomSecondsField")
                    Button("Set") {
                        if model.setTrackGapSeconds(text: customSecondsText) {
                            customSecondsText = ""
                        }
                    }
                    .accessibilityIdentifier("trackGapCustomSecondsButton")
                }
            }

            Picker("Applies to", selection: Binding(
                get: { model.trackGapSettings.scope },
                set: { _ = model.setTrackGapScope($0) }
            )) {
                ForEach(TrackGapScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("trackGapScopePicker")

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Also pause before a repeated track starts again", isOn: Binding(
                    get: { model.trackGapSettings.appliesToRepeatedTrack },
                    set: { _ = model.setTrackGapAppliesToRepeatedTrack($0) }
                ))
                Toggle("Show the countdown while waiting", isOn: Binding(
                    get: { model.trackGapSettings.showsCountdown },
                    set: { _ = model.setTrackGapShowsCountdown($0) }
                ))
            }
            .accessibilityIdentifier("trackGapOptions")

            VStack(alignment: .leading, spacing: 4) {
                Label(model.trackGapPreviewText, systemImage: "timer")
                if let countdown = model.trackGapCountdownText {
                    Label(countdown, systemImage: "hourglass")
                        .accessibilityIdentifier("trackGapCountdown")
                }
                if model.trackGapHeldCount > 0 {
                    Text("Paused between tracks \(model.trackGapHeldCount) \(model.trackGapHeldCount == 1 ? "time" : "times")")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("trackGapPreview")

            if let error = model.trackGapErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("trackGapError")
            }
            if let status = model.trackGapStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("trackGapStatus")
            }

            Divider()

            HStack {
                Text(model.trackGapSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Start Next Track Now") { _ = model.startNextTrackNow() }
                    .disabled(!model.isTrackGapHolding)
                    .accessibilityIdentifier("trackGapStartNowButton")
                Button("Reset") { _ = model.resetTrackGapSettings() }
                    .accessibilityIdentifier("trackGapResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("trackGapDoneButton")
            }
        }
        .padding(20)
        .frame(width: 540)
    }
}
