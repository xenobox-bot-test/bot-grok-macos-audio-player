import SwiftUI
import AudioPlayerCore

public struct AmbientSoundView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var presetNameDraft = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ambient Soundscapes")
                        .font(.title2.weight(.semibold))
                    Text("Layer subtle background sound behind podcasts and audio")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.ambientSoundLiveStateText)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.isAmbientSoundAudible ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("ambientSoundStateBadge")
                Toggle("Enable", isOn: Binding(
                    get: { model.isAmbientSoundEnabled },
                    set: { _ = model.setAmbientSoundEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityIdentifier("ambientSoundEnableToggle")
            }

            if let warning = model.ambientSoundRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissAmbientSoundRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(AmbientSoundscape.allCases) { soundscape in
                    soundscapeCard(soundscape)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Background Volume")
                        .font(.headline)
                    Spacer()
                    Text(model.ambientSoundVolumePercentText)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill")
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { Double(model.ambientSoundSettings.volume) },
                            set: { _ = model.setAmbientSoundVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .accessibilityIdentifier("ambientSoundVolumeSlider")
                    Image(systemName: "speaker.wave.3.fill")
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    ForEach([10, 20, 35, 50], id: \.self) { percent in
                        Button("\(percent)%") {
                            _ = model.setAmbientSoundVolume(Float(percent) / 100.0)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Play only while audio is playing", isOn: Binding(
                    get: { model.ambientSoundSettings.playOnlyDuringPlayback },
                    set: { _ = model.setAmbientPlayOnlyDuringPlayback($0) }
                ))
                Toggle("Fade out with sleep timer", isOn: Binding(
                    get: { model.ambientSoundSettings.fadeWithSleepTimer },
                    set: { _ = model.setAmbientFadeWithSleepTimer($0) }
                ))
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Presets")
                    .font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(model.allAmbientPresets) { preset in
                            HStack(spacing: 4) {
                                Button {
                                    _ = model.applyAmbientPreset(preset)
                                } label: {
                                    Label(preset.name, systemImage: preset.soundscape.symbolName)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                if !preset.isBuiltIn {
                                    Button {
                                        _ = model.deleteAmbientPreset(id: preset.id)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Delete \(preset.name)")
                                }
                            }
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("Save current mix as preset...", text: $presetNameDraft)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("ambientPresetNameField")
                    Button("Save Preset") {
                        if model.saveAmbientPreset(named: presetNameDraft) {
                            presetNameDraft = ""
                        }
                    }
                    .disabled(presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("ambientSavePresetButton")
                }
            }

            if let error = model.ambientSoundErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let status = model.ambientSoundStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Reset Defaults") { model.resetAmbientSoundSettings() }
                    .buttonStyle(.bordered)
                Spacer()
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 520)
    }

    private func soundscapeCard(_ soundscape: AmbientSoundscape) -> some View {
        let selected = model.ambientSoundSettings.selectedSoundscape == soundscape
        return Button {
            _ = model.selectAmbientSoundscape(soundscape)
            if !model.isAmbientSoundEnabled {
                _ = model.setAmbientSoundEnabled(true)
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: soundscape.symbolName)
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(soundscape.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(soundscape.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.08))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ambientSoundscape_\(soundscape.rawValue)")
    }
}

public struct AmbientSoundCommands: Commands {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(model.ambientSoundToggleTitle) { _ = model.toggleAmbientSound() }
                .keyboardShortcut("b", modifiers: [.command, .option])
        }
    }
}
