import SwiftUI
import AudioPlayerCore

struct PendingChapterAlertMonitoring: ViewModifier {
    let player: PlayerViewModel
    @ObservedObject var alerts: PendingChapterAlertsModel

    func body(content: Content) -> some View {
        content
            .onAppear {
                alerts.startMonitoring(player: player)
            }
            .onDisappear {
                alerts.quickChoices.stopPreview(resume: false)
            }
            .sheet(item: $alerts.reviewRequest, onDismiss: {
                alerts.refresh()
            }) { request in
                PendingChapterPlaylistImportsView(
                    player: player,
                    playlists: player.chapterPlaylists,
                    initialSelection: request.id
                )
            }
    }
}

struct PendingChapterMainBanner: View {
    @ObservedObject var alerts: PendingChapterAlertsModel
    @State private var expanded = false
    @State private var openChapters: Set<UUID> = []

    var body: some View {
        VStack(spacing: 0) {
            if let first = alerts.visibleAlerts.first {
                VStack(alignment: .leading, spacing: 6) {
                    row(first)
                    chapterPanel(first)
                    if expanded {
                        ForEach(alerts.visibleAlerts.dropFirst()) { alert in
                            Divider()
                            row(alert)
                            chapterPanel(alert)
                        }
                    }
                    if alerts.visibleAlerts.count > 1 {
                        HStack(spacing: 10) {
                            Button(expanded
                                   ? "Show Fewer"
                                   : "Show \(alerts.visibleAlerts.count - 1) More Shared \(alerts.visibleAlerts.count == 2 ? "Playlist" : "Playlists")") {
                                expanded.toggle()
                            }
                            .accessibilityIdentifier("expandPendingChapterAlerts")
                            Spacer()
                            Menu("All Notifications") {
                                ForEach(PendingChapterSnooze.allCases) { duration in
                                    Button("Remind Me \(duration.title)") {
                                        alerts.snoozeAll(for: duration)
                                    }
                                }
                                Divider()
                                Button("Dismiss All") { alerts.dismissAll() }
                            }
                            .fixedSize()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.10))
                .accessibilityIdentifier("pendingChapterMainBanner")
            }
            if let error = alerts.errorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
            }
            SharedChapterBannerFooter(alerts: alerts, model: alerts.quickChoices)
        }
        .onChange(of: alerts.visibleAlerts.count) { count in
            if count <= 1 { expanded = false }
        }
    }

    @ViewBuilder
    private func chapterPanel(_ alert: PendingChapterAlert) -> some View {
        if openChapters.contains(alert.id), let playlists = alerts.connectedPlaylists {
            SharedChapterBannerPanel(
                pendingID: alert.id,
                model: alerts.quickChoices,
                playlists: playlists
            )
        }
    }

    private func row(_ alert: PendingChapterAlert) -> some View {
        HStack(spacing: 10) {
            Image(systemName: alert.readyChapters.isEmpty || alert.destinationName == nil
                  ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .foregroundStyle(alert.readyChapters.isEmpty || alert.destinationName == nil
                                 ? Color.orange : Color.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.headline)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(alert.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(alert.detail)
            }
            Spacer()
            Button(openChapters.contains(alert.id) ? "Hide Chapters" : "Choose Chapters") {
                if openChapters.contains(alert.id) {
                    openChapters.remove(alert.id)
                    if alerts.quickChoices.preview?.pendingID == alert.id {
                        alerts.quickChoices.stopPreview()
                    }
                } else {
                    openChapters.insert(alert.id)
                }
            }
            .accessibilityIdentifier("chooseSharedChaptersInBanner")
            Button("Review and Continue…") {
                alerts.openReview(alert.id)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("reviewPendingChapterAlert")
            Menu {
                ForEach(PendingChapterSnooze.allCases) { duration in
                    Button("Remind Me \(duration.title)") {
                        alerts.snooze(alert.id, for: duration)
                    }
                }
                Divider()
                Button("Notify Only When All Chapters Are Ready") {
                    alerts.setOnlyCompletePlaylists(true)
                }
                .disabled(alerts.preferences.onlyCompletePlaylists)
                Button("Turn Off Shared Chapter Notifications") {
                    alerts.setEnabled(false)
                }
            } label: {
                Label("Remind Me Later", systemImage: "clock")
            }
            .fixedSize()
            .help("Snooze this notification. Newly available chapters will still notify you")
            .accessibilityIdentifier("snoozePendingChapterAlert")
            Button {
                alerts.dismiss(alert.id)
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Dismiss notification and keep the chapters for later")
            .accessibilityLabel("Dismiss shared chapter notification")
            .accessibilityIdentifier("dismissPendingChapterAlert")
        }
    }
}

struct PendingChapterAlertSettings: View {
    @ObservedObject var alerts: PendingChapterAlertsModel

    var body: some View {
        HStack(spacing: 10) {
            Toggle("Show main window notifications", isOn: Binding(
                get: { alerts.preferences.enabled },
                set: { alerts.setEnabled($0) }
            ))
            .toggleStyle(.checkbox)
            .accessibilityIdentifier("pendingChapterAlertsEnabled")
            Toggle("Only when all chapters are ready", isOn: Binding(
                get: { alerts.preferences.onlyCompletePlaylists },
                set: { alerts.setOnlyCompletePlaylists($0) }
            ))
            .toggleStyle(.checkbox)
            .disabled(!alerts.preferences.enabled)
            .accessibilityIdentifier("pendingChapterAlertsOnlyComplete")
            Spacer()
            if alerts.preferences.enabled && !alerts.hiddenAlerts.isEmpty {
                Button("Show \(alerts.hiddenAlerts.count) Hidden \(alerts.hiddenAlerts.count == 1 ? "Notification" : "Notifications")") {
                    alerts.restore()
                }
                .disabled(alerts.hiddenAlerts.allSatisfy {
                    alerts.preferences.onlyCompletePlaylists && !$0.isComplete
                })
                .accessibilityIdentifier("restorePendingChapterAlerts")
            }
        }
        .font(.caption)
        .controlSize(.small)
        if let error = alerts.errorText {
            Text(error).font(.caption).foregroundStyle(.red)
        }
    }
}
