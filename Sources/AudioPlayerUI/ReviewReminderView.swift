import Combine
import SwiftUI
import AudioPlayerCore

struct ReviewReminderMonitoring: ViewModifier {
    let player: PlayerViewModel
    @ObservedObject var replay: ReviewReplayModel

    func body(content: Content) -> some View {
        content
            .task {
                replay.connectReminderPlayer(player)
                while !Task.isCancelled {
                    replay.reminders.refresh()
                    do {
                        try await Task.sleep(nanoseconds: 5_000_000_000)
                    } catch {
                        return
                    }
                }
            }
            .onReceive(replay.$saved.dropFirst()) { _ in
                Task { @MainActor in
                    await Task.yield()
                    replay.reminders.refresh()
                }
            }
    }
}

struct ReviewReminderBanner: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var reminders: ReviewReminderModel
    let onStart: () -> Void
    let onSettings: () -> Void
    @State private var expanded = false

    init(
        replay: ReviewReplayModel,
        onStart: @escaping () -> Void,
        onSettings: @escaping () -> Void
    ) {
        self.replay = replay
        self.reminders = replay.reminders
        self.onStart = onStart
        self.onSettings = onSettings
    }

    var body: some View {
        if reminders.isBannerVisible {
            let summary = reminders.summary()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: "bell.badge")
                        .font(.title3)
                        .foregroundColor(.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(summary.headline).fontWeight(.semibold)
                        Text("About \(ReviewReplayTime.format(summary.listeningTime.rounded(.up))) of listening, \(summary.newCount) new")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button(expanded ? "Hide Clips" : "Preview Clips") {
                        expanded.toggle()
                    }
                    Button("Start Review", action: onStart)
                        .buttonStyle(.borderedProminent)
                        .disabled(!replay.canEdit)
                        .accessibilityIdentifier("reviewReminderStartButton")
                    Menu("Snooze") {
                        Button("Snooze \(reminders.state.preferences.snoozeMinutes) minutes") {
                            _ = reminders.snooze()
                        }
                        if reminders.state.preferences.snoozeMinutes != 60 {
                            Button("Snooze 1 hour") { _ = reminders.snooze(minutes: 60) }
                        }
                        Button("Tomorrow") { _ = reminders.snoozeUntilTomorrow() }
                        Divider()
                        Button("Pause for 3 days") { _ = reminders.pause(days: 3) }
                    }
                    .fixedSize()
                    Button("Dismiss for Today") { _ = reminders.dismiss() }
                        .accessibilityIdentifier("reviewReminderDismissButton")
                    Button(action: onSettings) {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .help("Review reminder settings")
                    .accessibilityLabel("Review reminder settings")
                }
                if expanded {
                    ReviewReminderClipList(summary: summary, date: reminders.now)
                }
                if let error = reminders.errorText {
                    Text(error).font(.caption).foregroundColor(.red)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.accentColor.opacity(0.09))
            .accessibilityIdentifier("reviewReminderBanner")
        }
    }
}

