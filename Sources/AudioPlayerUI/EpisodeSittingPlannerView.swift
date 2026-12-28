import SwiftUI
import AudioPlayerCore

public typealias EpisodeSittingPlannerModel = AudioProjectModel<EpisodeSittingProject>

fileprivate struct SittingBreakDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let point: SittingBreakPoint
}

fileprivate struct SittingEditDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let sitting: ListeningSitting
}

struct EpisodeSittingPlannerView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: EpisodeSittingPlannerModel
    let close: () -> Void

    @State private var breakDraft: SittingBreakDraft?
    @State private var sittingDraft: SittingEditDraft?
    @State private var confirmReset = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Episode Sitting Planner",
            introduction: "Divide a long episode into listening sittings that end at natural breaks. Playback stops after each sitting, and you can schedule the remaining sittings over several days.",
            close: close,
            make: { try EpisodeSittingProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                Divider()
                SittingSettingsView(model: model, project: project)
                    .id("\(project.id)-\(project.maximumListeningTime)-\(project.estimatedSpeed)-\(project.recapDuration)")
            }
            Group {
                Divider()
                breaks(project)
                Divider()
                SittingScheduleView(model: model, project: project)
                    .id("\(project.id)-\(project.scheduleStart?.timeIntervalSinceReferenceDate ?? 0)-\(project.daysBetweenSittings)-\(project.skipWeekends)")
                Divider()
                sittings(project)
            }
            Group {
                Divider()
                ListenerDocumentTransfer(
                    model: model, project: project, canExportText: !project.sittings.isEmpty,
                    importData: { try $0.importDocument($1, replacing: $2) },
                    exportJSON: { try $0.documentData() },
                    exportCSV: { $0.csvData() }
                )
                HStack {
                    Text("JSON transfers break points and planning settings. Rebuilding a plan keeps progress only for unchanged sittings.")
                        .font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Button("Export Plan…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "md") {
                            _ = model.export(project.id, to: url) { try $0.reportData() }
                        }
                    }
                    .disabled(project.sittings.isEmpty)
                }
            }
        }
        .sheet(item: $breakDraft) { value in
            SittingBreakEditor(draft: value, model: model, close: { breakDraft = nil })
        }
        .sheet(item: $sittingDraft) { value in
            SittingEditor(draft: value, model: model, close: { sittingDraft = nil })
        }
        .confirmationDialog("Reset progress for all sittings?", isPresented: $confirmReset) {
            Button("Reset Progress", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.resetProgress() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The plan and your notes will be kept.")
        }
    }

    @ViewBuilder
    private func breaks(_ project: EpisodeSittingProject) -> some View {
        HStack {
            Text("Natural Break Points").font(.headline)
            Spacer()
            Button("Use Episode Chapters") {
                let chapters = player.allKnownChapters.filter { $0.trackID == project.audio.trackID }
                var count = 0
                if model.edit(project.id, { count = try $0.addChapters(chapters) }) {
                    model.setStatus("Added \(count) break points from chapters")
                }
            }
            Button("Add Break Point") {
                var time = project.position
                if time < 0.1 || time > project.audio.end - 0.1 {
                    time = project.audio.end / 2
                }
                breakDraft = SittingBreakDraft(projectID: project.id,
                                               point: SittingBreakPoint(title: "", time: time))
            }
        }
        if project.breakPoints.isEmpty {
            Text("Without break points, the planner divides the episode by time.")
                .foregroundColor(.secondary)
        }
        ForEach(project.orderedBreakPoints) { point in
            HStack {
                Text(AudioToolText.format(point.time)).monospacedDigit().frame(width: 85, alignment: .leading)
                Text(point.title)
                if point.required {
                    Text("Required").font(.caption).foregroundColor(.orange)
                }
                Spacer()
                Button("Edit…") {
                    breakDraft = SittingBreakDraft(projectID: project.id, point: point)
                }
                Button {
                    _ = model.edit(project.id) { try $0.removeBreakPoint(point.id) }
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete break point \(point.title)")
            }
        }
    }

    @ViewBuilder
    private func sittings(_ project: EpisodeSittingProject) -> some View {
        HStack {
            Text("Listening Sittings").font(.headline)
            Spacer()
            if project.sittings.isEmpty {
                Button("Create Plan") {
                    _ = model.edit(project.id) { try $0.generatePlan() }
                }
            } else {
                Button("Rebuild Plan") {
                    _ = model.edit(project.id) { try $0.generatePlan() }
                }
                Button("Reset Progress…") { confirmReset = true }
            }
        }
        if project.sittings.isEmpty {
            Text("Create a plan to start listening in separate sittings.")
                .foregroundColor(.secondary)
        } else {
            ProgressView(value: Double(project.completedCount), total: Double(project.sittings.count)) {
                Text("\(project.completedCount) of \(project.sittings.count) sittings completed. Estimated time remaining: \(AudioToolText.format(project.remainingListeningTime))")
                    .font(.caption)
            }
        }
        let dates = project.scheduledDates()
        ForEach(Array(project.sittings.enumerated()), id: \.element.id) { index, sitting in
            sittingRow(index: index, sitting: sitting, project: project, date: dates[sitting.id])
        }
    }

    private func sittingRow(index: Int, sitting: ListeningSitting, project: EpisodeSittingProject,
                            date: Date?) -> some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: sitting.completed ? "checkmark.circle.fill" :
                            (project.currentSittingID == sitting.id ? "play.circle" : "circle"))
                        .foregroundColor(sitting.completed ? .green : .accentColor)
                    Text("Sitting \(index + 1)").bold()
                    Text(project.title(for: sitting)).foregroundColor(.secondary)
                    Spacer()
                    Text("\(AudioToolText.format(sitting.start)) to \(AudioToolText.format(sitting.end))")
                        .monospacedDigit()
                }
                HStack {
                    Text("Estimated listening time: \(AudioToolText.format(sitting.duration / project.estimatedSpeed))")
                    if !sitting.completed && sitting.position > sitting.start {
                        Text("Stopped at \(AudioToolText.format(sitting.position))")
                    }
                    Spacer()
                    if let date {
                        Text(date, style: .date)
                    }
                }
                .font(.caption).foregroundColor(.secondary)
                if !sitting.note.isEmpty {
                    Text(sitting.note).textSelection(.enabled)
                }
                HStack {
                    Button(sitting.completed ? "Listen Again" :
                            (sitting.position > sitting.start ? "Resume with Recap" : "Listen")) {
                        if model.edit(project.id, undo: false, { try $0.selectSitting(sitting.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Button(sitting.completed ? "Mark Incomplete" : "Mark Completed") {
                        _ = model.edit(project.id) {
                            try $0.setCompleted(sitting.id, completed: !sitting.completed)
                        }
                    }
                    Spacer()
                    Button("Notes and Split…") {
                        sittingDraft = SittingEditDraft(projectID: project.id, sitting: sitting)
                    }
                    Menu("More") {
                        Button("Restart Sitting") {
                            _ = model.edit(project.id) { try $0.selectSitting(sitting.id, restart: true) }
                        }
                        Button("Merge with Next Sitting") {
                            _ = model.edit(project.id) { try $0.mergeWithNext(sitting.id) }
                        }
                        .disabled(index + 1 >= project.sittings.count)
                    }
                    .fixedSize()
                }
            }
            .padding(4)
        }
    }
}

