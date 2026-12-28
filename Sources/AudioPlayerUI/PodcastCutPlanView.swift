import SwiftUI
import AudioPlayerCore

public typealias PodcastCutPlanModel = AudioProjectModel<PodcastCutPlanProject>

private struct PodcastCutDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let cut: PodcastCut
}

struct PodcastCutPlanView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastCutPlanModel
    let close: () -> Void

    @State private var draft: PodcastCutDraft?
    @State private var splitDraft: PodcastCutDraft?
    @State private var deletion: PodcastCutDraft?
    @State private var search = ""
    @State private var statusFilter: PodcastCutStatus?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Cut Planner",
            introduction: "Plan parts of an episode to remove, protect audio that must stay, and preview the edited episode. The original audio file is not changed.",
            close: close,
            make: { try PodcastCutPlanProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                PodcastCutSummary(project: project, model: model)
                Picker("Play", selection: Binding<PodcastCutMode>(
                    get: { project.mode },
                    set: { mode in _ = model.edit(project.id) { try $0.configure(mode: mode) } }
                )) {
                    ForEach(PodcastCutMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                if project.playbackSegments.isEmpty {
                    Label("No audio is available in this mode", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
            }
            Divider()
            cutList(project)
            Divider()
            PodcastProtectionSection(project: project, model: model)
            Divider()
            DisclosureGroup("Edited Timeline") {
                ForEach(project.editedTimeline) { range in
                    HStack {
                        Text("Original \(AudioToolText.format(range.sourceStart)) to \(AudioToolText.format(range.sourceEnd))")
                        Spacer()
                        Text("Edited \(AudioToolText.format(range.editedStart)) to \(AudioToolText.format(range.editedEnd))")
                            .foregroundColor(.secondary)
                        Button("Play") {
                            if model.edit(project.id, undo: false, { try $0.seekEdited(to: range.editedStart) }) {
                                _ = model.play(project.id)
                            }
                        }
                    }
                    .font(.caption).monospacedDigit()
                }
            }
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.cuts.isEmpty || !project.editedTimeline.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            PodcastCutEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $splitDraft) { value in
            PodcastCutSplitEditor(draft: value, model: model, close: { splitDraft = nil })
        }
        .confirmationDialog("Delete this cut?", isPresented: Binding<Bool>(
            get: { deletion != nil },
            set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { value in
            Button("Delete Cut", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.cut.id) }
                deletion = nil
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        }
    }

    private func cutList(_ project: PodcastCutPlanProject) -> some View {
        let query = AudioToolText.clean(search)
        let visible = project.cuts.filter { cut in
            (statusFilter == nil || cut.status == statusFilter) &&
            (query.isEmpty || cut.title.localizedCaseInsensitiveContains(query) ||
             cut.notes.localizedCaseInsensitiveContains(query) ||
             cut.reason.title.localizedCaseInsensitiveContains(query))
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Cuts").font(.headline)
                TextField("Search cuts", text: $search).textFieldStyle(.roundedBorder)
                Picker("Status", selection: $statusFilter) {
                    Text("All").tag(PodcastCutStatus?.none)
                    ForEach(PodcastCutStatus.allCases) { status in
                        Text(status.title).tag(Optional(status))
                    }
                }
                .frame(width: 180)
            }
            HStack {
                Button("Add Cut") {
                    let start = project.position <= project.audio.end - 0.1 ? project.position : project.audio.start
                    draft = PodcastCutDraft(
                        projectID: project.id,
                        cut: PodcastCut(start: start, end: min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.cuts.count >= 300)
                Button("Merge Connected Cuts") {
                    var count = 0
                    if model.edit(project.id, { count = try $0.mergeConnectedCuts() }) {
                        model.setStatus(count == 0 ? "No connected cuts to merge" :
                                        count == 1 ? "Merged 1 cut" : "Merged \(count) cuts")
                    }
                }
                .disabled(project.cuts.count < 2)
                Spacer()
            }
            if visible.isEmpty {
                Text("No cuts to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { cut in
                row(cut, project: project)
            }
        }
    }

    private func row(_ cut: PodcastCut, project: PodcastCutPlanProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(cut.title).font(.headline)
                Spacer()
                Text("\(AudioToolText.format(cut.start)) to \(AudioToolText.format(cut.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(cut.reason.title), \(cut.status.title), importance \(cut.importance) of 5, \(AudioToolText.format(cut.duration))")
                .font(.caption).foregroundColor(.secondary)
            if !cut.notes.isEmpty {
                Text(cut.notes).font(.caption).foregroundColor(.secondary)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(cut.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(project.playbackStart(for: cut.id) == nil)
                Button("Edit…") { draft = PodcastCutDraft(projectID: project.id, cut: cut) }
                Button("Split…") { splitDraft = PodcastCutDraft(projectID: project.id, cut: cut) }
                    .disabled(cut.duration < 0.2 || project.cuts.count >= 300)
                Menu("Decision") {
                    ForEach(PodcastCutStatus.allCases) { status in
                        Button(status.title) {
                            _ = model.edit(project.id) { try $0.setStatus(cut.id, status) }
                        }
                        .disabled(cut.status == status)
                    }
                }
                .fixedSize()
                Spacer()
                Button("Delete", role: .destructive) {
                    deletion = PodcastCutDraft(projectID: project.id, cut: cut)
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct PodcastCutSummary: View {
    let project: PodcastCutPlanProject
    @ObservedObject var model: PodcastCutPlanModel
    @State private var target = ""
    @State private var edited = ""
    @State private var error: String?

    var body: some View {
        let suggestions = project.suggestedCuts
        return VStack(alignment: .leading, spacing: 6) {
            Text("Original \(AudioToolText.format(project.audio.duration)), edited \(AudioToolText.format(project.editedDuration)), removed \(AudioToolText.format(project.removedDuration))")
                .monospacedDigit()
            Text(project.excessDuration > 0.000001
                 ? "\(AudioToolText.format(project.excessDuration)) over the target of \(AudioToolText.format(project.targetDuration))"
                 : "Within the target of \(AudioToolText.format(project.targetDuration))")
                .foregroundColor(project.excessDuration > 0.000001 ? .orange : .secondary)
            HStack {
                TextField("Target duration", text: $target)
                    .textFieldStyle(.roundedBorder).frame(width: 140)
                Button("Set Target") {
                    perform {
                        let value = try AudioToolText.parse(target)
                        if model.edit(project.id, { try $0.setTargetDuration(value) }) {
                            target = ""
                        } else {
                            throw AudioToolError.invalid(model.errorText ?? "Could not save the target duration")
                        }
                    }
                }
                Spacer()
                TextField("Edited time", text: $edited)
                    .textFieldStyle(.roundedBorder).frame(width: 140)
                Button("Go to Edited Time") {
                    perform {
                        let value = try AudioToolText.parse(edited)
                        if !model.edit(project.id, undo: false, { try $0.seekEdited(to: value) }) {
                            throw AudioToolError.invalid(model.errorText ?? "Could not move to the edited time")
                        }
                    }
                }
            }
            if let error { Text(error).foregroundColor(.red).font(.caption) }
            if !suggestions.isEmpty {
                DisclosureGroup("Suggested Cuts (\(suggestions.count))") {
                    ForEach(suggestions) { cut in
                        HStack {
                            Text(cut.title)
                            Spacer()
                            Text("Importance \(cut.importance), \(AudioToolText.format(cut.duration))")
                                .foregroundColor(.secondary)
                        }
                        .font(.caption)
                    }
                    Button("Approve Suggested Cuts") {
                        _ = model.edit(project.id) { _ = try $0.applySuggestions() }
                    }
                }
            }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PodcastProtectionSection: View {
    let project: PodcastCutPlanProject
    @ObservedObject var model: PodcastCutPlanModel
    @State private var title = ""
    @State private var start = ""
    @State private var end = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Protected Audio").font(.headline)
            ForEach(project.protectedRanges) { range in
                HStack {
                    Image(systemName: "lock.fill").foregroundColor(.secondary)
                    Text(range.title)
                    Spacer()
                    Text("\(AudioToolText.format(range.start)) to \(AudioToolText.format(range.end))")
                        .font(.caption).monospacedDigit()
                    Button("Remove Protection") {
                        _ = model.edit(project.id) { try $0.unprotect(range.id) }
                    }
                }
            }
            HStack {
                TextField("Title", text: $title)
                TextField("Start", text: $start).frame(width: 90)
                TextField("End", text: $end).frame(width: 90)
                Button("Protect Range") { add() }
                    .disabled(project.protectedRanges.count >= 100)
            }
            .textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundColor(.red).font(.caption) }
        }
    }

    private func add() {
        do {
            let range = PodcastProtectedRange(
                title: title, start: try AudioToolText.parse(start), end: try AudioToolText.parse(end)
            )
            if model.edit(project.id, { try $0.protect(range) }) {
                title = ""
                start = ""
                end = ""
                error = nil
            } else {
                error = model.errorText ?? "Could not protect this range"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PodcastCutEditor: View {
    let draft: PodcastCutDraft
    @ObservedObject var model: PodcastCutPlanModel
    let close: () -> Void
    @State private var cut: PodcastCut
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: PodcastCutDraft, model: PodcastCutPlanModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _cut = State(initialValue: draft.cut)
        _start = State(initialValue: String(draft.cut.start))
        _end = State(initialValue: String(draft.cut.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Podcast Cut").font(.title2).bold()
            TextField("Title", text: $cut.title)
            HStack {
                TextField("Start", text: $start)
                Text("to")
                TextField("End", text: $end)
            }
            Picker("Reason", selection: $cut.reason) {
                ForEach(PodcastCutReason.allCases) { reason in
                    Text(reason.title).tag(reason)
                }
            }
            Stepper("Content importance: \(cut.importance)", value: $cut.importance, in: 1...5)
            Text("Notes").font(.caption)
            TextEditor(text: $cut.notes).frame(height: 90)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 520)
    }

    private func save() {
        do {
            var value = cut
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the cut"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PodcastCutSplitEditor: View {
    let draft: PodcastCutDraft
    @ObservedObject var model: PodcastCutPlanModel
    let close: () -> Void
    @State private var time: String
    @State private var error: String?

    init(draft: PodcastCutDraft, model: PodcastCutPlanModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _time = State(initialValue: String((draft.cut.start + draft.cut.end) / 2))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Split Cut").font(.title2).bold()
            Text(draft.cut.title)
            TextField("Split time", text: $time).textFieldStyle(.roundedBorder)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Split") { split() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func split() {
        do {
            let value = try AudioToolText.parse(time)
            if model.edit(draft.projectID, { _ = try $0.split(draft.cut.id, at: value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not split the cut"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
