import SwiftUI
import AudioPlayerCore

public struct WakeUpAlarmView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onClose: () -> Void
    private let hourOptions = Array(0..<24)
    private let minuteOptions = Array(stride(from: 0, to: 60, by: 5))
    private let fadeOptions = [0, 10, 30, 60, 120]
    private let snoozeOptions = [5, 9, 10, 15, 20, 30]
    private let graceOptions = [5, 10, 15, 30, 60]

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    private var hourBinding: Binding<Int> {
        Binding(
            get: { model.wakeUpAlarmSettings.minutesFromMidnight / 60 },
            set: { model.setWakeUpAlarmTime(hour: $0, minute: model.wakeUpAlarmSettings.minutesFromMidnight % 60) }
        )
    }

    private var minuteBinding: Binding<Int> {
        Binding(
            get: { model.wakeUpAlarmSettings.minutesFromMidnight % 60 },
            set: { model.setWakeUpAlarmTime(hour: model.wakeUpAlarmSettings.minutesFromMidnight / 60, minute: $0) }
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wake-Up Alarm")
                        .font(.title2.bold())
                    Text(model.wakeUpAlarmStatusSummary)
                        .font(.caption)
                        .foregroundStyle(model.isWakeUpAlarmRinging ? Color.orange : Color.secondary)
                        .accessibilityIdentifier("wakeUpAlarmStatusSummary")
                }
                Spacer()
                Button("Done", action: onClose)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("closeWakeUpAlarmButton")
            }

            if let warning = model.wakeUpAlarmRecoveryWarningText {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.orange)
                    Text(warning)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { model.dismissWakeUpAlarmRecoveryWarning() }
                        .buttonStyle(.borderless)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            Toggle("Enable Wake-Up Alarm", isOn: Binding(
                get: { model.wakeUpAlarmSettings.isEnabled },
                set: { model.setWakeUpAlarmEnabled($0) }
            ))
            .accessibilityIdentifier("wakeUpAlarmEnableToggle")

            GroupBox("Alarm Time") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 16) {
                        Picker("Hour", selection: hourBinding) {
                            ForEach(hourOptions, id: \.self) { hour in
                                Text(String(format: "%02d", hour)).tag(hour)
                            }
                        }
                        Picker("Minute", selection: minuteBinding) {
                            ForEach(minuteOptions.contains(minuteBinding.wrappedValue) ? minuteOptions : (minuteOptions + [minuteBinding.wrappedValue]).sorted(), id: \.self) { minute in
                                Text(String(format: "%02d", minute)).tag(minute)
                            }
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach(WakeUpAlarmWeekday.allCases) { day in
                            let selected = model.wakeUpAlarmSettings.activeWeekdays.contains(day)
                            Button(day.shortTitle) {
                                _ = model.toggleWakeUpAlarmWeekday(day)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(selected ? Color.accentColor : Color.secondary.opacity(0.35))
                            .accessibilityIdentifier("wakeUpAlarmDay_\(day.shortTitle)")
                        }
                        Spacer()
                        Button("Weekdays") { model.setWakeUpAlarmWeekdays([.monday, .tuesday, .wednesday, .thursday, .friday]) }
                        Button("Every Day") { model.setWakeUpAlarmWeekdays(WakeUpAlarmWeekday.allCases) }
                    }
                }
                .padding(.top, 4)
            }

            GroupBox("What Plays") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Source", selection: Binding(
                        get: { model.wakeUpAlarmSettings.source },
                        set: { model.setWakeUpAlarmSource($0) }
                    )) {
                        ForEach(WakeUpAlarmSource.allCases) { source in
                            Text(source.title).tag(source)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("wakeUpAlarmSourcePicker")

                    if model.wakeUpAlarmSettings.source == .chosenTrack {
                        Picker("Track", selection: Binding<UUID?>(
                            get: { model.wakeUpAlarmSettings.chosenTrackID },
                            set: { _ = model.setWakeUpAlarmChosenTrack(trackID: $0) }
                        )) {
                            Text("None").tag(UUID?.none)
                            ForEach(model.library) { track in
                                Text(track.title).tag(Optional(track.id))
                            }
                        }
                        .accessibilityIdentifier("wakeUpAlarmTrackPicker")
                    }

                    Picker("Fade In", selection: Binding(
                        get: { model.wakeUpAlarmSettings.fadeInSeconds },
                        set: { model.setWakeUpAlarmFadeInSeconds($0) }
                    )) {
                        ForEach(fadeOptions.contains(model.wakeUpAlarmSettings.fadeInSeconds) ? fadeOptions : (fadeOptions + [model.wakeUpAlarmSettings.fadeInSeconds]).sorted(), id: \.self) { seconds in
                            Text(seconds == 0 ? "Off" : "\(seconds) seconds").tag(seconds)
                        }
                    }

                    Picker("Snooze Length", selection: Binding(
                        get: { model.wakeUpAlarmSettings.snoozeMinutes },
                        set: { model.setWakeUpAlarmSnoozeMinutes($0) }
                    )) {
                        ForEach(snoozeOptions.contains(model.wakeUpAlarmSettings.snoozeMinutes) ? snoozeOptions : (snoozeOptions + [model.wakeUpAlarmSettings.snoozeMinutes]).sorted(), id: \.self) { minutes in
                            Text("\(minutes) minutes").tag(minutes)
                        }
                    }

                    Picker("Still Ring If Late By Up To", selection: Binding(
                        get: { model.wakeUpAlarmSettings.graceMinutes },
                        set: { model.setWakeUpAlarmGraceMinutes($0) }
                    )) {
                        ForEach(graceOptions.contains(model.wakeUpAlarmSettings.graceMinutes) ? graceOptions : (graceOptions + [model.wakeUpAlarmSettings.graceMinutes]).sorted(), id: \.self) { minutes in
                            Text("\(minutes) minutes").tag(minutes)
                        }
                    }
                }
                .padding(.top, 4)
            }

            HStack(spacing: 10) {
                if model.isWakeUpAlarmRinging {
                    Button("Snooze") { _ = model.snoozeWakeUpAlarm() }
                        .accessibilityIdentifier("snoozeWakeUpAlarmButton")
                    Button("Dismiss Alarm") { _ = model.dismissWakeUpAlarm() }
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("dismissWakeUpAlarmButton")
                } else {
                    Button("Ring Now") { _ = model.ringWakeUpAlarmNow() }
                        .accessibilityIdentifier("ringWakeUpAlarmNowButton")
                    if model.isWakeUpAlarmSnoozed {
                        Button("Cancel Snooze") { _ = model.cancelWakeUpAlarmSnooze() }
                            .accessibilityIdentifier("cancelWakeUpAlarmSnoozeButton")
                    }
                }
                Spacer()
            }

            if let error = model.wakeUpAlarmErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color.red)
                    .accessibilityIdentifier("wakeUpAlarmErrorText")
            } else if let status = model.wakeUpAlarmStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .accessibilityIdentifier("wakeUpAlarmStatusText")
            }
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 460)
        .accessibilityIdentifier("wakeUpAlarmSheet")
    }
}
