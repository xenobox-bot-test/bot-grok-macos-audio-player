import SwiftUI
import AudioPlayerCore

public struct FinishNotificationsView: View {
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
                    Text("Finish Notifications")
                        .font(.title2.weight(.semibold))
                    Text("Get a macOS notification when an episode plays to the end")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.isFinishNotificationEnabled ? "On" : "Off")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(model.isFinishNotificationEnabled ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.14))
                    .clipShape(Capsule())
                    .accessibilityIdentifier("finishNotificationStateBadge")
            }

            if let warning = model.finishNotificationRecoveryWarningText {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissFinishNotificationRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityIdentifier("finishNotificationRecoveryWarning")
            }

            Toggle("Notify me when playback finishes", isOn: Binding(
                get: { model.isFinishNotificationEnabled },
                set: { _ = model.setFinishNotificationsEnabled($0) }
            ))
            .toggleStyle(.switch)
            .accessibilityIdentifier("finishNotificationEnableToggle")

            Text(model.finishNotificationAuthorizationText)
                .font(.caption)
                .foregroundStyle(model.finishNotificationAuthorization == .denied ? Color.red : Color.secondary)
                .accessibilityIdentifier("finishNotificationAuthorization")

            Picker("Notify for", selection: Binding(
                get: { model.finishNotificationSettings.scope },
                set: { _ = model.setFinishNotificationScope($0) }
            )) {
                ForEach(FinishNotificationScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("finishNotificationScopePicker")

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Only while the app is in the background", isOn: Binding(
                    get: { model.finishNotificationSettings.onlyWhenAppIsInBackground },
                    set: { _ = model.setFinishNotificationOnlyInBackground($0) }
                ))
                Toggle("Play a sound", isOn: Binding(
                    get: { model.finishNotificationSettings.playsSound },
                    set: { _ = model.setFinishNotificationPlaysSound($0) }
                ))
                Toggle("Include the next track", isOn: Binding(
                    get: { model.finishNotificationSettings.showsUpNext },
                    set: { _ = model.setFinishNotificationShowsUpNext($0) }
                ))
            }
            .accessibilityIdentifier("finishNotificationOptions")

            if let error = model.finishNotificationErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("finishNotificationError")
            }
            if let status = model.finishNotificationStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("finishNotificationStatus")
            }

            Divider()

            HStack {
                Text("Recent notifications")
                    .font(.headline)
                Spacer()
                Button("Send Test") { _ = model.sendFinishNotificationTest() }
                    .accessibilityIdentifier("finishNotificationTestButton")
                Button("Clear History") { _ = model.clearFinishNotificationHistory() }
                    .disabled(model.finishNotificationHistory.isEmpty)
                    .accessibilityIdentifier("finishNotificationClearHistoryButton")
            }

            if model.finishNotificationHistory.isEmpty {
                Text("No finish notifications yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("finishNotificationEmptyHistory")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.finishNotificationHistory) { record in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: record.wasDelivered ? "bell.fill" : "bell.slash")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(record.title)
                                        .font(.subheadline.weight(.semibold))
                                    Text(record.body)
                                        .font(.caption)
                                    Text(model.finishNotificationHistoryTimeText(for: record))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
                .frame(maxHeight: 160)
                .accessibilityIdentifier("finishNotificationHistoryList")
            }

            Divider()

            HStack {
                Text(model.finishNotificationSettings.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reset") { _ = model.resetFinishNotificationSettings() }
                    .accessibilityIdentifier("finishNotificationResetButton")
                Button("Done") { onClose() }
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("finishNotificationDoneButton")
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
