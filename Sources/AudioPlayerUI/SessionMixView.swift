import SwiftUI
import AudioPlayerCore

public struct SessionMixView: View {
    @ObservedObject var model: PlayerViewModel
    let onClose: () -> Void
    @State private var newTemplateName = ""

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            templateSelectorBar
            templateControls
            Divider()
            lineupList
            footerBar
        }
        .padding(16)
        .frame(minWidth: 740, minHeight: 560)
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Session Mix Generator")
                    .font(.title2.bold())
                Text(model.sessionMixSummaryText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Copy Plan") {
                model.copySessionMixMarkdown()
            }
            .accessibilityIdentifier("sessionMixCopyButton")
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("sessionMixDoneButton")
        }
    }

    private var templateSelectorBar: some View {
        HStack(spacing: 10) {
            Picker("Template", selection: Binding(
                get: { model.activeSessionMixTemplate.id },
                set: { model.selectSessionMixTemplate(id: $0) }
            )) {
                ForEach(model.sessionMixPreferences.templates) { template in
                    Text("\(template.name) (\(template.targetMinutes)m)").tag(template.id)
                }
            }
            .frame(maxWidth: 260)

            Button("Delete") {
                model.deleteSessionMixTemplate(id: model.activeSessionMixTemplate.id)
            }
            .disabled(model.sessionMixPreferences.templates.count <= 1)

            Spacer()

            TextField("New template name", text: $newTemplateName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 170)

            Button("Add Template") {
                let current = model.activeSessionMixTemplate
                if model.createSessionMixTemplate(
                    named: newTemplateName,
                    targetMinutes: current.targetMinutes,
                    maxEpisodesPerShow: current.maxEpisodesPerShow,
                    pace: current.pace,
                    inProgressFirst: current.inProgressFirst,
                    boostPriorityShows: current.boostPriorityShows,
                    usePlaybackSpeed: current.usePlaybackSpeed,
                    allowOverageMinutes: current.allowOverageMinutes
                ) != nil {
                    newTemplateName = ""
                }
            }
        }
    }

    private var templateControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Stepper(
                    "Target: \(model.activeSessionMixTemplate.targetMinutes) min",
                    value: Binding(
                        get: { model.activeSessionMixTemplate.targetMinutes },
                        set: { value in model.updateActiveSessionMixTemplate { $0.targetMinutes = value } }
                    ),
                    in: 5...360,
                    step: 5
                )

                Stepper(
                    "Max/Show: \(model.activeSessionMixTemplate.maxEpisodesPerShow)",
                    value: Binding(
                        get: { model.activeSessionMixTemplate.maxEpisodesPerShow },
                        set: { value in model.updateActiveSessionMixTemplate { $0.maxEpisodesPerShow = value } }
                    ),
                    in: 1...10
                )

                Picker("Pace", selection: Binding(
                    get: { model.activeSessionMixTemplate.pace },
                    set: { value in model.updateActiveSessionMixTemplate { $0.pace = value } }
                )) {
                    ForEach(SessionMixPace.allCases) { pace in
                        Text(pace.title).tag(pace)
                    }
                }
                .frame(maxWidth: 190)
            }

            HStack(spacing: 16) {
                Toggle("In-Progress First", isOn: Binding(
                    get: { model.activeSessionMixTemplate.inProgressFirst },
                    set: { value in model.updateActiveSessionMixTemplate { $0.inProgressFirst = value } }
                ))
                Toggle("Boost Priority Shows", isOn: Binding(
                    get: { model.activeSessionMixTemplate.boostPriorityShows },
                    set: { value in model.updateActiveSessionMixTemplate { $0.boostPriorityShows = value } }
                ))
                Toggle("Use Playback Speed", isOn: Binding(
                    get: { model.activeSessionMixTemplate.usePlaybackSpeed },
                    set: { value in model.updateActiveSessionMixTemplate { $0.usePlaybackSpeed = value } }
                ))
                Spacer()
                if model.hasSessionMixOverrides {
                    Button("Reset Swaps") {
                        model.resetSessionMixOverrides()
                    }
                }
            }
            .toggleStyle(.checkbox)
            .font(.caption)
        }
    }

    private var lineupList: some View {
        Group {
            if model.sessionMixPlan.items.isEmpty {
                VStack(spacing: 6) {
                    Text("No unplayed or in-progress episodes fit this session budget.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.sessionMixPlan.items) { item in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.title)
                                    .font(.body.weight(.medium))
                                if item.isLocked {
                                    Text("Locked")
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.15))
                                        .clipShape(Capsule())
                                }
                                if item.status == .inProgress {
                                    Text("In Progress")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(item.showName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(LibraryShowGrouping.durationText(item.effectiveDuration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button(item.isLocked ? "Unlock" : "Lock") {
                            model.toggleSessionMixLock(trackID: item.trackID)
                        }
                        Button("Swap Out") {
                            model.excludeFromSessionMix(trackID: item.trackID)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var footerBar: some View {
        HStack {
            if let errorText = model.sessionMixErrorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let statusText = model.sessionMixStatusText {
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Save Playlist") {
                model.saveSessionMixAsPlaylist()
            }
            .disabled(!model.canPlayOrQueueSessionMix)
            .accessibilityIdentifier("sessionMixSavePlaylistButton")
            Button("Replace Up Next") {
                model.replaceUpNextWithSessionMix()
            }
            .disabled(!model.canPlayOrQueueSessionMix)
            .accessibilityIdentifier("sessionMixReplaceQueueButton")
            Button("Play Session") {
                model.playSessionMix()
            }
            .disabled(!model.canPlayOrQueueSessionMix)
            .accessibilityIdentifier("sessionMixPlayButton")
        }
    }
}
