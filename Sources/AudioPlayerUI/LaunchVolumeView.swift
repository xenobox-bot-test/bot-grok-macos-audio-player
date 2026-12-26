import SwiftUI
import AudioPlayerCore

public struct LaunchVolumeView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var fixedPercentText = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Launch Volume")
                        .font(.title2.weight(.semibold))
                    Text("Decide how loud playback starts the next time the app opens")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.volumePercentLabel)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("launchVolumeCurrentVolume")
            }

            if let warning = model.launchVolumeRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissLaunchVolumeRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("launchVolumeRecoveryWarning")
            }

            Picker("When the app opens", selection: Binding(
                get: { model.launchVolumeSettings.mode },
                set: { _ = model.setLaunchVolumeMode($0) }
            )) {
                ForEach(LaunchVolumeMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.radioGroup)
            .accessibilityIdentifier("launchVolumeModePicker")

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Fixed volume")
                    Spacer()
                    Text("\(model.launchVolumeFixedPercent)%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(model.launchVolumeSettings.fixedLevel) },
                        set: { _ = model.setLaunchVolumeFixedLevel(Float($0)) }
                    ),
                    in: 0...1
                )
                .accessibilityIdentifier("launchVolumeFixedSlider")
                HStack {
                    TextField("Fixed volume percent", text: $fixedPercentText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { applyFixedText() }
                        .accessibilityIdentifier("launchVolumeFixedField")
                    Button("Set") { applyFixedText() }
                        .accessibilityIdentifier("launchVolumeFixedSetButton")
                    Button("Use Current Volume") { _ = model.useCurrentVolumeAsLaunchVolume() }
                        .accessibilityIdentifier("launchVolumeUseCurrentButton")
                }
            }
            .disabled(model.launchVolumeSettings.mode == .rememberLast || model.launchVolumeSettings.mode == .capLast)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Volume limit")
                    Spacer()
                    Text("\(model.launchVolumeMaximumPercent)%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(model.launchVolumeSettings.maximumLevel) },
                        set: { _ = model.setLaunchVolumeMaximumLevel(Float($0)) }
                    ),
                    in: 0...1
                )
                .disabled(model.launchVolumeSettings.mode != .capLast)
                .accessibilityIdentifier("launchVolumeLimitSlider")
            }

            Toggle("Keep remembered show volumes at launch", isOn: Binding(
                get: { model.launchVolumeSettings.respectsShowVolume },
                set: { _ = model.setLaunchVolumeRespectsShowVolume($0) }
            ))
            .accessibilityIdentifier("launchVolumeShowVolumeToggle")

            Text(model.launchVolumePreviewText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("launchVolumePreview")

            if let applied = model.launchVolumeAppliedText {
                Text(applied)
                    .font(.caption)
                    .accessibilityIdentifier("launchVolumeApplied")
            }
            if let error = model.launchVolumeErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("launchVolumeError")
            }
            if let status = model.launchVolumeStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("launchVolumeStatus")
            }

            Divider()

            HStack {
                Text(model.launchVolumeSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Apply Now") { _ = model.applyLaunchVolumeNow() }
                    .accessibilityIdentifier("launchVolumeApplyNowButton")
                Button("Reset") { _ = model.resetLaunchVolumeSettings() }
                    .accessibilityIdentifier("launchVolumeResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("launchVolumeDoneButton")
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func applyFixedText() {
        if model.setLaunchVolumeFixedLevel(percentText: fixedPercentText) {
            fixedPercentText = ""
        }
    }
}