struct ReviewReminderClipList: View {
    let summary: ReviewReminderSummary
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(summary.items.prefix(5))) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.clip.source.episodeTitle).fontWeight(.medium)
                        Text("\(ReviewReplayTime.format(item.clip.start)) to \(ReviewReplayTime.format(item.clip.end)), \(item.playlistTitle)")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(item.status(at: date)).font(.caption).foregroundColor(.secondary)
                }
            }
            if summary.items.count > 5 {
                Text("\(summary.items.count - 5) more clips in this review")
                    .font(.caption).foregroundColor(.secondary)
            }
            if summary.items.isEmpty {
                Text("No available clips are due at this time.")
                    .font(.caption).foregroundColor(.secondary)
            }
            if summary.unavailable > 0 {
                Text("\(summary.unavailable) due clips have unavailable audio and will not trigger a reminder.")
                    .font(.caption).foregroundColor(.orange)
            }
            if summary.excludedByLimit > 0 {
                Text("\(summary.excludedByLimit) due clips are outside your listening limit.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }
}

struct ReviewReminderSettingsView: View {
    @ObservedObject var replay: ReviewReplayModel
    @ObservedObject var reminders: ReviewReminderModel
    let onClose: () -> Void
    let onStart: () -> Void

    @State private var draft: ReviewReminderPreferences
    @State private var savedMessage: String?
    @State private var confirmsReset = false
    @State private var selectedDay = 0

    init(replay: ReviewReplayModel, onClose: @escaping () -> Void, onStart: @escaping () -> Void) {
        self.replay = replay
        self.reminders = replay.reminders
        self.onClose = onClose
        self.onStart = onStart
        _draft = State(initialValue: replay.reminders.state.preferences)
    }

    private var validationError: String? {
        do {
            try draft.validate()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Review Reminders").font(.title3.bold())
                            Text("Get an in-app reminder on days when your podcast clips are due.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Back to Playlist", action: onClose)
                    }
                    if let error = reminders.errorText {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                            if reminders.loadFailed {
                                HStack {
                                    Button("Retry") {
                                        reminders.reload()
                                        if !reminders.loadFailed {
                                            draft = reminders.state.preferences
                                            reminders.refresh()
                                        }
                                    }
                                    Button("Reset Reminders") { confirmsReset = true }
                                }
                            }
                        }
                    }
                    status
                    Divider()
                    settings.disabled(reminders.loadFailed)
                    Divider()
                    preview
                    Divider()
                    history
                }
                .padding(.trailing, 6)
            }
        }
        .confirmationDialog("Reset review reminders?", isPresented: $confirmsReset) {
            Button("Reset Reminders", role: .destructive) {
                if reminders.reset() {
                    draft = reminders.state.preferences
                    savedMessage = nil
                }
            }
        } message: {
            Text("Reminder settings and history will be cleared. Your review clips and learning progress will stay unchanged.")
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(statusText, systemImage: reminders.state.preferences.enabled ? "bell" : "bell.slash")
                .font(.headline)
            HStack {
                if reminders.isBannerVisible {
                    Button("Start Review", action: onStart).disabled(!replay.canEdit)
                    Button("Snooze") { _ = reminders.snooze() }
                    Button("Dismiss for Today") { _ = reminders.dismiss() }
                }
                if reminders.state.snoozedUntil != nil {
                    Button("End Snooze") { _ = reminders.cancelSnooze() }
                    Button("Dismiss for Today") { _ = reminders.dismiss() }
                }
                if reminders.state.pausedUntil != nil {
                    Button("Resume Reminders") { _ = reminders.resume() }
                } else if reminders.state.preferences.enabled {
                    Menu("Pause Reminders") {
                        Button("Rest of Today") { _ = reminders.pause(days: 1) }
                        Button("3 Days, Including Today") { _ = reminders.pause(days: 3) }
                        Button("7 Days, Including Today") { _ = reminders.pause(days: 7) }
                    }
                    .fixedSize()
                }
                if canRearm {
                    Button("Allow Another Reminder Today") { _ = reminders.rearmToday() }
                }
            }
            .disabled(reminders.loadFailed)
            Text("Reminders appear while the app is open. Snoozing or dismissing a reminder does not change when your clips are due.")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }

    private var canRearm: Bool {
        let state = reminders.state
        return state.preferences.enabled && state.active == nil && state.snoozedUntil == nil
            && state.pausedUntil == nil
            && state.handledDay == ReviewReminderState.dayKey(reminders.now, calendar: reminders.calendar())
    }

    private var statusText: String {
        let state = reminders.state
        if !state.preferences.enabled { return "Review reminders are off" }
        if let paused = state.pausedUntil, paused > reminders.now {
            return "Paused until \(paused.formatted(date: .abbreviated, time: .shortened))"
        }
        if reminders.isBannerVisible { return "Your review reminder is ready" }
        if reminders.isWaitingForPlayback { return "Waiting until audio playback stops" }
        if let snooze = state.snoozedUntil, snooze > reminders.now {
            return "Snoozed until \(snooze.formatted(date: .abbreviated, time: .shortened))"
        }
        if let next = reminders.nextReminder() {
            return "Next reminder: \(next.formatted(date: .abbreviated, time: .shortened))"
        }
        return "No upcoming reminder for your current review clips"
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                let calendar = reminders.calendar()
                var parts = calendar.dateComponents([.year, .month, .day], from: reminders.now)
                parts.hour = draft.hour
                parts.minute = draft.minute
                parts.second = 0
                return calendar.date(from: parts) ?? reminders.now
            },
            set: { value in
                let calendar = reminders.calendar()
                draft.hour = calendar.component(.hour, from: value)
                draft.minute = calendar.component(.minute, from: value)
            }
        )
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Enable review reminders", isOn: $draft.enabled)
                .accessibilityIdentifier("reviewReminderEnabledToggle")
            DatePicker("Reminder time", selection: timeBinding, displayedComponents: .hourAndMinute)
                .frame(width: 260)

            VStack(alignment: .leading, spacing: 6) {
                Text("Quiet days").fontWeight(.medium)
                HStack {
                    ForEach(1...7, id: \.self) { day in
                        Toggle(weekdayName(day), isOn: Binding(
                            get: { draft.quietWeekdays.contains(day) },
                            set: { quiet in
                                if quiet {
                                    draft.quietWeekdays.insert(day)
                                } else {
                                    draft.quietWeekdays.remove(day)
                                }
                            }
                        ))
                        .toggleStyle(.button)
                    }
                }
                Text("Selected days stay quiet. Unfinished reviews carry over to your next reminder day.")
                    .font(.caption).foregroundColor(.secondary)
            }

            Toggle("Use quiet hours", isOn: $draft.quietHoursEnabled)
            if draft.quietHoursEnabled {
                HStack {
                    hourPicker("From", selection: $draft.quietStartHour)
                    hourPicker("Until", selection: $draft.quietEndHour)
                }
                if draft.quietStartHour > draft.quietEndHour && draft.hour >= draft.quietStartHour {
                    Text("Your reminder time is during overnight quiet hours. Reminders will appear when quiet hours end the next morning.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }

            Picker("Clips", selection: $draft.playlistID) {
                Text("All Review Playlists").tag(UUID?.none)
                ForEach(replay.saved.playlists) { playlist in
                    Text(playlist.title).tag(Optional(playlist.id))
                }
                if let id = draft.playlistID, !replay.saved.playlists.contains(where: { $0.id == id }) {
                    Text("Deleted Playlist").tag(Optional(id))
                }
            }
            .frame(maxWidth: 420)

            Toggle("Include new clips that I have not reviewed yet", isOn: $draft.includeNewClips)
            Toggle("Wait until audio playback stops before showing a reminder", isOn: $draft.deferWhilePlaying)
            Stepper(value: $draft.minimumClips, in: 1...50) {
                Text("Remind me when at least \(draft.minimumClips) \(draft.minimumClips == 1 ? "clip is" : "clips are") due")
            }
            HStack {
                Picker("Snooze", selection: $draft.snoozeMinutes) {
                    ForEach(snoozeOptions, id: \.self) { minutes in
                        Text("\(minutes) minutes").tag(minutes)
                    }
                }
                .frame(width: 220)
                Picker("Listening Limit", selection: $draft.listeningMinutes) {
                    ForEach(listeningOptions, id: \.self) { minutes in
                        Text(minutes == 0 ? "No Limit" : "\(minutes) minutes").tag(minutes)
                    }
                }
                .frame(width: 260)
            }

            if let validationError {
                Text(validationError).font(.caption).foregroundColor(.red)
            }
            HStack {
                Button("Save Reminder Settings") {
                    if reminders.save(draft) {
                        savedMessage = "Review reminder settings saved"
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(validationError != nil || draft == reminders.state.preferences)
                .accessibilityIdentifier("reviewReminderSaveButton")
                Button("Revert Changes") {
                    draft = reminders.state.preferences
                    savedMessage = nil
                }
                .disabled(draft == reminders.state.preferences)
                if let savedMessage, draft == reminders.state.preferences {
                    Text(savedMessage).font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }

    private var snoozeOptions: [Int] {
        Array(Set([5, 10, 15, 30, 60, 120, draft.snoozeMinutes])).sorted()
    }

    private var listeningOptions: [Int] {
        Array(Set([0, 5, 10, 15, 30, draft.listeningMinutes])).sorted()
    }

    private func weekdayName(_ day: Int) -> String {
        let symbols = reminders.calendar().shortWeekdaySymbols
        guard symbols.indices.contains(day - 1) else { return "\(day)" }
        return symbols[day - 1]
    }

    private func hourPicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(0..<24, id: \.self) { hour in
                Text(String(format: "%02d:00", hour)).tag(hour)
            }
        }
        .frame(width: 180)
    }

    private var preview: some View {
        let days = reminders.forecast(preferences: draft)
        let selected = days.first(where: { $0.id == selectedDay }) ?? days.first
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Next 7 Days").font(.headline)
                Spacer()
                if draft != reminders.state.preferences {
                    Text("Preview of unsaved settings").font(.caption).foregroundColor(.orange)
                }
            }
            HStack(alignment: .top, spacing: 6) {
                ForEach(days) { day in
                    Button {
                        selectedDay = day.id
                    } label: {
                        VStack(spacing: 4) {
                            Text(day.id == 0 ? "Today" : day.date.formatted(.dateTime.weekday(.abbreviated)))
                                .font(.caption.bold())
                            Text("\(day.summary.items.count)").font(.title3.bold()).monospacedDigit()
                            Text(day.reminderAt.map { $0.formatted(date: .omitted, time: .shortened) } ?? day.status)
                                .font(.caption2)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 70)
                        .padding(.vertical, 4)
                        .background(selectedDay == day.id ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.05))
                        .cornerRadius(6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let selected {
                Text("\(selected.date.formatted(date: .complete, time: .omitted)): \(selected.status)")
                    .font(.subheadline.bold())
                Text("\(selected.summary.headline), about \(ReviewReplayTime.format(selected.summary.listeningTime.rounded(.up))) of listening")
                    .font(.caption).foregroundColor(.secondary)
                ReviewReminderClipList(summary: selected.summary, date: selected.reminderAt ?? max(reminders.now, selected.date))
            }
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent Reminder Activity").font(.headline)
                Spacer()
                Button("Clear Activity") { _ = reminders.clearHistory() }
                    .disabled(reminders.state.history.isEmpty || reminders.loadFailed)
            }
            if reminders.state.history.isEmpty {
                Text("No reminder activity yet.").font(.caption).foregroundColor(.secondary)
            }
            ForEach(reminders.state.history.prefix(10)) { event in
                HStack {
                    Text(event.action.rawValue)
                    Spacer()
                    if event.clipCount > 0 {
                        Text("\(event.clipCount) \(event.clipCount == 1 ? "clip" : "clips")")
                            .foregroundColor(.secondary)
                    }
                    Text(event.date.formatted(date: .abbreviated, time: .shortened))
                        .foregroundColor(.secondary)
                }
                .font(.caption)
            }
        }
    }
}

enum ReviewReminderDestination {
    case playlist
    case recall
    case settings
}
