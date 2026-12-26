import SwiftUI
import AudioPlayerCore

public struct AudioEQView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void

    @State private var selectedPresetID: UUID = AudioEQPreset.flat.id
    @State private var draftName: String = ""
    @State private var draftBands: [AudioEQBandGain] = AudioEQPreset.flat.bands
    @State private var draftPreampDB: Double = 0
    @State private var draftVoiceBoost: Bool = false
    @State private var draftMonoDownmix: Bool = false
    @State private var draftLoudnessNorm: Bool = false
    @State private var selectedShowKey: String = ""
    @State private var importJSONText: String = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar
            effectiveTrackBanner

            if let errorText = model.audioEQErrorText {
                Text(errorText)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(6)
            }

            if let statusText = model.audioEQStatusText {
                Text(statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 14) {
                presetSidebar
                    .frame(width: 240)
                VStack(alignment: .leading, spacing: 12) {
                    bandEditorBox
                    showAssignmentsBox
                    importExportBox
                }
            }
        }
        .padding(18)
        .frame(minWidth: 820, minHeight: 620)
        .onAppear {
            loadPresetIntoDraft(model.selectedGlobalAudioEQPreset)
            if selectedShowKey.isEmpty, let first = model.audioEQAvailableShows.first {
                selectedShowKey = first.key
            }
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Voice & Audio Equalizer")
                    .font(.title2.bold())
                Text("5-band podcast EQ, voice boost, mono downmix and per-show overrides.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Enable EQ", isOn: Binding(
                get: { model.audioEQPreferences.isEnabled },
                set: { model.setAudioEQEnabled($0) }
            ))
            .toggleStyle(.switch)
            Button("Done") { onClose() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var effectiveTrackBanner: some View {
        let effective = model.effectiveAudioEQForCurrentTrack
        return HStack(spacing: 12) {
            Image(systemName: effective.isActive ? "waveform.badge.mic" : "speaker.slash")
                .foregroundStyle(effective.isActive ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Active Preset: \(effective.preset.name) (\(effective.source.label))")
                    .font(.subheadline.weight(.semibold))
                Text(effective.preset.acousticSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let track = model.currentTrack {
                Text(model.displayTitle(for: track))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)
    }

    private var presetSidebar: some View {
        GroupBox("Presets") {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.allAudioEQPresets) { preset in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                    .font(.subheadline.weight(preset.id == model.audioEQPreferences.globalPresetID ? .semibold : .regular))
                                Text(preset.isBuiltIn ? "Built-in" : "Custom")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if preset.id == model.audioEQPreferences.globalPresetID {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(6)
                        .background(preset.id == selectedPresetID ? Color.accentColor.opacity(0.14) : Color.clear)
                        .cornerRadius(6)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            loadPresetIntoDraft(preset)
                            model.selectGlobalAudioEQPreset(id: preset.id)
                        }
                    }
                }
            }
            .frame(maxHeight: 460)
        }
    }

    private var bandEditorBox: some View {
        let selectedPreset = AudioEQEngine.preset(id: selectedPresetID, in: model.audioEQPreferences)
        let isCustomSelected = selectedPreset?.isBuiltIn == false
        return GroupBox("5-Band Equalizer & Voice Enhancement") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("Custom Preset Name", text: $draftName)
                        .textFieldStyle(.roundedBorder)
                    Button("Save New") {
                        if let created = model.createCustomAudioEQPreset(
                            name: draftName,
                            bands: draftBands,
                            preampDB: draftPreampDB,
                            voiceBoostEnabled: draftVoiceBoost,
                            monoDownmixEnabled: draftMonoDownmix,
                            loudnessNormalizationEnabled: draftLoudnessNorm
                        ) {
                            loadPresetIntoDraft(created)
                        }
                    }
                    if isCustomSelected {
                        Button("Update") {
                            if let updated = model.updateCustomAudioEQPreset(
                                id: selectedPresetID,
                                name: draftName,
                                bands: draftBands,
                                preampDB: draftPreampDB,
                                voiceBoostEnabled: draftVoiceBoost,
                                monoDownmixEnabled: draftMonoDownmix,
                                loudnessNormalizationEnabled: draftLoudnessNorm
                            ) {
                                loadPresetIntoDraft(updated)
                            }
                        }
                        Button("Delete", role: .destructive) {
                            if model.deleteCustomAudioEQPreset(id: selectedPresetID) {
                                loadPresetIntoDraft(model.selectedGlobalAudioEQPreset)
                            }
                        }
                    } else {
                        Button("Duplicate") {
                            let base = selectedPreset?.name ?? "Custom"
                            if let duplicated = model.duplicateAudioEQPreset(id: selectedPresetID, newName: "\(base) Copy") {
                                loadPresetIntoDraft(duplicated)
                            }
                        }
                    }
                }

                ForEach(draftBands.indices, id: \.self) { index in
                    HStack(spacing: 10) {
                        Text(draftBands[index].frequency.label)
                            .font(.caption.monospacedDigit())
                            .frame(width: 56, alignment: .leading)
                        Text(draftBands[index].frequency.roleDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 74, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { draftBands[index].gainDB },
                                set: { draftBands[index].gainDB = AudioEQEngine.clampedGain($0) }
                            ),
                            in: AudioEQEngine.minGainDB...AudioEQEngine.maxGainDB,
                            step: 0.5
                        )
                        Text(AudioEQEngine.formatGain(draftBands[index].gainDB))
                            .font(.caption.monospacedDigit())
                            .frame(width: 60, alignment: .trailing)
                    }
                }

                HStack(spacing: 10) {
                    Text("Preamp")
                        .font(.caption.weight(.semibold))
                        .frame(width: 140, alignment: .leading)
                    Slider(
                        value: $draftPreampDB,
                        in: AudioEQEngine.minGainDB...AudioEQEngine.maxGainDB,
                        step: 0.5
                    )
                    Text(AudioEQEngine.formatGain(draftPreampDB))
                        .font(.caption.monospacedDigit())
                        .frame(width: 60, alignment: .trailing)
                }

                HStack(spacing: 16) {
                    Toggle("Voice Boost", isOn: $draftVoiceBoost)
                    Toggle("Loudness Normalization", isOn: $draftLoudnessNorm)
                    Toggle("Mono Downmix", isOn: $draftMonoDownmix)
                }
                .font(.caption)
            }
            .padding(.vertical, 4)
        }
    }

    private var showAssignmentsBox: some View {
        GroupBox("Per-Show EQ Overrides") {
            VStack(alignment: .leading, spacing: 8) {
                if model.audioEQAvailableShows.isEmpty {
                    Text("Import podcast shows to assign per-show EQ overrides.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 8) {
                        Picker("Show", selection: $selectedShowKey) {
                            ForEach(model.audioEQAvailableShows, id: \.key) { show in
                                Text(show.name).tag(show.key)
                            }
                        }
                        .labelsHidden()
                        Button("Assign Selected Preset") {
                            let showName = model.audioEQAvailableShows.first(where: { $0.key == selectedShowKey })?.name ?? selectedShowKey
                            model.assignAudioEQPreset(selectedPresetID, toShowKey: selectedShowKey, showName: showName)
                        }
                    }
                }

                if !model.audioEQPreferences.showAssignments.isEmpty {
                    ForEach(model.audioEQPreferences.showAssignments) { assignment in
                        HStack {
                            Text(assignment.showName)
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text(AudioEQEngine.preset(id: assignment.presetID, in: model.audioEQPreferences)?.name ?? "Flat")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("Clear") {
                                model.clearAudioEQPreset(forShowKey: assignment.showKey)
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var importExportBox: some View {
        GroupBox("Backup & Share Custom Presets") {
            HStack(spacing: 8) {
                TextField("Paste custom presets JSON...", text: $importJSONText)
                    .textFieldStyle(.roundedBorder)
                Button("Import JSON") {
                    if model.importCustomAudioEQPresetsJSON(importJSONText) > 0 {
                        importJSONText = ""
                    }
                }
                Button("Copy Custom JSON") {
                    model.copyCustomAudioEQPresetsJSON()
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func loadPresetIntoDraft(_ preset: AudioEQPreset) {
        selectedPresetID = preset.id
        draftName = preset.name
        draftBands = AudioEQEngine.canonicalBands(from: preset.bands)
        draftPreampDB = preset.preampDB
        draftVoiceBoost = preset.voiceBoostEnabled
        draftMonoDownmix = preset.monoDownmixEnabled
        draftLoudnessNorm = preset.loudnessNormalizationEnabled
    }
}
