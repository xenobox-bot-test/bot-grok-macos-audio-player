import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct WeeklyStudyPlanView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var plan: WeeklyStudyPlanModel
    private let onClose: () -> Void
    @State private var goalDraft: WeeklyStudyGoal?
    @State private var editingEntryID: UUID?
    @State private var activity: WeeklyStudyActivity = .listening
    @State private var minutes = "15"
    @State private var entryDate = Date()
    @State private var trackID: UUID?
    @State private var completed = false
    @State private var note = ""
    @State private var confirmsDelete = false

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.plan = model.weeklyStudyPlan
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Weekly Study Plan").font(.headline)
                Spacer()
                Button("Close") {
                    if plan.loadFailed || plan.flush() {
                        onClose()
                    }
                }
                .keyboardShortcut(.cancelAction)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    goalPicker
                    if goalDraft != nil {
                        goalEditor
                    } else if let goal = plan.selectedGoal, let progress = plan.progress {
                        Group {
                            goalHeader(goal)
                            progressView(goal, progress)
                            Divider()
                            schedule(progress)
                        }
                        Group {
                            Divider()
                            timerView(goal)
                            Divider()
                            activityEditor(goal)
                        }
                        Group {
                            Divider()
                            episodes(goal)
                            Divider()
                            history
                        }
                    } else {
                        Text("Create a goal for one show or for your entire library to plan listening and study each week.")
                            .foregroundStyle(.secondary)
                    }
                    Divider()
                    Toggle("Record playback automatically", isOn: Binding(
                        get: { plan.saved.recordPlaybackAutomatically },
                        set: { _ = plan.setAutomaticRecording($0) }
                    ))
                }
                .padding(.trailing, 4)
                .disabled(plan.loadFailed)
            }
            messages
        }
        .padding(14)
        .frame(width: 640, height: 700)
        .onAppear {
            plan.open(player: model)
            entryDate = plan.now
        }
        .onDisappear { _ = plan.flush() }
        .confirmationDialog("Delete this study goal?", isPresented: $confirmsDelete) {
            Button("Delete Goal", role: .destructive) {
                if let id = plan.selectedGoal?.id, plan.deleteGoal(id) {
                    clearEntry()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Activity that is not used by another goal will also be deleted.")
        }
        .accessibilityIdentifier("weeklyStudyPlanView")
    }

    private var goalPicker: some View {
        HStack {
            if !plan.saved.goals.isEmpty {
                Picker("Goal", selection: Binding<UUID?>(
                    get: { plan.saved.selectedGoalID },
                    set: { id in
                        if let id, plan.select(id) {
                            clearEntry()
                        }
                    }
                )) {
                    ForEach(plan.saved.goals) { goal in
                        Text(goal.showName + (goal.paused ? " (Paused)" : "")).tag(Optional(goal.id))
                    }
                }
                .disabled(goalDraft != nil)
            }
            Spacer()
            Button("New Goal") {
                let current = model.currentTrack
                let key = current.map { WeeklyStudyState.showKey(for: $0) }
                let existing = plan.saved.goals.contains { $0.showKey == key }
                if let current, !existing {
                    goalDraft = WeeklyStudyGoal(
                        showKey: key,
                        showName: ShowIdentity.name(for: current) ?? "No Show or Artist",
                        createdAt: plan.now
                    )
                } else {
                    goalDraft = WeeklyStudyGoal(showKey: nil, showName: "All Shows", createdAt: plan.now)
                }
            }
            .disabled(goalDraft != nil)
        }
    }

    private func draft<Value>(_ keyPath: WritableKeyPath<WeeklyStudyGoal, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { goalDraft?[keyPath: keyPath] ?? fallback },
            set: { goalDraft?[keyPath: keyPath] = $0 }
        )
    }

    private var goalEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Goal Settings").font(.subheadline.weight(.semibold))
            Picker("Show", selection: Binding<String?>(
                get: { goalDraft?.showKey },
                set: { key in
                    goalDraft?.showKey = key
                    if let key {
                        goalDraft?.showName = plan.shows.first(where: { $0.id == key })?.name ?? "No Show or Artist"
                    } else {
                        goalDraft?.showName = "All Shows"
                    }
                }
            )) {
                Text("All Shows").tag(String?.none)
                ForEach(plan.shows) { show in
                    Text(show.name).tag(Optional(show.id))
                }
                if let draft = goalDraft, let key = draft.showKey,
                   !plan.shows.contains(where: { $0.id == key }) {
                    Text(draft.showName).tag(Optional(key))
                }
            }
            .disabled(goalDraft.map { plan.saved.goal($0.id) != nil } ?? false)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Daily listening (minutes)")
                    TextField("Minutes", value: draft(\.dailyListeningMinutes, fallback: 0), format: .number)
                }
                GridRow {
                    Text("Daily study (minutes)")
                    TextField("Minutes", value: draft(\.dailyStudyMinutes, fallback: 0), format: .number)
                }
                GridRow {
                    Text("Weekly listening (minutes)")
                    TextField("Minutes", value: draft(\.weeklyListeningMinutes, fallback: 0), format: .number)
                }
                GridRow {
                    Text("Weekly study (minutes)")
                    TextField("Minutes", value: draft(\.weeklyStudyMinutes, fallback: 0), format: .number)
                }
                GridRow {
                    Text("Episodes per week")
                    TextField("Episodes", value: draft(\.weeklyEpisodes, fallback: 0), format: .number)
                }
                GridRow {
                    Text("Maximum minutes per day")
                    TextField("Minutes", value: draft(\.maximumDailyMinutes, fallback: 120), format: .number)
                }
            }
            .textFieldStyle(.roundedBorder)

            HStack {
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { weekday in
                    Toggle(Calendar.current.shortWeekdaySymbols[weekday - 1], isOn: Binding(
                        get: { goalDraft?.weekdays.contains(weekday) ?? false },
                        set: { enabled in
                            guard var days = goalDraft?.weekdays else { return }
                            days.removeAll { $0 == weekday }
                            if enabled { days.append(weekday) }
                            goalDraft?.weekdays = days.sorted()
                        }
                    ))
                    .toggleStyle(.checkbox)
                }
            }
            Text("Enter 0 to turn off an individual target. Weeks start on Monday.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { goalDraft = nil }
                Button("Save Goal") {
                    if let draft = goalDraft, plan.saveGoal(draft) {
                        goalDraft = nil
                        clearEntry()
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func goalHeader(_ goal: WeeklyStudyGoal) -> some View {
        HStack {
            Text(goal.showName).font(.title3.weight(.semibold))
            if goal.paused {
                Text("Paused").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Edit Goal") { goalDraft = goal }
            Button(goal.paused ? "Resume" : "Pause") {
                _ = plan.setPaused(goal.id, paused: !goal.paused)
            }
            Button("Export") { exportPlan() }
            Button(role: .destructive) {
                confirmsDelete = true
            } label: {
                Image(systemName: "trash")
            }
            .help("Delete this study goal")
        }
    }

    private func progressView(_ goal: WeeklyStudyGoal, _ progress: WeeklyStudyProgress) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("\(progress.currentStreak) day streak", systemImage: "flame")
                Spacer()
                Text("Longest: \(progress.longestStreak)")
                Spacer()
                Text(progress.weeklyCompleted ? "Weekly goal completed" : "\(Int((progress.fraction * 100).rounded()))% of weekly goal")
            }
            ProgressView(value: progress.fraction)
            metric("Today's listening", seconds: progress.today.listeningSeconds, target: goal.dailyListeningMinutes)
            metric("Today's study", seconds: progress.today.studySeconds, target: goal.dailyStudyMinutes)
            metric("This week's listening", seconds: progress.week.listeningSeconds, target: goal.weeklyListeningMinutes)
            metric("This week's study", seconds: progress.week.studySeconds, target: goal.weeklyStudyMinutes)
            Text("Completed episodes this week: \(progress.week.completedEpisodes) of \(goal.weeklyEpisodes)")
                .font(.caption)
            HStack(spacing: 6) {
                ForEach(progress.days) { day in
                    VStack(spacing: 3) {
                        Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                        Image(systemName: day.completed ? "checkmark.circle.fill" : (day.isStudyDay ? "circle" : "moon.zzz"))
                            .foregroundStyle(day.completed ? Color.green : Color.secondary)
                        Text("\(Int(((day.totals.listeningSeconds + day.totals.studySeconds) / 60).rounded())) min")
                    }
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func metric(_ title: String, seconds: TimeInterval, target: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(target == 0 ? "\(format(seconds)) min, no target" : "\(format(seconds)) of \(target) min")
                .monospacedDigit()
        }
        .font(.caption)
    }

    private func format(_ seconds: TimeInterval) -> String {
        String(format: "%.1f", seconds / 60)
    }

    private func schedule(_ progress: WeeklyStudyProgress) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Remaining Schedule").font(.subheadline.weight(.semibold))
            if progress.weeklyCompleted {
                Text("You completed every target for this week.").foregroundStyle(.secondary)
            } else if plan.selectedGoal?.paused == true {
                Text("Resume this goal to calculate a schedule.").foregroundStyle(.secondary)
            } else {
                ForEach(progress.catchUp.allocations) { allocation in
                    HStack {
                        Text(allocation.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        Spacer()
                        Text("\(format(allocation.listeningSeconds)) min listening")
                        Text("\(format(allocation.studySeconds)) min study")
                        if allocation.episodes > 0 {
                            Text("\(allocation.episodes) ep.")
                        }
                    }
                    .font(.caption)
                }
                if !progress.catchUp.fits {
                    Text("Exceeds the time left this week by \(format(progress.catchUp.unallocatedListeningSeconds)) listening minutes, \(format(progress.catchUp.unallocatedStudySeconds)) study minutes and \(progress.catchUp.unallocatedEpisodes) episodes. Add study days, raise the daily maximum or adjust the goal.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func timerView(_ goal: WeeklyStudyGoal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Study Timer").font(.subheadline.weight(.semibold))
            if let timer = plan.timer {
                HStack {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(TimeFormatting.clock(timer.elapsed(at: plan.now)))
                            .font(.title3.monospacedDigit())
                    }
                    Text(plan.saved.goal(timer.goalID)?.showName ?? "")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(timer.resumedAt == nil ? "Resume Timer" : "Pause Timer") {
                        plan.toggleTimerPause()
                    }
                    Button("Save Session") { _ = plan.finishTimer() }
                    Button("Discard") { plan.discardTimer() }
                }
            } else {
                Button("Start Study Timer") {
                    _ = plan.startTimer(trackID: trackID)
                }
                .disabled(goal.paused)
            }
        }
    }

    private func activityEditor(_ goal: WeeklyStudyGoal) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(editingEntryID == nil ? "Log Activity" : "Edit Activity")
                .font(.subheadline.weight(.semibold))
            HStack {
                Picker("Activity", selection: $activity) {
                    ForEach(WeeklyStudyActivity.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                TextField("Minutes", text: $minutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 80)
                Text("minutes")
            }
            HStack {
                Picker("Episode", selection: $trackID) {
                    Text("No specific episode").tag(UUID?.none)
                    ForEach(plan.tracks(for: goal)) { track in
                        Text(model.displayTitle(for: track)).tag(Optional(track.id))
                    }
                }
                DatePicker("Date", selection: $entryDate, in: ...max(plan.now, entryDate), displayedComponents: [.date, .hourAndMinute])
            }
            if activity == .listening {
                Toggle("Completed this episode", isOn: $completed)
                    .disabled(trackID == nil)
            }
            TextField("Note (optional)", text: $note)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Use Current Time") { entryDate = plan.now }
                Spacer()
                if editingEntryID != nil {
                    Button("Cancel Edit") { clearEntry() }
                }
                Button(editingEntryID == nil ? "Log Activity" : "Save Changes") {
                    if plan.log(
                        entryID: editingEntryID,
                        activity: activity,
                        minutesText: minutes,
                        date: entryDate,
                        trackID: trackID,
                        completed: activity == .listening && completed,
                        note: note
                    ) {
                        clearEntry()
                    }
                }
                .disabled(goal.paused)
            }
        }
    }

    private func episodes(_ goal: WeeklyStudyGoal) -> some View {
        DisclosureGroup("Episodes (\(plan.tracks(for: goal).count))") {
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(plan.tracks(for: goal)) { track in
                    HStack {
                        Text(model.displayTitle(for: track)).lineLimit(1)
                        Spacer()
                        if plan.saved.entries.contains(where: {
                            $0.trackID == track.id && $0.completedEpisodes > 0
                        }) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                        Button("Play") { _ = plan.play(track.id) }
                            .disabled(goal.paused)
                        Button("Log") {
                            clearEntry()
                            trackID = track.id
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Activity History").font(.subheadline.weight(.semibold))
            if plan.selectedEntries.isEmpty {
                Text("No activity recorded yet").font(.caption).foregroundStyle(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(plan.selectedEntries.prefix(100)) { entry in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.trackTitle).lineLimit(1)
                            Text("\(entry.date.formatted(date: .abbreviated, time: .shortened))  \(entry.activity.title)  \(format(entry.seconds)) min\(entry.automatic ? "  Automatic" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                            if !entry.note.isEmpty {
                                Text(entry.note).font(.caption)
                            }
                        }
                        Spacer()
                        if !entry.automatic {
                            Button("Edit") {
                                editingEntryID = entry.id
                                activity = entry.activity
                                minutes = String(entry.seconds / 60)
                                entryDate = entry.date
                                trackID = entry.trackID
                                completed = entry.completedEpisodes > 0
                                note = entry.note
                            }
                        }
                        Button {
                            if plan.deleteEntry(entry.id), editingEntryID == entry.id {
                                clearEntry()
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .help("Delete this activity")
                    }
                }
            }
        }
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let error = plan.errorText {
                HStack(alignment: .top) {
                    Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if plan.loadFailed {
                        Button("Retry or Reset Saved Data") { _ = plan.recover() }
                    } else {
                        if plan.hasUnsavedPlayback {
                            Button("Retry Saving") { _ = plan.flush() }
                        }
                        Button("Dismiss") { plan.dismissError() }
                    }
                }
            }
            if let status = plan.statusText {
                Text(status).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }

    private func clearEntry() {
        editingEntryID = nil
        activity = .listening
        minutes = "15"
        entryDate = plan.now
        trackID = nil
        completed = false
        note = ""
    }

    private func exportPlan() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "Weekly Study Plan.md"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        _ = plan.export(to: url)
    }
}
