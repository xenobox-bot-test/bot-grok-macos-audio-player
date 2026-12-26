import SwiftUI
import AudioPlayerCore

public struct LaunchPlaybackView: View {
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
                    Text("Launch Playback")
                        .font(.title2.weight(.semibold))
                    Text("Choose which track comes back when the app opens")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.isLaunchPlaybackEnabled ? "On" : "Off")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.isLaunchPlaybackEnabled ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("launchPlaybackStateBadge")
            }

            if let warning = model.launchPlaybackRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissLaunchPlaybackRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("launchPlaybackRecoveryWarning")
            }

            Picker("At launch", selection: Binding(
                get: { model.launchPlaybackSettings.behavior },
                set: { _ = model.setLaunchPlaybackBehavior($0) }
            )) {
                ForEach(LaunchPlaybackBehavior.allCases) { behavior in
                    Text(behavior.title).tag(behavior)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("launchPlaybackBehaviorPicker")

            Picker("Track", selection: Binding(
                get: { model.launchPlaybackSettings.source },
                set: { _ = model.setLaunchPlaybackSource($0) }
            )) {
                ForEach(LaunchPlaybackSource.allCases) { source in
                    Text(source.title).tag(source)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!model.isLaunchPlaybackEnabled)
            .accessibilityIdentifier("launchPlaybackSourcePicker")

            Picker("Position", selection: Binding(
                get: { model.launchPlaybackSettings.position },
                set: { _ = model.setLaunchPlaybackPosition($0) }
            )) {
                ForEach(LaunchPlaybackPosition.allCases) { position in
                    Text(position.title).tag(position)
                }
            }
            .pickerStyle(.segmented)
            .disabled(!model.isLaunchPlaybackEnabled)
            .accessibilityIdentifier("launchPlaybackPositionPicker")

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Podcasts only", isOn: Binding(
                    get: { model.launchPlaybackSettings.podcastsOnly },
                    set: { _ = model.setLaunchPlaybackPodcastsOnly($0) }
                ))
                Toggle("Skip hidden tracks", isOn: Binding(
                    get: { model.launchPlaybackSettings.skipsHiddenTracks },
                    set: { _ = model.setLaunchPlaybackSkipsHiddenTracks($0) }
                ))
                Toggle("Skip tracks already played", isOn: Binding(
                    get: { model.launchPlaybackSettings.skipsPlayedTracks },
                    set: { _ = model.setLaunchPlaybackSkipsPlayedTracks($0) }
                ))
            }
            .disabled(!model.isLaunchPlaybackEnabled)
            .accessibilityIdentifier("launchPlaybackFilterOptions")

            VStack(alignment: .leading, spacing: 4) {
                Label(model.launchPlaybackPreviewText, systemImage: "sparkles.rectangle.stack")
                    .accessibilityIdentifier("launchPlaybackPreview")
                if !model.launchPlaybackCandidateRows.isEmpty {
                    ForEach(model.launchPlaybackCandidateRows, id: \.id) { candidate in
                        Text(model.launchPlaybackRowText(candidate))
                            .padding(.leading, 20)
                    }
                }
                if let applied = model.launchPlaybackAppliedText {
                    Label(applied, systemImage: "clock.arrow.circlepath")
                        .accessibilityIdentifier("launchPlaybackApplied")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let error = model.launchPlaybackErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("launchPlaybackError")
            }
            if let status = model.launchPlaybackStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("launchPlaybackStatus")
            }

            Divider()

            HStack {
                Text(model.launchPlaybackSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Restore Now") { _ = model.applyLaunchPlaybackNow() }
                    .accessibilityIdentifier("launchPlaybackRestoreNowButton")
                Button("Reset") { _ = model.resetLaunchPlaybackSettings() }
                    .accessibilityIdentifier("launchPlaybackResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("launchPlaybackDoneButton")
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
