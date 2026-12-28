import SwiftUI
import AudioPlayerCore

public typealias AudioMeetingMinutesModel = AudioProjectModel<AudioMeetingProject>

fileprivate struct MeetingAgendaDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let item: MeetingAgendaItem
}

fileprivate struct MeetingFollowUpDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let followUp: MeetingFollowUp
}

struct AudioMeetingMinutesView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioMeetingMinutesModel
    let close: () -> Void

    @State private var agendaDraft: MeetingAgendaDraft?
    @State private var followUpDraft: MeetingFollowUpDraft?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Audio Meeting Minutes",
            introduction: "Turn a recorded meeting into an agenda with attendees, decisions, and assigned follow-ups. Listen to unresolved topics or topics with open follow-ups.",
            close: close,
            make: { try AudioMeetingProject(name: $0, track: $1) }
        ) { project in
            AudioMeetingContent(player: player, model: model, project: project,
                                editAgenda: { agendaDraft = MeetingAgendaDraft(projectID: project.id, item: $0) },
                                editFollowUp: { followUpDraft = MeetingFollowUpDraft(projectID: project.id, followUp: $0) })
        }
        .sheet(item: $agendaDraft) { value in
            MeetingAgendaEditor(draft: value, model: model, close: { agendaDraft = nil })
        }
        .background {
            Color.clear
                .sheet(item: $followUpDraft) { value in
                    MeetingFollowUpEditor(draft: value, model: model, close: { followUpDraft = nil })
                }
        }
    }
}

