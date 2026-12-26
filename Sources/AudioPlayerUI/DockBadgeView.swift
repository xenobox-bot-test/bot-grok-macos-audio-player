import SwiftUI
import AudioPlayerCore

public struct DockBadgeView: View {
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
                    Text("Dock Badge")
                        .font(.title2.weight(.semibold))
                    Text("Show how many episodes are still waiting on the Dock icon")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.dockBadgePreviewText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(model.dockBadgeLabel == nil ? Color.secondary.opacity(0.14) : Color.red.opacity(0.18))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("dockBadgePreview")
            }

            if let warning = model.dockBadgeRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissDockBadgeRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("dockBadgeRecoveryWarning")
            }

            Toggle("Show unplayed count on the Dock icon", isOn: Binding(
                get: { model.isDockBadgeEnabled },
                set: { _ = model.setDockBadgeEnabled($0) }
            ))
            .toggleStyle(.switch)
            .accessibilityIdentifier("dockBadgeEnableToggle")

            VStack(alignment: .leading, spacing: 6) {
                Text("Count")
                    .font(.headline)
                Picker("Count", selection: Binding(
                    get: { model.dockBadgeSettings.countMode },
                    set: { _ = model.setDockBadgeCountMode($0) }
                )) {
                    ForEach(DockBadgeCountMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("dockBadgeCountModePicker")
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Library scope")
                    .font(.headline)
                Picker("Library scope", selection: Binding(
                    get: { model.dockBadgeSettings.scope },
                    set: { _ = model.setDockBadgeScope($0) }
                )) {
                    ForEach(DockBadgeScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("dockBadgeScopePicker")
            }

            Toggle("Leave out hidden tracks", isOn: Binding(
                get: { model.dockBadgeSettings.excludesHiddenTracks },
                set: { _ = model.setDockBadgeExcludesHiddenTracks($0) }
            ))
            .accessibilityIdentifier("dockBadgeHiddenToggle")

            HStack(spacing: 16) {
                Label("\(model.dockBadgeCount.unplayed) unplayed", systemImage: "circle.fill")
                Label("\(model.dockBadgeCount.inProgress) in progress", systemImage: "circle.lefthalf.filled")
            }
            .font(.subheadline)
            .accessibilityIdentifier("dockBadgeCounts")

            Text(model.dockBadgeDescriptionText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("dockBadgeDescription")

            if let status = model.dockBadgeStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("dockBadgeStatus")
            }

            Divider()

            HStack {
                Text(model.dockBadgeSettings.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { _ = model.resetDockBadgeSettings() }
                    .accessibilityIdentifier("dockBadgeResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("dockBadgeDoneButton")
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