private struct SittingSettingsView: View {
    @ObservedObject var model: EpisodeSittingPlannerModel
    let project: EpisodeSittingProject

    @State private var minutes: String
    @State private var speed: Double
    @State private var recap: String

    init(model: EpisodeSittingPlannerModel, project: EpisodeSittingProject) {
        self.model = model
        self.project = project
        _minutes = State(initialValue: String(project.maximumListeningTime / 60))
        _speed = State(initialValue: project.estimatedSpeed)
        _recap = State(initialValue: String(project.recapDuration))
    }

    var body: some View {
        GroupBox("Planning Settings") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Maximum minutes")
                    TextField("Minutes", text: $minutes)
                        .textFieldStyle(.roundedBorder).frame(width: 75)
                    Picker("Estimated speed", selection: $speed) {
                        ForEach(Array(Set([0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0, speed])).sorted(), id: \.self) { value in
                            Text(String(format: "%g×", value)).tag(value)
                        }
                    }
                    .frame(maxWidth: 220)
                    Text("Recap seconds")
                    TextField("Seconds", text: $recap)
                        .textFieldStyle(.roundedBorder).frame(width: 65)
                    Button("Apply and Plan") { apply() }
                }
                Text("Estimated speed is used only to calculate the plan. Set the actual playback speed in the main player.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(4)
        }
    }

    private func apply() {
        do {
            let text = AudioToolText.clean(minutes)
            guard let value = Double(text), value.isFinite, value > 0, value <= 240 else {
                throw AudioToolError.invalid("Enter a maximum sitting length in minutes, up to 240")
            }
            let rewind = try AudioToolText.parse(recap)
            let rate = speed
            _ = model.edit(project.id) {
                try $0.configure(maximumListeningTime: value * 60, estimatedSpeed: rate, recapDuration: rewind)
            }
        } catch {
            model.report(error)
        }
    }
}

