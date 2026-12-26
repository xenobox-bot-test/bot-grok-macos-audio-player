import SwiftUI
import AudioPlayerCore

public struct QuietHoursView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    private let autoSleepOptions = [0, 15, 30, 45, 60, 90]
    private let hourOptions = Array(0..<24)

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    private var startHourBinding: Binding<Int> {
        Binding(
            get: { model.quietHoursPolicy.startMinutesFromMidnight / 60 },
            set: { newHour in
                let minute = model.quietHoursPolicy.startMinutesFromMidnight % 60
                _ = model.setQuietHoursWindow(
                    startMinutes: newHour * 60 + minute,
                    endMinutes: model.quietHoursPolicy.endMinutesFromMidnight
                )
            }
        )
    }

    private var endHourBinding: Binding<Int> {
        Binding(
            get: { model.quietHoursPolicy.endMinutesFromMidnight / 60 },
            set: { newHour in
                let minute = model.quietHoursPolicy.endMinutesFromMidnight % 60
                _ = model.setQuietHoursWindow(
                    startMinutes: model.quietHoursPolicy.startMinutesFromMidnight,
                    endMinutes: newHour * 60 + minute
                )
            }
        )
    }

    private var volumeCapEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.quietHoursPolicy.maxVolume != nil },
            set: { enabled in
                _ = model.setQuietHoursMaxVolume(enabled ? 0.5 : nil)
            }
        )
    }

    private var rateCapEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.quietHoursPolicy.maxRate != nil },
            set: { enabled in
                _ = model.setQuietHoursMaxRate(enabled ? 1.0 : nil)
            }
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Quiet Hours Schedule")
                        .font(.title2.bold())
                    Text(model.quietHoursStatusSummary)
                        .font(.caption)
                        .foregroundStyle(model.isQuietHoursActive ? .orange : .secondary)
                        .accessibilityIdentifier("quietHoursStatusSummary")
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeQuietHoursButton")
            }

            if let warning = model.quietHoursRecoveryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissQuietHoursRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Toggle("Enable Quiet Hours", isOn: Binding(
                get: { model.quietHoursPolicy.isEnabled },
                set: { model.setQuietHoursEnabled($0) }
            ))
            .accessibilityIdentifier("quietHoursEnableToggle")

            GroupBox("Schedule Window") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 16) {
                        Picker("Start Hour", selection: startHourBinding) {
                            ForEach(hourOptions, id: \.self) { hour in
                                Text(String(format: "%02d:00", hour)).tag(hour)
                            }
                        }
                        Picker("End Hour", selection: endHourBinding) {
                            ForEach(hourOptions, id: \.self) { hour in
                                Text(String(format: "%02d:00", hour)).tag(hour)
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        ForEach(QuietHoursWeekday.allCases) { day in
                            let selected = model.quietHoursPolicy.activeWeekdays.contains(day)
                            Button(day.shortTitle) {
                                _ = model.toggleQuietHoursWeekday(day)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(selected ? Color.accentColor : Color.secondary.opacity(0.35))
                        }
                    }
                }
                .padding(.top, 4)
            }

            GroupBox("Bedtime Safeguards") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Auto-Arm Sleep Timer", selection: Binding(
                        get: { model.quietHoursPolicy.autoSleepMinutes },
                        set: { _ = model.setQuietHoursAutoSleepMinutes($0) }
                    )) {
                        ForEach(autoSleepOptions, id: \.self) { minutes in
                            Text(minutes == 0 ? "Off" : "\(minutes) minutes").tag(minutes)
                        }
                    }

                    HStack {
                        Toggle("Cap Volume", isOn: volumeCapEnabledBinding)
                        if let cap = model.quietHoursPolicy.maxVolume {
                            Slider(
                                value: Binding(
                                    get: { Double(cap) },
                                    set: { _ = model.setQuietHoursMaxVolume(Float($0)) }
                                ),
                                in: 0.1...1.0,
                                step: 0.05
                            )
                            Text("\(Int((cap * 100).rounded()))%")
                                .monospacedDigit()
                                .frame(width: 44, alignment: .trailing)
                        }
                    }

                    HStack {
                        Toggle("Cap Playback Speed", isOn: rateCapEnabledBinding)
                        if let cap = model.quietHoursPolicy.maxRate {
                            Slider(
                                value: Binding(
                                    get: { Double(cap) },
                                    set: { _ = model.setQuietHoursMaxRate(Float($0)) }
                                ),
                                in: 0.5...2.0,
                                step: 0.25
                            )
                            Text(String(format: "%.2g×", cap))
                                .monospacedDigit()
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }
                .padding(.top, 4)
            }

            HStack(spacing: 10) {
                Button("Apply Guards Now") {
                    _ = model.applyQuietHoursGuardsIfNeeded()
                }
                .disabled(!model.isQuietHoursActive)
                .accessibilityIdentifier("applyQuietHoursButton")

                if case .snoozed = model.quietHoursEvaluation {
                    Button("Resume Quiet Hours") {
                        model.clearQuietHoursSnooze()
                    }
                } else {
                    Button("Snooze Tonight") {
                        _ = model.snoozeQuietHoursForCurrentWindow()
                    }
                    .disabled(!model.isQuietHoursActive)
                    .accessibilityIdentifier("snoozeQuietHoursButton")
                }
                Spacer()
            }

            if let error = model.quietHoursErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("quietHoursErrorText")
            } else if let status = model.quietHoursStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("quietHoursStatusText")
            }
        }
        .padding(16)
        .frame(minWidth: 540, minHeight: 420)
        .accessibilityIdentifier("quietHoursSheet")
    }
}
