import SwiftUI
import AudioPlayerCore

public struct ContinuousPlayView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Continuous Play")
                        .font(.title2.weight(.semibold))
                    Text("Choose what happens when a track ends and when the queue runs out")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.isContinuousPlayEnabled ? "On" : "Off")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.isContinuousPlayEnabled ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("continuousPlayStateBadge")
            }

            if let warning = model.continuousPlayRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissContinuousPlayRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("continuousPlayRecoveryWarning")
            }

            Toggle("Play the next track when a track ends", isOn: Binding(
                get: { model.isContinuousPlayEnabled },
                set: { _ = model.setContinuousPlayEnabled($0) }
            ))
            .toggleStyle(.switch)
            .accessibilityIdentifier("continuousPlayEnableToggle")

            Picker("Applies to", selection: Binding(
                get: { model.continuousPlaySettings.scope },
                set: { _ = model.setContinuousPlayScope($0) }
            )) {
                ForEach(ContinuousPlayScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("continuousPlayScopePicker")

            Picker("When the queue ends", selection: Binding(
                get: { model.continuousPlaySettings.endBehavior },
                set: { _ = model.setContinuousPlayEndBehavior($0) }
            )) {
                ForEach(ContinuousPlayEndBehavior.allCases) { behavior in
                    Text(behavior.title).tag(behavior)
                }
            }
            .accessibilityIdentifier("continuousPlayEndBehaviorPicker")

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Skip hidden tracks", isOn: Binding(
                    get: { model.continuousPlaySettings.skipsHiddenTracks },
                    set: { _ = model.setContinuousPlaySkipsHiddenTracks($0) }
                ))
                Toggle("Skip tracks that fail to open", isOn: Binding(
                    get: { model.continuousPlaySettings.skipsUnplayableTracks },
                    set: { _ = model.setContinuousPlaySkipsUnplayableTracks($0) }
                ))
            }
            .accessibilityIdentifier("continuousPlaySkipOptions")

            HStack {
                Button(model.continuousPlayStopAfterCurrentTitle) {
                    _ = model.toggleContinuousPlayStopAfterCurrent()
                }
                .disabled(!model.canArmContinuousPlayStopAfterCurrent && !model.continuousPlayStopAfterCurrentArmed)
                .accessibilityIdentifier("continuousPlayStopAfterCurrentButton")
                if model.continuousPlayStopAfterCurrentArmed {
                    Label("Armed for this track", systemImage: "stop.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("continuousPlayStopAfterCurrentBadge")
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Label(model.continuousPlayPreviewText, systemImage: "text.line.first.and.arrowtriangle.forward")
                if let event = model.continuousPlayLastEventText {
                    Label(event, systemImage: "clock.arrow.circlepath")
                }
                if model.continuousPlayContinuedCount > 0 {
                    Text("Continued \(model.continuousPlayContinuedCount) \(model.continuousPlayContinuedCount == 1 ? "time" : "times")")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("continuousPlayPreview")

            if let error = model.continuousPlayErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("continuousPlayError")
            }
            if let status = model.continuousPlayStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("continuousPlayStatus")
            }

            Divider()

            HStack {
                Text(model.continuousPlaySummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { _ = model.resetContinuousPlaySettings() }
                    .accessibilityIdentifier("continuousPlayResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("continuousPlayDoneButton")
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}
