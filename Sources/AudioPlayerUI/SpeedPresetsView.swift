import SwiftUI
import AudioPlayerCore

public struct SpeedPresetsView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var newRateText = ""
    @State private var newName = ""
    @State private var editingID: UUID?
    @State private var editRateText = ""
    @State private var editName = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Speed Presets")
                        .font(.title2.weight(.semibold))
                    Text("Save the speeds you use most and apply them from here or the speed menu")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("Now \(SpeedPresetLibrary.rateLabel(model.rate.value))")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("speedPresetsCurrentRateBadge")
            }

            if let warning = model.speedPresetRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissSpeedPresetRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("speedPresetsRecoveryWarning")
            }

            HStack {
                TextField("Speed, e.g. 1.35x", text: $newRateText)
                    .frame(width: 140)
                    .accessibilityIdentifier("speedPresetsRateField")
                TextField("Name (optional)", text: $newName)
                    .accessibilityIdentifier("speedPresetsNameField")
                Button("Add") {
                    if model.addSpeedPreset(rateText: newRateText, name: newName) {
                        newRateText = ""
                        newName = ""
                    }
                }
                .disabled(!model.canAddSpeedPreset)
                .accessibilityIdentifier("speedPresetsAddButton")
                Button("Save Current") {
                    _ = model.saveCurrentRateAsSpeedPreset(name: newName)
                }
                .disabled(!model.canAddSpeedPreset || model.currentRateIsSavedSpeedPreset)
                .accessibilityIdentifier("speedPresetsSaveCurrentButton")
            }

            if model.speedPresets.isEmpty {
                Text("No saved speeds yet. Add a speed or save the current one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("speedPresetsEmptyText")
            } else {
                List {
                    ForEach(model.speedPresets) { preset in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: model.isSpeedPresetApplied(preset) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(model.isSpeedPresetApplied(preset) ? Color.accentColor : Color.secondary)
                                Text(model.speedPresetRowTitle(preset))
                                Spacer()
                                Button("Apply") { _ = model.applySpeedPreset(preset.id) }
                                    .disabled(model.isSpeedPresetApplied(preset))
                                Button("Edit") { beginEditing(preset) }
                                Button {
                                    _ = model.moveSpeedPreset(preset.id, by: -1)
                                } label: {
                                    Image(systemName: "arrow.up")
                                }
                                .disabled(!model.canMoveSpeedPreset(preset.id, by: -1))
                                .help("Move up")
                                Button {
                                    _ = model.moveSpeedPreset(preset.id, by: 1)
                                } label: {
                                    Image(systemName: "arrow.down")
                                }
                                .disabled(!model.canMoveSpeedPreset(preset.id, by: 1))
                                .help("Move down")
                                Button(role: .destructive) {
                                    _ = model.removeSpeedPreset(preset.id)
                                    if editingID == preset.id { editingID = nil }
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .help("Remove")
                            }
                            if editingID == preset.id {
                                HStack {
                                    TextField("Speed", text: $editRateText)
                                        .frame(width: 100)
                                    TextField("Name (optional)", text: $editName)
                                    Button("Save") {
                                        if model.updateSpeedPreset(preset.id, rateText: editRateText, name: editName) {
                                            editingID = nil
                                        }
                                    }
                                    Button("Cancel") { editingID = nil }
                                }
                                .accessibilityIdentifier("speedPresetsEditRow")
                            }
                        }
                        .accessibilityIdentifier("speedPresetRow-\(preset.id.uuidString)")
                    }
                }
                .frame(minHeight: 160, maxHeight: 260)
                .accessibilityIdentifier("speedPresetsList")
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Show saved speeds in the speed menu", isOn: Binding(
                    get: { model.speedPresetLibrary.showsPresetsInSpeedMenu },
                    set: { _ = model.setSpeedPresetsShownInSpeedMenu($0) }
                ))
                Toggle("Use saved speeds for the faster and slower shortcuts", isOn: Binding(
                    get: { model.speedPresetLibrary.usesPresetsForSpeedShortcuts },
                    set: { _ = model.setSpeedPresetsUsedForShortcuts($0) }
                ))
                Text(model.speedPresetShortcutStepsText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("speedPresetsOptions")

            if let error = model.speedPresetErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("speedPresetsError")
            }
            if let status = model.speedPresetStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("speedPresetsStatus")
            }

            Divider()

            HStack {
                Text(model.speedPresetSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Sort by Speed") { _ = model.sortSpeedPresetsByRate() }
                    .disabled(!model.canSortSpeedPresetsByRate)
                    .accessibilityIdentifier("speedPresetsSortButton")
                Button("Remove All") { _ = model.removeAllSpeedPresets() }
                    .disabled(model.speedPresets.isEmpty)
                    .accessibilityIdentifier("speedPresetsRemoveAllButton")
                Button("Reset") { _ = model.resetSpeedPresets() }
                    .accessibilityIdentifier("speedPresetsResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("speedPresetsDoneButton")
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func beginEditing(_ preset: SpeedPreset) {
        editingID = preset.id
        editRateText = preset.rateLabel
        editName = preset.name
    }
}