private struct SittingScheduleView: View {
    @ObservedObject var model: EpisodeSittingPlannerModel
    let project: EpisodeSittingProject

    @State private var enabled: Bool
    @State private var date: Date
    @State private var days: Int
    @State private var skipWeekends: Bool

    init(model: EpisodeSittingPlannerModel, project: EpisodeSittingProject) {
        self.model = model
        self.project = project
        _enabled = State(initialValue: project.scheduleStart != nil)
        _date = State(initialValue: project.scheduleStart ?? Date())
        _days = State(initialValue: project.daysBetweenSittings)
        _skipWeekends = State(initialValue: project.skipWeekends)
    }

    var body: some View {
        GroupBox("Schedule") {
            HStack {
                Toggle("Schedule remaining sittings", isOn: $enabled)
                DatePicker("Start", selection: $date, displayedComponents: .date)
                    .disabled(!enabled)
                Stepper("Days between: \(days)", value: $days, in: 1...14)
                    .disabled(!enabled)
                Toggle("Skip weekends", isOn: $skipWeekends)
                    .disabled(!enabled)
                Spacer()
                Button("Save Schedule") {
                    let start = enabled ? date : nil
                    let interval = days
                    let skip = skipWeekends
                    _ = model.edit(project.id) {
                        try $0.schedule(from: start, every: interval, skipWeekends: skip)
                    }
                }
            }
            .padding(4)
        }
    }
}

private struct SittingBreakEditor: View {
    let draft: SittingBreakDraft
    @ObservedObject var model: EpisodeSittingPlannerModel
    let close: () -> Void

    @State private var point: SittingBreakPoint
    @State private var time: String
    @State private var error: String?

    init(draft: SittingBreakDraft, model: EpisodeSittingPlannerModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _point = State(initialValue: draft.point)
        _time = State(initialValue: String(draft.point.time))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Natural Break Point").font(.title2).bold()
            TextField("Title", text: $point.title).textFieldStyle(.roundedBorder)
            TextField("Time", text: $time).textFieldStyle(.roundedBorder)
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            Toggle("Always end a sitting at this break point", isOn: $point.required)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func save() {
        do {
            var value = point
            value.time = try AudioToolText.parse(time)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save this break point"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct SittingEditor: View {
    let draft: SittingEditDraft
    @ObservedObject var model: EpisodeSittingPlannerModel
    let close: () -> Void

    @State private var note: String
    @State private var split = ""
    @State private var error: String?

    init(draft: SittingEditDraft, model: EpisodeSittingPlannerModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _note = State(initialValue: draft.sitting.note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Listening Sitting").font(.title2).bold()
            Text("\(AudioToolText.format(draft.sitting.start)) to \(AudioToolText.format(draft.sitting.end))")
                .foregroundColor(.secondary)
            Text("Notes")
            TextEditor(text: $note)
                .frame(height: 140)
                .border(Color.secondary.opacity(0.3))
            TextField("Optional split time", text: $split)
                .textFieldStyle(.roundedBorder)
            Text("Leave the split time empty to save only your notes.")
                .font(.caption).foregroundColor(.secondary)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    private func save() {
        do {
            let text = note
            let splitText = AudioToolText.clean(split)
            let time = splitText.isEmpty ? nil : try AudioToolText.parse(splitText)
            if model.edit(draft.projectID, {
                try $0.setNote(draft.sitting.id, note: text)
                if let time {
                    try $0.splitSitting(draft.sitting.id, at: time)
                }
            }) {
                close()
            } else {
                error = model.errorText ?? "Could not save this sitting"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
