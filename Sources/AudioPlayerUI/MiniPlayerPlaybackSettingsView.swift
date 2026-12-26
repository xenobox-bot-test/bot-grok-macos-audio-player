import SwiftUI
import AudioPlayerCore

public struct MiniPlayerPlaybackSettingsView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MiniPlayerPlaybackSettingsText.title)
                    .font(.headline)
                Spacer(minLength: 8)
                Text(model.miniPlayerCurrentSpeedText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerPlaybackSettingsCurrentSpeed")
            }
            Text(MiniPlayerPlaybackSettingsText.speedTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Button {
                    _ = model.makeMiniPlayerSlower()
                } label: {
                    Image(systemName: "minus")
                }
                .disabled(!model.canMakeMiniPlayerSlower)
                .help(model.miniPlayerSlowerHelp)
                .accessibilityIdentifier("miniPlayerSlowerButton")
                ForEach(model.miniPlayerSpeedChoices) { choice in
                    Button {
                        _ = model.chooseMiniPlayerSpeed(choice.rate)
                    } label: {
                        Text(choice.label)
                            .font(.caption.monospacedDigit())
                            .fontWeight(choice.isSelected ? .semibold : .regular)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(choice.isSelected ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.1))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Play at \(choice.label)")
                    .accessibilityIdentifier("miniPlayerSpeedChoice")
                }
                Button {
                    _ = model.makeMiniPlayerFaster()
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(!model.canMakeMiniPlayerFaster)
                .help(model.miniPlayerFasterHelp)
                .accessibilityIdentifier("miniPlayerFasterButton")
            }
            Button(MiniPlayerPlaybackSettingsText.resetTitle) {
                _ = model.resetMiniPlayerSpeed()
            }
            .disabled(!model.canResetMiniPlayerSpeed)
            .accessibilityIdentifier("miniPlayerResetSpeedButton")
            Divider()
            Toggle(isOn: Binding(
                get: { model.isSilenceSkippingEnabled },
                set: { _ = model.setMiniPlayerSilenceSkipping($0) }
            )) {
                Text(MiniPlayerPlaybackSettingsText.silenceSkipTitle)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityIdentifier("miniPlayerSilenceSkipToggle")
            if model.currentShowKey != nil {
                Divider()
                Button(model.miniPlayerRememberSpeedTitle) {
                    _ = model.rememberMiniPlayerSpeedForShow()
                }
                .disabled(!model.canRememberMiniPlayerSpeedForShow)
                .accessibilityIdentifier("miniPlayerRememberShowSpeedButton")
                if let note = model.miniPlayerRememberedShowSpeedNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("miniPlayerRememberedShowSpeedNote")
                }
            }
            if let status = model.miniPlayerPlaybackSettingsStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .accessibilityIdentifier("miniPlayerPlaybackSettingsPopoverStatus")
            }
        }
        .padding(12)
        .frame(width: 300)
        .accessibilityIdentifier("miniPlayerPlaybackSettingsPopover")
    }
}
