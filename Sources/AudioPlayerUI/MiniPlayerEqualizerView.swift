import SwiftUI
import AudioPlayerCore

public struct MiniPlayerEqualizerView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MiniPlayerEqualizerText.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Text(model.miniPlayerEqualizerCurrentPresetText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerEqualizerCurrentPreset")
            }
            Toggle(isOn: Binding(
                get: { model.isMiniPlayerEqualizerEnabled },
                set: { _ = model.setMiniPlayerEqualizerEnabled($0) }
            )) {
                Text(MiniPlayerEqualizerText.enabledTitle)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityIdentifier("miniPlayerEqualizerEnabledToggle")
            Toggle(isOn: Binding(
                get: { model.isMiniPlayerVoiceBoostOn },
                set: { _ = model.setMiniPlayerVoiceBoost($0) }
            )) {
                Text(MiniPlayerEqualizerText.voiceBoostTitle)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityIdentifier("miniPlayerVoiceBoostToggle")
            Divider()
            Text(MiniPlayerEqualizerText.presetsTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.miniPlayerEQChoices) { choice in
                        Button {
                            _ = model.chooseMiniPlayerEQPreset(choice.id)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: choice.isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(choice.isSelected ? Color.accentColor : Color.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 4) {
                                        Text(choice.name)
                                            .fontWeight(choice.isSelected ? .semibold : .regular)
                                        if choice.voiceBoostEnabled {
                                            Image(systemName: "waveform")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Text(choice.summary)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(choice.summary)
                        .accessibilityIdentifier("miniPlayerEQChoice")
                    }
                }
            }
            .frame(maxHeight: 220)
            Text(model.miniPlayerEqualizerSourceNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("miniPlayerEqualizerSourceNote")
            if model.currentShowKey != nil {
                Divider()
                Button(model.miniPlayerRememberEQTitle) {
                    _ = model.rememberMiniPlayerEQForShow()
                }
                .disabled(!model.canRememberMiniPlayerEQForShow || model.currentShowHasRememberedMiniPlayerEQ)
                .accessibilityIdentifier("miniPlayerRememberShowEQButton")
                if model.currentShowHasRememberedMiniPlayerEQ {
                    Button(model.miniPlayerForgetEQTitle) {
                        _ = model.forgetMiniPlayerEQForShow()
                    }
                    .accessibilityIdentifier("miniPlayerForgetShowEQButton")
                }
            }
            if let status = model.miniPlayerEqualizerStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerEqualizerPopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerEqualizerStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerEqualizerPopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 300)
        .accessibilityIdentifier("miniPlayerEqualizerPopover")
    }
}
