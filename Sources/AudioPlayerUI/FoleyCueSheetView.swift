import SwiftUI
import AudioPlayerCore

public typealias FoleyModel = AudioProjectModel<FoleyProject>

private struct FoleyDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let cue: FoleyCue
}

struct FoleyCueSheetView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: FoleyModel
    let close: () -> Void

    @State private var draft: FoleyDraft?
    @State private var takeDraft: FoleyDraft?
    @State private var roster = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Foley Cue Sheet",
            introduction: "Plan sound effects for an episode, assign performers and props, find scheduling conflicts, and record and approve takes.",
            close: close,
            make: { try FoleyProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                controls(project)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            productionSection(project)
            Divider()
            cuesSection(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.cues.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            FoleyCueEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $takeDraft) { value in
            FoleyTakeEditor(draft: value, model: model, close: { takeDraft = nil })
        }
    }

    private func controls(_ project: FoleyProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Show and play", selection: Binding<FoleyMode>(
                get: { project.mode },
                set: { mode in
                    _ = model.edit(project.id) {
                        try $0.configure(mode: mode, category: $0.categoryFilter, resetSeconds: $0.resetSeconds)
                    }
                }
            )) {
                ForEach(FoleyMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("Category", selection: Binding<FoleyCategory?>(
                    get: { project.categoryFilter },
                    set: { category in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: $0.mode, category: category, resetSeconds: $0.resetSeconds)
                        }
                    }
                )) {
                    Text("All Categories").tag(FoleyCategory?.none)
                    ForEach(FoleyCategory.allCases) { category in
                        Text(category.title).tag(Optional(category))
                    }
                }
                Stepper("Reset time: \(String(format: "%.0f", project.resetSeconds)) s", value: Binding<Double>(
                    get: { project.resetSeconds },
                    set: { seconds in
                        _ = model.edit(project.id) {
                            try $0.configure(mode: $0.mode, category: $0.categoryFilter, resetSeconds: seconds)
                        }
                    }
                ), in: 0...30, step: 1)
            }
            HStack {
                Text("\(project.approvedCount) of \(project.cues.count) cues approved, \(project.cues.filter { project.hasConflict($0) }.count) with conflicts")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches these filters", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func productionSection(_ project: FoleyProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Available performers, separated by commas", text: $roster)
                    .textFieldStyle(.roundedBorder)
                Button("Assign Unassigned Cues") {
                    let names = roster.components(separatedBy: ",")
                    if model.edit(project.id, { try $0.assignUnassigned(to: names) }) {
                        roster = ""
                    }
                }
                .disabled(AudioToolText.clean(roster).isEmpty || !project.cues.contains(where: { $0.performer.isEmpty }))
            }
            DisclosureGroup("Performers and Props") {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(project.performers) { performer in
                        HStack {
                            Text(performer.performer).bold()
                            Spacer()
                            Text("\(performer.approved) of \(performer.cues) approved, \(AudioToolText.format(performer.duration))")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    ForEach(project.propList) { prop in
                        HStack {
                            Label(prop.prop, systemImage: "shippingbox")
                            Spacer()
                            Text("\(prop.cues) cues, first at \(AudioToolText.format(prop.firstUse))")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    if project.performers.isEmpty && project.propList.isEmpty {
                        Text("No performers or props yet.").foregroundColor(.secondary)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func cuesSection(_ project: FoleyProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Sound Cues").font(.headline)
                Spacer()
                Button("Add Cue") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = FoleyDraft(
                        projectID: project.id,
                        cue: FoleyCue(start: start, end: min(project.audio.end, start + 5),
                                      category: project.categoryFilter ?? .props)
                    )
                }
                .disabled(project.cues.count >= 200)
            }
            if project.visibleCues.isEmpty {
                Text("No sound cues to show.").foregroundColor(.secondary)
            }
            ForEach(project.visibleCues) { cue in
                row(cue, project: project)
            }
        }
    }

    private func row(_ cue: FoleyCue, project: FoleyProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(cue.title).font(.headline)
                if cue.approvedTakeID != nil {
                    Label("Approved", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundColor(.green)
                }
                Spacer()
                Text("\(AudioToolText.format(cue.start)) to \(AudioToolText.format(cue.end))")
                    .font(.caption).monospacedDigit()
            }
            Text(details(cue)).font(.caption).foregroundColor(.secondary)
            if !cue.notes.isEmpty {
                Text(cue.notes).textSelection(.enabled)
            }
            let conflicts = project.conflicts(for: cue)
            if !conflicts.isEmpty {
                Label("Performer also needed for " + conflicts.map { $0.title }.joined(separator: ", "),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundColor(.orange)
            }
            let props = project.sharedProps(for: cue)
            if !props.isEmpty {
                Label("Props needed by overlapping cues: " + props.joined(separator: ", "),
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundColor(.orange)
            }
            ForEach(Array(cue.takes.enumerated()), id: \.element.id) { index, take in
                HStack {
                    Text("Take \(index + 1): \(take.performer), \(take.rating)/5")
                    if !take.note.isEmpty {
                        Text(take.note).foregroundColor(.secondary)
                    }
                    Spacer()
                    if cue.approvedTakeID == take.id {
                        Button("Withdraw Approval") {
                            _ = model.edit(project.id) { try $0.approve(nil, for: cue.id) }
                        }
                    } else {
                        Button("Approve") {
                            _ = model.edit(project.id) { try $0.approve(take.id, for: cue.id) }
                        }
                        .disabled(take.performer.lowercased() != cue.performer.lowercased())
                    }
                    Button("Remove") {
                        _ = model.edit(project.id) { try $0.removeTake(take.id, from: cue.id) }
                    }
                }
                .font(.caption)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(cue.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = FoleyDraft(projectID: project.id, cue: cue)
                }
                Button("Record Take…") {
                    takeDraft = FoleyDraft(projectID: project.id, cue: cue)
                }
                .disabled(cue.performer.isEmpty || cue.takes.count >= 30)
                Menu("Timing") {
                    Button("Move This and Later Cues 1 Second Earlier") {
                        _ = model.edit(project.id) { try $0.shift(from: cue.id, by: -1) }
                    }
                    Button("Move This and Later Cues 1 Second Later") {
                        _ = model.edit(project.id) { try $0.shift(from: cue.id, by: 1) }
                    }
                    Button("Duplicate at Current Position") {
                        _ = model.edit(project.id) { value in
                            let time = value.position
                            try value.duplicate(cue.id, at: time)
                        }
                    }
                    .disabled(project.cues.count >= 200)
                }
                .fixedSize()
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(cue.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func details(_ cue: FoleyCue) -> String {
        var parts = [cue.category.title, cue.performer.isEmpty ? "Unassigned" : cue.performer]
        if !cue.props.isEmpty {
            parts.append("Props: " + cue.props.joined(separator: ", "))
        }
        return parts.joined(separator: ", ")
    }
}

private struct FoleyCueEditor: View {
    let draft: FoleyDraft
    @ObservedObject var model: FoleyModel
    let close: () -> Void

    @State private var cue: FoleyCue
    @State private var start: String
    @State private var end: String
    @State private var props: String
    @State private var error: String?

    init(draft: FoleyDraft, model: FoleyModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _cue = State(initialValue: draft.cue)
        _start = State(initialValue: String(draft.cue.start))
        _end = State(initialValue: String(draft.cue.end))
        _props = State(initialValue: draft.cue.props.joined(separator: ", "))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Foley Cue").font(.title2).bold()
            TextField("Sound", text: $cue.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Picker("Category", selection: $cue.category) {
                ForEach(FoleyCategory.allCases) { category in
                    Text(category.title).tag(category)
                }
            }
            TextField("Performer, optional", text: $cue.performer).textFieldStyle(.roundedBorder)
            TextField("Props, separated by commas", text: $props).textFieldStyle(.roundedBorder)
            Text("Performance notes")
            TextEditor(text: $cue.notes).frame(minHeight: 80)
                .border(Color.secondary.opacity(0.3))
            Text("Changing the sound, timing, category, performer, or props withdraws approval. Previous takes are kept.")
                .font(.caption).foregroundColor(.secondary)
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
            value.props = props.components(separatedBy: ",")
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the foley cue"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct FoleyTakeEditor: View {
    let draft: FoleyDraft
    @ObservedObject var model: FoleyModel
    let close: () -> Void

    @State private var rating = 3
    @State private var note = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Record Foley Take").font(.title2).bold()
            Text("\(draft.cue.title), performed by \(draft.cue.performer)")
                .foregroundColor(.secondary)
            Stepper("Rating: \(rating)/5", value: $rating, in: 1...5)
            TextField("Take notes", text: $note).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let value = rating
                    let text = note
                    if model.edit(draft.projectID, {
                        try $0.recordTake(draft.cue.id, rating: value, note: text)
                    }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the take"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
