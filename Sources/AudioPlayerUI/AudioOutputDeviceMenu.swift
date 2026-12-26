import SwiftUI
import AudioPlayerCore

public struct AudioOutputDeviceMenu: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: 4) {
            Menu {
                Button {
                    model.useSystemDefaultAudioOutput()
                } label: {
                    if model.followsSystemDefaultOutput {
                        Label(model.systemDefaultOutputTitle, systemImage: "checkmark")
                    } else {
                        Text(model.systemDefaultOutputTitle)
                    }
                }
                .accessibilityIdentifier("systemDefaultOutputButton")
                if !model.availableOutputDevices.isEmpty {
                    Divider()
                }
                ForEach(model.availableOutputDevices) { device in
                    Button {
                        model.selectAudioOutputDevice(uid: device.uid)
                    } label: {
                        if model.isOutputDeviceSelected(device) {
                            Label(device.menuTitle, systemImage: "checkmark")
                        } else {
                            Label(device.menuTitle, systemImage: device.transport.symbolName)
                        }
                    }
                }
                Divider()
                Toggle("Pause When Output Disconnects", isOn: Binding(
                    get: { model.pausesWhenOutputDisconnects },
                    set: { model.setPausesWhenOutputDisconnects($0) }
                ))
                .accessibilityIdentifier("pauseWhenOutputDisconnectsToggle")
                Toggle("Resume When That Output Reconnects", isOn: Binding(
                    get: { model.resumesWhenOutputReconnects },
                    set: { model.setResumesWhenOutputReconnects($0) }
                ))
                .disabled(!model.pausesWhenOutputDisconnects)
                .accessibilityIdentifier("resumeWhenOutputReconnectsToggle")
                Divider()
                Button("Refresh Output Devices") {
                    model.refreshAudioOutputDevices()
                }
                .accessibilityIdentifier("refreshOutputDevicesButton")
            } label: {
                Label(model.audioOutputButtonTitle, systemImage: model.audioOutputSymbolName)
                    .labelStyle(.iconOnly)
                    .foregroundStyle(model.isAudioOutputFallingBack ? Color.orange : (model.followsSystemDefaultOutput ? Color.secondary : Color.accentColor))
            }
            .frame(width: 36)
            .help(model.audioOutputMenuHelp)
            .accessibilityLabel(model.audioOutputButtonTitle)
            .accessibilityIdentifier("audioOutputDeviceMenu")
            if model.isAudioOutputFallingBack {
                Text(model.audioOutputStatusText)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .accessibilityIdentifier("audioOutputFallbackText")
            }
            if let status = model.outputDisconnectPauseStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .accessibilityIdentifier("outputDisconnectPauseStatus")
                Button {
                    model.clearOutputDisconnectPauseStatus()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("clearOutputDisconnectPauseStatusButton")
            }
            if let status = model.audioOutputSelectionStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("audioOutputSelectionStatus")
                Button {
                    model.clearAudioOutputSelectionStatus()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("clearAudioOutputSelectionStatusButton")
            }
        }
        .onAppear {
            model.refreshAudioOutputDevices()
        }
    }
}
