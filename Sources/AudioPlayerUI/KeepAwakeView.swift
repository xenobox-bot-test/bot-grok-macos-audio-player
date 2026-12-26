import SwiftUI
import AudioPlayerCore

public struct KeepAwakeView: View {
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
                    Text("Keep Awake")
                        .font(.title2.weight(.semibold))
                    Text("Stop the Mac from sleeping while you listen")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.isKeepAwakeHolding ? "Holding" : (model.isKeepAwakeEnabled ? "Ready" : "Off"))
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.isKeepAwakeHolding ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("keepAwakeStateBadge")
            }

            if let warning = model.keepAwakeRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissKeepAwakeRecoveryWarning() }
                        .accessibilityIdentifier("keepAwakeDismissWarningButton")
                }
                .accessibilityIdentifier("keepAwakeRecoveryWarning")
            }

            Picker("Mode", selection: Binding(
                get: { model.keepAwakeSettings.mode },
                set: { model.setKeepAwakeMode($0) }
            )) {
                ForEach(KeepAwakeMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("keepAwakeModePicker")

            Picker("Keep Awake", selection: Binding(
                get: { model.keepAwakeSettings.target },
                set: { model.setKeepAwakeTarget($0) }
            )) {
                ForEach(KeepAwakeTarget.allCases) { target in
                    Text(target.title).tag(target)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!model.isKeepAwakeEnabled)
            .accessibilityIdentifier("keepAwakeTargetPicker")

            VStack(alignment: .leading, spacing: 6) {
                Text("Keep holding after playback stops")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(KeepAwakeSettings.gracePresets, id: \.self) { seconds in
                        Button(model.keepAwakeGraceLabel(seconds)) {
                            model.setKeepAwakeGraceSeconds(seconds)
                        }
                        .buttonStyle(.bordered)
                        .tint(abs(model.keepAwakeSettings.graceSeconds - seconds) < 0.001 ? Color.accentColor : nil)
                        .accessibilityIdentifier("keepAwakeGracePreset-\(Int(seconds))")
                    }
                }
            }

            Toggle("Only for podcasts", isOn: Binding(
                get: { model.keepAwakeSettings.podcastsOnly },
                set: { model.setKeepAwakePodcastsOnly($0) }
            ))
            .disabled(!model.isKeepAwakeEnabled)
            .accessibilityIdentifier("keepAwakePodcastsOnlyToggle")

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text(model.keepAwakeStatusSummaryText)
                    .font(.callout)
                    .accessibilityIdentifier("keepAwakeStatusSummary")
                Text(model.keepAwakeSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("keepAwakeSettingsSummary")
                if let status = model.keepAwakeStatusText {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("keepAwakeStatusText")
                }
                if let error = model.keepAwakeErrorText {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("keepAwakeErrorText")
                }
            }

            HStack {
                Button("Release Now") { model.releaseKeepAwakeNow() }
                    .disabled(!model.isKeepAwakeHolding)
                    .accessibilityIdentifier("keepAwakeReleaseButton")
                Button("Reset") { model.resetKeepAwakeSettings() }
                    .accessibilityIdentifier("keepAwakeResetButton")
                Spacer()
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("keepAwakeDoneButton")
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
