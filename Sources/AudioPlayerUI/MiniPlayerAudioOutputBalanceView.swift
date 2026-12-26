import SwiftUI
import AudioPlayerCore

public struct MiniPlayerAudioOutputBalanceView: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(MiniPlayerAudioOutputBalanceText.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(model.miniPlayerAudioOutputBalanceSummaryText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerAudioOutputBalanceSummary")
            }
            HStack {
                Text("Output")
                    .font(.caption.weight(.semibold))
                Spacer()
                Button(MiniPlayerAudioOutputBalanceText.refreshTitle) {
                    _ = model.refreshMiniPlayerOutputDevices()
                }
                .controlSize(.small)
                .disabled(!model.canRefreshMiniPlayerOutputDevices)
                .accessibilityIdentifier("miniPlayerRefreshOutputDevicesButton")
            }
            if let unavailable = model.miniPlayerOutputUnavailableText {
                Text(unavailable)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("miniPlayerOutputUnavailable")
            }
            Button {
                _ = model.useSystemDefaultMiniPlayerOutput()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.followsSystemDefaultOutput ? "checkmark.circle.fill" : "circle")
                    Text(model.systemDefaultOutputTitle)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("miniPlayerSystemDefaultOutputButton")
            ForEach(model.miniPlayerOutputDevices) { device in
                Button {
                    _ = model.selectMiniPlayerOutputDevice(uid: device.uid)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: model.isMiniPlayerOutputDeviceSelected(device) ? "checkmark.circle.fill" : device.transport.symbolName)
                        Text(device.name)
                        Text(device.transport.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("miniPlayerOutputDeviceRow")
            }
            Text(model.audioOutputStatusText)
                .font(.caption)
                .foregroundStyle(model.isAudioOutputFallingBack ? Color.orange : Color.secondary)
                .lineLimit(2)
                .accessibilityIdentifier("miniPlayerOutputRoutingStatus")
            Divider()
            HStack(spacing: 6) {
                Text("Volume")
                    .font(.caption)
                    .frame(width: 64, alignment: .leading)
                ForEach(model.miniPlayerVolumePresets) { preset in
                    Button(preset.title) {
                        _ = model.applyMiniPlayerVolumePreset(preset)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(model.isMiniPlayerVolumePresetSelected(preset) ? Color.accentColor : Color.secondary)
                    .accessibilityIdentifier("miniPlayerVolumePreset")
                }
                Button(model.miniPlayerMuteButtonTitle) {
                    _ = model.toggleMiniPlayerMute()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(model.isMuted ? Color.accentColor : Color.secondary)
                .accessibilityIdentifier("miniPlayerMuteButton")
            }
            Divider()
            HStack(spacing: 6) {
                Text("Balance")
                    .font(.caption)
                    .frame(width: 64, alignment: .leading)
                Text("L")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(
                        get: { Double(model.stereoBalance) },
                        set: { model.setMiniPlayerStereoBalanceFromSlider($0) }
                    ),
                    in: Double(StereoBalance.minimum)...Double(StereoBalance.maximum)
                )
                .accessibilityIdentifier("miniPlayerBalanceSlider")
                Text("R")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(model.stereoBalanceLabel)
                    .font(.caption.monospacedDigit())
                    .frame(width: 76, alignment: .trailing)
                    .accessibilityIdentifier("miniPlayerBalanceLabel")
            }
            HStack(spacing: 6) {
                Button {
                    _ = model.nudgeMiniPlayerBalanceLeft()
                } label: {
                    Label(MiniPlayerAudioOutputBalanceText.nudgeLeftTitle, systemImage: "arrow.left")
                }
                .controlSize(.small)
                .disabled(!model.canMoveStereoBalanceLeft)
                .accessibilityIdentifier("miniPlayerBalanceNudgeLeftButton")
                ForEach(model.miniPlayerBalancePresets, id: \.rawValue) { preset in
                    Button(preset.title) {
                        _ = model.applyMiniPlayerBalancePreset(preset)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(model.isMiniPlayerBalancePresetSelected(preset) ? Color.accentColor : Color.secondary)
                    .accessibilityIdentifier("miniPlayerBalancePreset")
                }
                Button {
                    _ = model.nudgeMiniPlayerBalanceRight()
                } label: {
                    Label(MiniPlayerAudioOutputBalanceText.nudgeRightTitle, systemImage: "arrow.right")
                }
                .controlSize(.small)
                .disabled(!model.canMoveStereoBalanceRight)
                .accessibilityIdentifier("miniPlayerBalanceNudgeRightButton")
            }
            if let status = model.miniPlayerAudioOutputBalanceStatusText {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .accessibilityIdentifier("miniPlayerAudioOutputBalancePopoverStatus")
                    Spacer(minLength: 4)
                    Button {
                        model.dismissMiniPlayerAudioOutputBalanceStatus()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .accessibilityIdentifier("miniPlayerAudioOutputBalancePopoverDismissStatusButton")
                }
            }
        }
        .padding(12)
        .frame(width: 420)
        .accessibilityIdentifier("miniPlayerAudioOutputBalancePopover")
    }
}
