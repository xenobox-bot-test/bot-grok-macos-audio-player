import SwiftUI
import AudioPlayerCore

public struct MiniPlayerShowPreferencesView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.miniPlayerShowPreferencesTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .accessibilityIdentifier("miniPlayerShowPreferencesTitle")
                Spacer(minLength: 8)
                Button(MiniPlayerShowPreferencesText.rememberCurrentTitle) {
                    _ = model.rememberCurrentSettingsForMiniPlayerShowPreferences()
                }
                .controlSize(.small)
                .disabled(!model.canRememberCurrentSettingsForMiniPlayerShowPreferences)
                .accessibilityIdentifier("miniPlayerShowPreferencesRememberCurrentButton")
                Button(MiniPlayerShowPreferencesText.resetAllTitle, role: .destructive) {
                    _ = model.resetMiniPlayerShowPreferences()
                }
                .controlSize(.small)
                .disabled(!model.canResetMiniPlayerShowPreferences)
                .accessibilityIdentifier("miniPlayerShowPreferencesResetAllButton")
            }
            Text(model.miniPlayerShowPreferencesSummaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("miniPlayerShowPreferencesSummary")
            if let unavailable = model.miniPlayerShowPreferencesUnavailableText {
                Text(unavailable)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerShowPreferencesUnavailable")
            } else {
                preferenceRow(MiniPlayerShowPreferencesText.speedTitle, detail: model.miniPlayerShowPreferencesSpeedText, identifier: "miniPlayerShowPreferencesSpeedText") {
                    ForEach(model.miniPlayerShowPreferencesSpeedPresets, id: \.self) { preset in
                        presetButton(
                            model.miniPlayerShowPreferencesSpeedTitle(preset),
                            selected: model.isMiniPlayerShowPreferencesSpeedSelected(preset),
                            identifier: "miniPlayerShowPreferencesSpeedPreset"
                        ) {
                            _ = model.chooseMiniPlayerShowPreferencesSpeed(preset)
                        }
                    }
                    defaultButton(enabled: model.canUseDefaultSpeedForMiniPlayerShowPreferences, identifier: "miniPlayerShowPreferencesSpeedDefaultButton") {
                        _ = model.useDefaultSpeedForMiniPlayerShowPreferences()
                    }
                }
                preferenceRow(MiniPlayerShowPreferencesText.introTitle, detail: model.miniPlayerShowPreferencesTrimText, identifier: "miniPlayerShowPreferencesTrimText") {
                    ForEach(model.miniPlayerShowPreferencesTrimPresets, id: \.self) { seconds in
                        presetButton(
                            model.miniPlayerShowPreferencesTrimTitle(seconds),
                            selected: model.isMiniPlayerShowPreferencesIntroSelected(seconds),
                            identifier: "miniPlayerShowPreferencesIntroPreset"
                        ) {
                            _ = model.setMiniPlayerShowPreferencesIntro(seconds)
                        }
                    }
                }
                preferenceRow(MiniPlayerShowPreferencesText.outroTitle, detail: nil, identifier: nil) {
                    ForEach(model.miniPlayerShowPreferencesTrimPresets, id: \.self) { seconds in
                        presetButton(
                            model.miniPlayerShowPreferencesTrimTitle(seconds),
                            selected: model.isMiniPlayerShowPreferencesOutroSelected(seconds),
                            identifier: "miniPlayerShowPreferencesOutroPreset"
                        ) {
                            _ = model.setMiniPlayerShowPreferencesOutro(seconds)
                        }
                    }
                }
                preferenceRow(MiniPlayerShowPreferencesText.silenceTitle, detail: model.miniPlayerShowPreferencesSilenceText, identifier: "miniPlayerShowPreferencesSilenceText") {
                    presetButton(MiniPlayerShowPreferencesText.silenceOnTitle, selected: model.miniPlayerShowPreferencesSilenceEnabled, identifier: "miniPlayerShowPreferencesSilenceOnButton") {
                        _ = model.setMiniPlayerShowPreferencesSilence(true)
                    }
                    presetButton(MiniPlayerShowPreferencesText.silenceOffTitle, selected: !model.miniPlayerShowPreferencesSilenceEnabled, identifier: "miniPlayerShowPreferencesSilenceOffButton") {
                        _ = model.setMiniPlayerShowPreferencesSilence(false)
                    }
                    defaultButton(enabled: model.canUseDefaultSilenceForMiniPlayerShowPreferences, identifier: "miniPlayerShowPreferencesSilenceDefaultButton") {
                        _ = model.useDefaultSilenceForMiniPlayerShowPreferences()
                    }
                }
                preferenceRow(MiniPlayerShowPreferencesText.backwardTitle, detail: model.miniPlayerShowPreferencesSkipIntervalsText, identifier: "miniPlayerShowPreferencesSkipText") {
                    ForEach(model.miniPlayerShowPreferencesSkipPresets, id: \.self) { seconds in
                        presetButton(
                            SkipInterval.label(for: seconds),
                            selected: model.isMiniPlayerShowPreferencesBackwardSkipSelected(seconds),
                            identifier: "miniPlayerShowPreferencesBackwardPreset"
                        ) {
                            _ = model.setMiniPlayerShowPreferencesBackwardSkip(seconds)
                        }
                    }
                }
                preferenceRow(MiniPlayerShowPreferencesText.forwardTitle, detail: nil, identifier: nil) {
                    ForEach(model.miniPlayerShowPreferencesSkipPresets, id: \.self) { seconds in
                        presetButton(
                            SkipInterval.label(for: seconds),
                            selected: model.isMiniPlayerShowPreferencesForwardSkipSelected(seconds),
                            identifier: "miniPlayerShowPreferencesForwardPreset"
                        ) {
                            _ = model.setMiniPlayerShowPreferencesForwardSkip(seconds)
                        }
                    }
                    defaultButton(enabled: model.canUseDefaultSkipIntervalsForMiniPlayerShowPreferences, identifier: "miniPlayerShowPreferencesSkipDefaultButton") {
                        _ = model.useDefaultSkipIntervalsForMiniPlayerShowPreferences()
                    }
                }
                preferenceRow(MiniPlayerShowPreferencesText.volumeTitle, detail: model.miniPlayerShowPreferencesVolumeText, identifier: "miniPlayerShowPreferencesVolumeText") {
                    ForEach(model.miniPlayerShowPreferencesVolumePresets) { preset in
                        presetButton(
                            preset.title,
                            selected: model.isMiniPlayerShowPreferencesVolumeSelected(preset),
                            identifier: "miniPlayerShowPreferencesVolumePreset"
                        ) {
                            _ = model.chooseMiniPlayerShowPreferencesVolume(preset)
                        }
                    }
                    defaultButton(enabled: model.canUseDefaultVolumeForMiniPlayerShowPreferences, identifier: "miniPlayerShowPreferencesVolumeDefaultButton") {
                        _ = model.useDefaultVolumeForMiniPlayerShowPreferences()
                    }
                }
            }
            if let status = model.miniPlayerShowPreferencesStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerShowPreferencesStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerShowPreferencesStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerShowPreferencesDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 560)
    }

    private func preferenceRow<Content: View>(
        _ title: String,
        detail: String?,
        identifier: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.caption)
                    .frame(width: 84, alignment: .leading)
                content()
            }
            if let detail, let identifier {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 90)
                    .accessibilityIdentifier(identifier)
            }
        }
    }

    private func presetButton(_ title: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(selected ? Color.accentColor : Color.secondary)
            .accessibilityIdentifier(identifier)
    }

    private func defaultButton(enabled: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(MiniPlayerShowPreferencesText.useDefaultTitle, action: action)
            .controlSize(.small)
            .disabled(!enabled)
            .accessibilityIdentifier(identifier)
    }
}
