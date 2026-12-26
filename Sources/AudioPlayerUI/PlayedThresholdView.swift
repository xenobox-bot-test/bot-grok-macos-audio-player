import SwiftUI
import AudioPlayerCore

public struct PlayedThresholdView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    @State private var overrideShowKey = ""
    @State private var overridePercent = PlayedThresholdSettings.defaultPercent
    @State private var overrideEnabled = true

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-Mark Played Threshold")
                        .font(.title2.bold())
                    Text("Mark an episode played once you have heard a chosen share of it, even if you stop before the credits")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closePlayedThresholdButton")
            }

            if let warning = model.playedThresholdRecoveryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissPlayedThresholdRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Mark episodes played automatically", isOn: Binding(
                        get: { model.playedThresholdSettings.isEnabled },
                        set: { model.setPlayedThresholdEnabled($0) }
                    ))
                    .accessibilityIdentifier("playedThresholdEnabledToggle")

                    Picker("Default threshold", selection: Binding(
                        get: { model.playedThresholdSettings.defaultPercent },
                        set: { model.setPlayedThresholdDefaultPercent($0) }
                    )) {
                        ForEach(PlayedThresholdSettings.percentChoices, id: \.self) { percent in
                            Text("\(percent)%").tag(percent)
                        }
                    }

                    Toggle("Also apply to music tracks", isOn: Binding(
                        get: { model.playedThresholdSettings.appliesToMusic },
                        set: { model.setPlayedThresholdAppliesToMusic($0) }
                    ))

                    Text(model.playedThresholdSummaryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let current = model.playedThresholdCurrentTrackText {
                        Text(current)
                            .font(.caption)
                            .accessibilityIdentifier("playedThresholdCurrentTrackText")
                    }
                }
                .padding(4)
            }

            GroupBox("Show Overrides") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("Show", selection: $overrideShowKey) {
                            Text("Choose a show").tag("")
                            ForEach(model.playedThresholdShows) { show in
                                Text(show.title).tag(show.id)
                            }
                        }
                        Picker("At", selection: $overridePercent) {
                            ForEach(PlayedThresholdSettings.percentChoices, id: \.self) { percent in
                                Text("\(percent)%").tag(percent)
                            }
                        }
                        .frame(width: 120)
                        Toggle("Enabled", isOn: $overrideEnabled)
                        Button("Save Override") {
                            model.setPlayedThresholdOverride(
                                showKey: overrideShowKey,
                                percent: overridePercent,
                                isEnabled: overrideEnabled
                            )
                        }
                        .disabled(overrideShowKey.isEmpty)
                        .accessibilityIdentifier("savePlayedThresholdOverrideButton")
                    }
                    if model.playedThresholdSettings.showOverrides.isEmpty {
                        Text("No show overrides. Every show uses the default threshold.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        List(model.playedThresholdSettings.showOverrides) { override in
                            HStack {
                                Text(override.showName)
                                Spacer()
                                Text(override.isEnabled ? "\(override.percent)%" : "Excluded")
                                    .foregroundStyle(.secondary)
                                Button("Remove") { model.removePlayedThresholdOverride(showKey: override.showKey) }
                                    .buttonStyle(.borderless)
                            }
                        }
                        .listStyle(.inset)
                        .frame(minHeight: 70, maxHeight: 120)
                    }
                }
                .padding(4)
            }

            if let error = model.playedThresholdErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("playedThresholdErrorText")
            } else if let status = model.playedThresholdStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("playedThresholdStatusText")
            }

            GroupBox("Recent Auto-Marks") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Button("Undo Last Auto-Mark") { model.undoPlayedThresholdMark() }
                            .disabled(!model.canUndoPlayedThresholdMark)
                            .accessibilityIdentifier("undoPlayedThresholdButton")
                        Spacer()
                        Button("Clear History") { model.clearPlayedThresholdHistory() }
                            .disabled(model.playedThresholdSettings.history.isEmpty)
                    }
                    if model.playedThresholdHistoryNewestFirst.isEmpty {
                        Text("No episodes have been auto-marked yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        List(model.playedThresholdHistoryNewestFirst) { mark in
                            HStack {
                                Text(model.playedThresholdHistoryText(for: mark))
                                    .font(.subheadline)
                                    .strikethrough(mark.wasUndone)
                                Spacer()
                                if !mark.wasUndone {
                                    Button("Undo") { model.undoPlayedThresholdMark(markID: mark.id) }
                                        .buttonStyle(.borderless)
                                }
                            }
                        }
                        .listStyle(.inset)
                        .frame(minHeight: 80, maxHeight: 150)
                    }
                }
                .padding(4)
            }
        }
        .padding(16)
        .frame(minWidth: 600, minHeight: 560)
        .accessibilityIdentifier("playedThresholdSheet")
    }
}
