import SwiftUI
import AudioPlayerCore

public struct FocusListeningView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    private func configure(focus: Int? = nil, rest: Int? = nil, rounds: Int? = nil) {
        model.configureFocusListening(
            focusMinutes: focus ?? model.focusListeningState.focusMinutes,
            breakMinutes: rest ?? model.focusListeningState.breakMinutes,
            rounds: rounds ?? model.focusListeningState.rounds
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Focus Listening Sessions")
                        .font(.title2.bold())
                    Text("Listen in focused rounds counted by listening time, with breaks in between")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeFocusListeningButton")
            }

            if let warning = model.focusListeningRecoveryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissFocusListeningRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.focusListeningPhaseText)
                        .font(.headline)
                        .accessibilityIdentifier("focusListeningPhaseText")
                    ProgressView(value: model.focusListeningState.phaseProgressFraction)
                    HStack {
                        if model.focusListeningState.isActive {
                            Button("End Session") { model.endFocusListeningSession() }
                                .accessibilityIdentifier("endFocusListeningButton")
                            Button("Skip Break") { model.skipFocusListeningBreak() }
                                .disabled(!model.canSkipFocusListeningBreak)
                                .accessibilityIdentifier("skipFocusListeningBreakButton")
                        } else {
                            Button("Start Focus Session") { model.startFocusListeningSession() }
                                .disabled(!model.isPlaying)
                                .accessibilityIdentifier("startFocusListeningButton")
                            if !model.isPlaying {
                                Text("Play an episode to start")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if !model.focusListeningState.sessionTrackTitles.isEmpty {
                        Text("This session: \(model.focusListeningState.sessionTrackTitles.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(4)
            }

            GroupBox("Plan") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Picker("Focus", selection: Binding(
                            get: { model.focusListeningState.focusMinutes },
                            set: { configure(focus: $0) }
                        )) {
                            ForEach(FocusListeningState.focusMinuteChoices, id: \.self) { minutes in
                                Text("\(minutes) min").tag(minutes)
                            }
                        }
                        Picker("Break", selection: Binding(
                            get: { model.focusListeningState.breakMinutes },
                            set: { configure(rest: $0) }
                        )) {
                            ForEach(FocusListeningState.breakMinuteChoices, id: \.self) { minutes in
                                Text("\(minutes) min").tag(minutes)
                            }
                        }
                        Stepper("Rounds: \(model.focusListeningState.rounds)", value: Binding(
                            get: { model.focusListeningState.rounds },
                            set: { configure(rounds: $0) }
                        ), in: 1...FocusListeningState.maximumRounds)
                    }
                    .disabled(model.focusListeningState.isActive)
                    Toggle("Pause playback during breaks", isOn: Binding(
                        get: { model.focusListeningState.pausesPlaybackOnBreak },
                        set: { model.setFocusListeningPausesPlaybackOnBreak($0) }
                    ))
                    Toggle("Resume playback after breaks", isOn: Binding(
                        get: { model.focusListeningState.resumesPlaybackAfterBreak },
                        set: { model.setFocusListeningResumesPlaybackAfterBreak($0) }
                    ))
                }
                .padding(4)
            }

            if let error = model.focusListeningErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("focusListeningErrorText")
            } else if let status = model.focusListeningStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("focusListeningStatusText")
            }

            GroupBox("Session History") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(model.focusListeningTotalsText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear History") { model.clearFocusListeningHistory() }
                            .disabled(model.focusListeningState.history.isEmpty)
                    }
                    if !model.focusListeningHistoryNewestFirst.isEmpty {
                        List(model.focusListeningHistoryNewestFirst) { record in
                            HStack {
                                Text(model.focusListeningRecordText(record))
                                    .font(.subheadline)
                                Spacer()
                                Text(record.startedAt, style: .date)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .listStyle(.inset)
                        .frame(minHeight: 90, maxHeight: 160)
                    }
                }
                .padding(4)
            }
        }
        .padding(16)
        .frame(minWidth: 600, minHeight: 560)
        .accessibilityIdentifier("focusListeningSheet")
    }
}