private struct AudioMeetingContent: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioMeetingMinutesModel
    let project: AudioMeetingProject
    let editAgenda: (MeetingAgendaItem) -> Void
    let editFollowUp: (MeetingFollowUp) -> Void

    @State private var attendee = ""
    @State private var selectedAttendee = ""
    @State private var replacementAttendee = ""
    @State private var search = ""
    @State private var pendingDelete: MeetingAgendaItem?

    var body: some View {
        Group {
            Text(project.audio.sourceTitle).font(.headline)
            playback
            AudioProjectTransport(model: model, project: project)
            ListenerEpisodeControls(
                player: player, model: model, project: project,
                duration: project.audio.end, position: project.position,
                replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
            )
        }
        Divider()
        attendees
        Divider()
        HStack {
            Text("Agenda").font(.headline)
            TextField("Search minutes", text: $search).textFieldStyle(.roundedBorder)
            Button("Add Agenda Item") {
                let start = project.position < project.audio.end - 0.1 ? project.position : 0
                editAgenda(MeetingAgendaItem(title: "", start: start, end: min(project.audio.end, start + 10)))
            }
        }
        let items = visible
        if items.isEmpty {
            Text(project.agenda.isEmpty ? "No agenda items yet." : "No agenda items match your search.")
                .foregroundColor(.secondary)
        }
        ForEach(items) { item in
            agendaRow(item)
        }
        Divider()
        ListenerDocumentTransfer(
            model: model, project: project, canExportText: !project.agenda.isEmpty,
            importData: { try $0.importDocument($1, replacing: $2) },
            exportJSON: { try $0.documentData() },
            exportCSV: { $0.csvData() }
        )
        HStack {
            Spacer()
            Button("Export Meeting Minutes…") {
                if let url = audioToolSavePanel(name: project.name, extension: "md") {
                    _ = model.export(project.id, to: url) { try $0.minutesData() }
                }
            }
            .disabled(project.agenda.isEmpty)
        }
        .confirmationDialog("Delete this agenda item and its follow-ups?", isPresented: Binding<Bool>(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { item in
            Button("Delete Agenda Item", role: .destructive) {
                _ = model.edit(project.id) { try $0.remove(item.id) }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    private var playback: some View {
        VStack(alignment: .leading, spacing: 8) {
            DatePicker("Meeting date", selection: Binding<Date>(
                get: { project.meetingDate },
                set: { date in _ = model.edit(project.id) { try $0.setMeetingDate(date) } }
            ), displayedComponents: .date)
            Picker("Playback", selection: Binding<MeetingPlaybackMode>(
                get: { project.mode },
                set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
            )) {
                ForEach(MeetingPlaybackMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Text("\(project.agenda.filter { $0.status == .discussed }.count) of \(project.agenda.count) agenda items discussed")
                Spacer()
                Text("\(project.followUps.filter { !$0.done }.count) open follow-ups")
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches this playback mode", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    @ViewBuilder
    private var attendees: some View {
        Text("Attendees and Follow-ups").font(.headline)
        HStack {
            TextField("Attendee name", text: $attendee)
                .textFieldStyle(.roundedBorder)
                .onSubmit { addAttendee() }
            Button("Add Attendee") { addAttendee() }
        }
        if !project.attendees.isEmpty {
            HStack {
                Picker("Attendee", selection: $selectedAttendee) {
                    Text("Choose Attendee").tag("")
                    ForEach(project.attendees, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                Button("Rename") {
                    let old = selectedAttendee
                    let renamed = AudioToolText.clean(attendee)
                    if model.edit(project.id, { try $0.renameAttendee(old, to: renamed) }) {
                        selectedAttendee = renamed
                        attendee = ""
                    }
                }
                .disabled(!project.attendees.contains(selectedAttendee))
            }
            HStack {
                Picker("Reassign to", selection: $replacementAttendee) {
                    Text("Unassigned").tag("")
                    ForEach(project.attendees.filter { $0 != selectedAttendee }, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                Button("Remove Attendee", role: .destructive) {
                    let old = selectedAttendee
                    let target = replacementAttendee.isEmpty ? nil : replacementAttendee
                    if model.edit(project.id, { try $0.removeAttendee(old, reassignTo: target) }) {
                        selectedAttendee = ""
                        replacementAttendee = ""
                    }
                }
                .disabled(!project.attendees.contains(selectedAttendee))
            }
        }
        ForEach(project.workload()) { work in
            HStack {
                Text(work.name)
                Spacer()
                Text("\(work.open) open, \(work.done) done")
                if work.overdue > 0 {
                    Text("\(work.overdue) overdue").foregroundColor(.red)
                }
            }
            .font(.caption)
        }
        if project.followUps.contains(where: { $0.isOverdue(at: Date()) }) {
            Button("Move Overdue Follow-ups to One Week from Now") {
                var count = 0
                let now = Date()
                let target = AudioMeetingProject.endOfDay(now.addingTimeInterval(7 * 86400))
                if model.edit(project.id, { count = try $0.rescheduleOverdue(to: target, now: now) }) {
                    model.setStatus("Rescheduled \(count) overdue follow-ups")
                }
            }
        }
    }

    private func addAttendee() {
        let value = attendee
        if model.edit(project.id, { try $0.addAttendee(value) }) {
            attendee = ""
        }
    }

    private var visible: [MeetingAgendaItem] {
        let query = AudioToolText.clean(search)
        guard !query.isEmpty else { return project.agenda }
        return project.agenda.filter { item in
            let tasks = project.followUps.filter { $0.agendaID == item.id }
            let fields = [item.title, item.presenter, item.discussion, item.decision]
                + tasks.flatMap { [$0.title, $0.owner] }
            return fields.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    private func agendaRow(_ item: MeetingAgendaItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.title).bold()
                Text(item.status.title).foregroundColor(.secondary)
                Spacer()
                Text("\(AudioToolText.format(item.start)) to \(AudioToolText.format(item.end))")
                    .font(.caption).monospacedDigit()
            }
            if !item.presenter.isEmpty {
                Text("Presenter: \(item.presenter)").font(.caption)
            }
            if !item.discussion.isEmpty {
                Text(item.discussion).textSelection(.enabled)
            }
            if !item.decision.isEmpty {
                Label(item.decision, systemImage: "checkmark.seal")
                    .textSelection(.enabled)
            }
            ForEach(project.followUps.filter { $0.agendaID == item.id }) { task in
                followUpRow(task)
            }
            HStack {
                Button("Listen") {
                    if model.edit(project.id, undo: false, { try $0.select(item.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(!project.selectedAgenda.contains(where: { $0.id == item.id }))
                Button("Edit…") { editAgenda(item) }
                Button("Add Follow-up…") {
                    editFollowUp(MeetingFollowUp(agendaID: item.id, title: ""))
                }
                Spacer()
                Button("Delete", role: .destructive) { pendingDelete = item }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func followUpRow(_ task: MeetingFollowUp) -> some View {
        HStack {
            Toggle(task.title, isOn: Binding<Bool>(
                get: { task.done },
                set: { done in _ = model.edit(project.id) { try $0.setFollowUp(task.id, done: done) } }
            ))
            Spacer()
            Text(task.owner.isEmpty ? "Unassigned" : task.owner)
                .font(.caption).foregroundColor(.secondary)
            if let due = task.dueDate {
                Text(AudioMeetingProject.dateText(due))
                    .font(.caption)
                    .foregroundColor(task.isOverdue(at: Date()) ? .red : .secondary)
            }
            Button("Edit…") { editFollowUp(task) }
            Button {
                _ = model.edit(project.id) { try $0.removeFollowUp(task.id) }
            } label: {
                Image(systemName: "trash")
            }
            .accessibilityLabel("Delete follow-up")
        }
    }
}

private struct MeetingAgendaEditor: View {
    let draft: MeetingAgendaDraft
    @ObservedObject var model: AudioMeetingMinutesModel
    let close: () -> Void

    @State private var item: MeetingAgendaItem
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: MeetingAgendaDraft, model: AudioMeetingMinutesModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _item = State(initialValue: draft.item)
        _start = State(initialValue: String(draft.item.start))
        _end = State(initialValue: String(draft.item.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Meeting Agenda Item").font(.title2).bold()
            TextField("Title", text: $item.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                Picker("Presenter", selection: $item.presenter) {
                    Text("Unassigned").tag("")
                    ForEach(model.project(draft.projectID)?.attendees ?? [], id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                Picker("Status", selection: Binding<MeetingAgendaStatus>(
                    get: { item.status },
                    set: { status in
                        item.status = status
                        if status != .discussed { item.decision = "" }
                    }
                )) {
                    ForEach(MeetingAgendaStatus.allCases) { status in
                        Text(status.title).tag(status)
                    }
                }
            }
            Group {
                Text("Discussion")
                TextEditor(text: $item.discussion)
                    .frame(height: 130)
                    .border(Color.secondary.opacity(0.3))
                if item.status == .discussed {
                    TextField("Decision", text: $item.decision).textFieldStyle(.roundedBorder)
                }
            }
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540)
    }

    private func save() {
        do {
            var value = item
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the agenda item"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct MeetingFollowUpEditor: View {
    let draft: MeetingFollowUpDraft
    @ObservedObject var model: AudioMeetingMinutesModel
    let close: () -> Void

    @State private var followUp: MeetingFollowUp
    @State private var error: String?

    init(draft: MeetingFollowUpDraft, model: AudioMeetingMinutesModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _followUp = State(initialValue: draft.followUp)
    }

    private var project: AudioMeetingProject? { model.project(draft.projectID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Meeting Follow-up").font(.title2).bold()
            TextField("Follow-up", text: $followUp.title).textFieldStyle(.roundedBorder)
            Picker("Agenda item", selection: $followUp.agendaID) {
                ForEach(project?.agenda ?? []) { item in
                    Text(item.title).tag(item.id)
                }
            }
            Picker("Owner", selection: $followUp.owner) {
                Text("Unassigned").tag("")
                ForEach(project?.attendees ?? [], id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            Toggle("Set a due date", isOn: Binding<Bool>(
                get: { followUp.dueDate != nil },
                set: { enabled in
                    if enabled {
                        let base = max(Date(), project?.meetingDate ?? Date())
                        followUp.dueDate = AudioMeetingProject.endOfDay(base)
                    } else {
                        followUp.dueDate = nil
                    }
                }
            ))
            if followUp.dueDate != nil {
                DatePicker("Due date", selection: Binding<Date>(
                    get: { followUp.dueDate ?? Date() },
                    set: { followUp.dueDate = AudioMeetingProject.endOfDay($0) }
                ), displayedComponents: .date)
            }
            Toggle("Completed", isOn: $followUp.done)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let saved = followUp
                    if model.edit(draft.projectID, { try $0.saveFollowUp(saved) }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the follow-up"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}
