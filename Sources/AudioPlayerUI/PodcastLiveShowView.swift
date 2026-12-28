import SwiftUI
import AudioPlayerCore

public typealias PodcastLiveShowModel = AudioProjectModel<PodcastLiveShowProject>

private struct LiveShowDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let cue: LiveShowCue
}

private struct LiveShowAction: Identifiable {
    enum Kind {
        case complete
        case skip
    }

    let id = UUID()
    let projectID: UUID
    let cue: LiveShowCue
    let kind: Kind
}

struct PodcastLiveShowView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastLiveShowModel
    let close: () -> Void

    @State private var draft: LiveShowDraft?
    @State private var action: LiveShowAction?
    @State private var pendingDelete: LiveShowCue?
    @State private var deleteProjectID: UUID?
    @State private var resetProject: PodcastLiveShowProject?
    @State private var search = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Live Show",
            introduction: "Plan a live podcast event with crew assignments, dependent cues, and a timed run of show. Track each cue from preparation to completion.",
            close: close,
            make: { try PodcastLiveShowProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                LiveShowEventControls(project: project, model: model)
                controls(project)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            cueList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.visibleCues.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            LiveShowCueEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $action) { value in
            LiveShowActionEditor(action: value, model: model, close: { action = nil })
        }
        .confirmationDialog("Delete this live show cue?", isPresented: Binding<Bool>(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { cue in
            Button("Delete Cue", role: .destructive) {
                if let projectID = deleteProjectID {
                    _ = model.edit(projectID) { try $0.remove(cue.id) }
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
        .confirmationDialog("Reset the progress of every cue in this show?", isPresented: Binding<Bool>(
            get: { resetProject != nil },
            set: { if !$0 { resetProject = nil } }
        ), presenting: resetProject) { project in
            Button("Reset Show", role: .destructive) {
                _ = model.edit(project.id) { try $0.resetShow() }
                resetProject = nil
            }
            Button("Cancel", role: .cancel) { resetProject = nil }
        }
    }

    private func controls(_ project: PodcastLiveShowProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Show and play", selection: Binding<LiveShowMode>(
                get: { project.mode },
                set: { mode in
                    _ = model.edit(project.id) {
                        try $0.configure(mode: mode, department: $0.department)
                    }
                }
            )) {
                ForEach(LiveShowMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            if project.mode == .department {
                Picker("Department", selection: Binding<LiveShowDepartment>(
                    get: { project.department },
                    set: { department in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: .department, department: department)
                        }
                    }
                )) {
                    ForEach(LiveShowDepartment.allCases) { department in
                        Text(department.title).tag(department)
                    }
                }
            }
            if let next = project.nextCue {
                HStack {
                    Text("\(next.status == .live ? "Now live" : "Next cue"): \(next.title)")
                        .font(.headline)
                    Spacer()
                    Button("Listen to This Cue") { play(next, project: project) }
                        .disabled(!project.visibleCues.contains(where: { $0.id == next.id }))
                }
            }
            if project.playbackSegments.isEmpty {
                Label("No live show cues are available with these filters", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func cueList(_ project: PodcastLiveShowProject) -> some View {
        let query = AudioToolText.clean(search)
        let visible = project.visibleCues.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
            $0.owner.localizedCaseInsensitiveContains(query) ||
            $0.notes.localizedCaseInsensitiveContains(query)
        }
        let slots = project.schedule
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Run of Show").font(.headline)
                TextField("Search cues or crew", text: $search)
                    .textFieldStyle(.roundedBorder)
                Button("Add Cue") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = LiveShowDraft(
                        projectID: project.id,
                        cue: LiveShowCue(start: start, end: min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.cues.count >= 300)
            }
            HStack {
                Button("Skip Optional Cues to Fit Time Limit") {
                    _ = model.edit(project.id) { try $0.fitOptionalCues() }
                }
                .disabled(project.overrun <= 0)
                Spacer()
                Button("Reset Show…") { resetProject = project }
                    .disabled(project.cues.isEmpty)
            }
            if visible.isEmpty {
                Text("No cues to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { cue in
                row(cue, project: project, slot: slots.first(where: { $0.id == cue.id }))
            }
        }
    }

    private func row(_ cue: LiveShowCue, project: PodcastLiveShowProject, slot: LiveShowSlot?) -> some View {
        let blocked = project.blockingCues(for: cue)
        let conflicts = project.conflicts(for: cue)
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(cue.title).font(.headline)
                Text(cue.status.title).font(.caption)
                    .foregroundColor(cue.status == .live ? .red : .accentColor)
                if !cue.essential {
                    Text("Optional").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Text("\(AudioToolText.format(cue.start)) to \(AudioToolText.format(cue.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(cue.department.title), \(cue.owner.isEmpty ? "Unassigned" : cue.owner)")
                .font(.caption)
            if let slot {
                Text("Live schedule: \(AudioToolText.format(slot.offset)) to \(AudioToolText.format(slot.end)), planned \(AudioToolText.format(cue.liveDuration))")
                    .font(.caption).foregroundColor(.secondary)
            }
            if !cue.prerequisiteIDs.isEmpty {
                Text("After: " + cue.prerequisiteIDs.compactMap { project.cue($0)?.title }.joined(separator: ", "))
                    .font(.caption)
            }
            if !blocked.isEmpty && cue.status != .skipped {
                Text("Waiting for: " + blocked.map { $0.title }.joined(separator: ", "))
                    .font(.caption).foregroundColor(.orange)
            }
            if !conflicts.isEmpty {
                Text("\(cue.owner) is also assigned to overlapping audio: " +
                     conflicts.map { $0.title }.joined(separator: ", "))
                    .font(.caption).foregroundColor(.orange)
            }
            if !cue.skipReason.isEmpty {
                Text("Skipped: \(cue.skipReason)").font(.caption).foregroundColor(.secondary)
            }
            if !cue.notes.isEmpty {
                Text(cue.notes).font(.callout)
            }
            HStack {
                Button("Play") { play(cue, project: project) }
                    .disabled(cue.status == .skipped)
                Button("Edit…") { draft = LiveShowDraft(projectID: project.id, cue: cue) }
                statusButtons(cue, project: project, blocked: !blocked.isEmpty)
                Spacer()
                Button("Delete", role: .destructive) {
                    deleteProjectID = project.id
                    pendingDelete = cue
                }
                .disabled(cue.status == .live)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    @ViewBuilder
    private func statusButtons(_ cue: LiveShowCue, project: PodcastLiveShowProject, blocked: Bool) -> some View {
        switch cue.status {
        case .planned:
            Button("Mark Ready") {
                _ = model.edit(project.id) { try $0.markReady(cue.id) }
            }
            .disabled(cue.owner.isEmpty)
            skipButton(cue, project: project)
        case .ready:
            Button("Go Live") {
                _ = model.edit(project.id) { try $0.goLive(cue.id) }
            }
            .disabled(blocked || project.cues.contains(where: { $0.status == .live }))
            skipButton(cue, project: project)
        case .live:
            Button("Complete…") {
                action = LiveShowAction(projectID: project.id, cue: cue, kind: .complete)
            }
            Button("Reset") {
                _ = model.edit(project.id) { try $0.resetCue(cue.id) }
            }
        case .completed, .skipped:
            Button("Reset") {
                _ = model.edit(project.id) { try $0.resetCue(cue.id) }
            }
        }
    }

    @ViewBuilder
    private func skipButton(_ cue: LiveShowCue, project: PodcastLiveShowProject) -> some View {
        if !cue.essential {
            Button("Skip…") {
                action = LiveShowAction(projectID: project.id, cue: cue, kind: .skip)
            }
        }
    }

    private func play(_ cue: LiveShowCue, project: PodcastLiveShowProject) {
        if model.edit(project.id, undo: false, { try $0.select(cue.id) }) {
            _ = model.play(project.id)
        }
    }
}

private struct LiveShowEventControls: View {
    let project: PodcastLiveShowProject
    @ObservedObject var model: PodcastLiveShowModel
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(project.venue.isEmpty ? "Venue not set" : project.venue)
                Spacer()
                Button("Event Settings…") { editing = true }
            }
            Text("Scheduled \(AudioToolText.format(project.totalDuration)) of \(AudioToolText.format(project.timeLimit)), \(project.cues.filter { $0.status == .completed }.count) of \(project.cues.count) cues completed")
                .font(.caption).foregroundColor(.secondary)
            if project.timingDrift != 0 {
                Text(project.timingDrift > 0
                     ? "Completed cues ran \(AudioToolText.format(project.timingDrift)) longer than planned"
                     : "Completed cues ran \(AudioToolText.format(-project.timingDrift)) shorter than planned")
                    .font(.caption).foregroundColor(.secondary)
            }
            if project.overrun > 0 {
                Label("The show exceeds its time limit by \(AudioToolText.format(project.overrun))",
                      systemImage: "exclamationmark.triangle")
                    .foregroundColor(.orange)
            }
        }
        .sheet(isPresented: $editing) {
            LiveShowEventEditor(project: project, model: model, close: { editing = false })
        }
    }
}

private struct LiveShowEventEditor: View {
    let projectID: UUID
    @ObservedObject var model: PodcastLiveShowModel
    let close: () -> Void
    @State private var venue: String
    @State private var minutes: String
    @State private var error: String?

    init(project: PodcastLiveShowProject, model: PodcastLiveShowModel, close: @escaping () -> Void) {
        projectID = project.id
        self.model = model
        self.close = close
        _venue = State(initialValue: project.venue)
        _minutes = State(initialValue: String(project.timeLimit / 60))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Event Settings").font(.title2).bold()
            TextField("Venue", text: $venue)
            TextField("Time limit in minutes", text: $minutes)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    guard let value = Double(AudioToolText.clean(minutes)), value.isFinite,
                          value >= 1, value <= 10_000_000 / 60 else {
                        error = "Enter a time limit of at least one minute"
                        return
                    }
                    let savedVenue = venue
                    if model.edit(projectID, { try $0.configureEvent(venue: savedVenue, timeLimit: value * 60) }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the event settings"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 440)
    }
}

private struct LiveShowActionEditor: View {
    let action: LiveShowAction
    @ObservedObject var model: PodcastLiveShowModel
    let close: () -> Void
    @State private var text: String
    @State private var error: String?

    init(action: LiveShowAction, model: PodcastLiveShowModel, close: @escaping () -> Void) {
        self.action = action
        self.model = model
        self.close = close
        _text = State(initialValue: action.kind == .complete ? String(action.cue.liveDuration) : "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(action.kind == .complete ? "Complete \(action.cue.title)" : "Skip \(action.cue.title)")
                .font(.title2).bold()
            TextField(action.kind == .complete ? "Actual live duration" : "Reason for skipping", text: $text)
                .textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func save() {
        do {
            let saved: Bool
            switch action.kind {
            case .complete:
                let duration = try AudioToolText.parse(text)
                saved = model.edit(action.projectID) {
                    try $0.complete(action.cue.id, actualDuration: duration)
                }
            case .skip:
                let reason = text
                saved = model.edit(action.projectID) {
                    try $0.skip(action.cue.id, reason: reason)
                }
            }
            if saved {
                close()
            } else {
                error = model.errorText ?? "Could not update the cue"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct LiveShowCueEditor: View {
    let draft: LiveShowDraft
    @ObservedObject var model: PodcastLiveShowModel
    let close: () -> Void

    @State private var cue: LiveShowCue
    @State private var start: String
    @State private var end: String
    @State private var liveDuration: String
    @State private var error: String?

    init(draft: LiveShowDraft, model: PodcastLiveShowModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _cue = State(initialValue: draft.cue)
        _start = State(initialValue: String(draft.cue.start))
        _end = State(initialValue: String(draft.cue.end))
        _liveDuration = State(initialValue: String(draft.cue.liveDuration))
    }

    private var others: [LiveShowCue] {
        (model.project(draft.projectID)?.cues ?? []).filter { $0.id != cue.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Live Show Cue").font(.title2).bold()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Cue title", text: $cue.title)
                    HStack {
                        TextField("Audio start", text: $start)
                        Text("to")
                        TextField("Audio end", text: $end)
                    }
                    Picker("Department", selection: $cue.department) {
                        ForEach(LiveShowDepartment.allCases) { department in
                            Text(department.title).tag(department)
                        }
                    }
                    TextField("Crew member", text: $cue.owner)
                    TextField("Live duration", text: $liveDuration)
                    Button("Use Audio Length as Live Duration") {
                        do {
                            let from = try AudioToolText.parse(start)
                            let to = try AudioToolText.parse(end)
                            guard to - from >= 0.1 - 0.000001 else {
                                throw AudioToolError.invalid("The audio range must last at least 0.1 seconds")
                            }
                            liveDuration = String(to - from)
                            error = nil
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                    Toggle("Essential cue", isOn: $cue.essential)
                    if !others.isEmpty {
                        Text("Perform After").font(.headline)
                        ForEach(others) { other in
                            Toggle("\(other.title) (\(AudioToolText.format(other.start)))", isOn: Binding<Bool>(
                                get: { cue.prerequisiteIDs.contains(other.id) },
                                set: { enabled in
                                    cue.prerequisiteIDs.removeAll { $0 == other.id }
                                    if enabled { cue.prerequisiteIDs.append(other.id) }
                                }
                            ))
                        }
                    }
                    Text("Crew Notes").font(.caption)
                    TextEditor(text: $cue.notes).frame(height: 80)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
                }
                .textFieldStyle(.roundedBorder)
            }
            .frame(maxHeight: 520)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func save() {
        do {
            var value = cue
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            value.liveDuration = try AudioToolText.parse(liveDuration)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the cue"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
