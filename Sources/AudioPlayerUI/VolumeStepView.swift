import SwiftUI
import AudioPlayerCore

public struct VolumeStepView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var customStepText = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Volume Step")
                        .font(.title2.weight(.semibold))
                    Text("Choose how far the volume keys and buttons move the volume")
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
                    .accessibilityIdentifier("volumeStepCurrentVolume")
            }

            if let warning = model.volumeStepRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissVolumeStepRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("volumeStepRecoveryWarning")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Step size")
                    .font(.headline)
                Picker("Step size", selection: Binding(
                    get: { model.volumeStepSettings.stepSize },
                    set: { _ = model.setVolumeStepSize($0) }
                )) {
                    ForEach(VolumeStepSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("volumeStepSizePicker")

                HStack {
                    TextField("Custom step, for example 10", text: $customStepText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { applyCustomStep() }
                        .accessibilityIdentifier("volumeStepCustomField")
                    Button("Apply") { applyCustomStep() }
                        .accessibilityIdentifier("volumeStepCustomApplyButton")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Land on multiples of the step", isOn: Binding(
                    get: { model.volumeStepSettings.stopsAtStepGrid },
                    set: { _ = model.setVolumeStepLandsOnGrid($0) }
                ))
                Toggle("Snap the volume slider to the step", isOn: Binding(
                    get: { model.volumeStepSettings.snapsSliderToStep },
                    set: { _ = model.setVolumeSliderSnapsToStep($0) }
                ))
                Toggle("Volume up unmutes", isOn: Binding(
                    get: { model.volumeStepSettings.unmutesOnVolumeUp },
                    set: { _ = model.setVolumeUpUnmutes($0) }
                ))
            }
            .accessibilityIdentifier("volumeStepOptions")

            HStack(spacing: 10) {
                Button {
                    _ = model.decreaseVolume()
                } label: {
                    Label("Volume Down", systemImage: "speaker.minus")
                }
                .accessibilityIdentifier("volumeStepDownButton")
                Button {
                    _ = model.increaseVolume()
                } label: {
                    Label("Volume Up", systemImage: "speaker.plus")
                }
                .accessibilityIdentifier("volumeStepUpButton")
                Spacer()
                Button("Snap Volume to Step") { _ = model.snapVolumeToStep() }
                    .disabled(!model.canSnapVolumeToStep)
                    .accessibilityIdentifier("volumeStepSnapButton")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(model.volumeStepUpPreviewText)
                Text(model.volumeStepDownPreviewText)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("volumeStepPreview")

            if let error = model.volumeStepErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("volumeStepError")
            }
            if let status = model.volumeStepStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("volumeStepStatus")
            }

            Divider()

            HStack {
                Text(model.volumeStepSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { _ = model.resetVolumeStepSettings() }
                    .accessibilityIdentifier("volumeStepResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("volumeStepDoneButton")
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func applyCustomStep() {
        if model.setVolumeStepSize(percentText: customStepText) {
            customStepText = ""
        }
    }
}
