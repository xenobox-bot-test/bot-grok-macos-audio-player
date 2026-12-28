import SwiftUI
import AudioPlayerCore

public typealias ListeningScavengerHuntModel = AudioProjectModel<ListeningScavengerHuntProject>

fileprivate struct ListeningHuntDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let target: ListeningHuntTarget
}

fileprivate struct ListeningHuntDiscoveryDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let targetID: UUID
    let title: String
    let discovery: ListeningHuntDiscovery
}

private enum ListeningHuntFilter: String, CaseIterable, Identifiable {
    case all = "All Targets"
    case remaining = "Still Searching"
    case found = "Found"

    var id: String { rawValue }
}

struct ListeningScavengerHuntView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: ListeningScavengerHuntModel
    let close: () -> Void

    @State private var draft: ListeningHuntDraft?
    @State private var discoveryDraft: ListeningHuntDiscoveryDraft?
    @State private var filter = ListeningHuntFilter.all
    @State private var confirmReset = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Listening Scavenger Hunt",
            introduction: "Create a hunt for sounds, phrases, music, and people in an episode. Record where you find each one, use hints for fewer points, and replay your discoveries.",
            close: close,
            make: { try ListeningScavengerHuntProject(name: $0, track: $1) }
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
            targetList(project)
            Divider()
            history(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.targets.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            ListeningHuntEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $discoveryDraft) { value in
            ListeningHuntDiscoveryEditor(draft: value, model: model, close: { discoveryDraft = nil })
        }
        .confirmationDialog("Reset this round? Current discoveries and hints will be cleared.",
                            isPresented: $confirmReset) {
            Button("Reset Round", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.resetRound() }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func controls(_ project: ListeningScavengerHuntProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Playback", selection: Binding<ListeningHuntMode>(
                get: { project.mode },
                set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
            )) {
                ForEach(ListeningHuntMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Toggle("Find targets in order", isOn: Binding<Bool>(
                get: { project.sequential },
                set: { enabled in _ = model.edit(project.id) { try $0.setSequential(enabled) } }
            ))
            ProgressView(value: project.progress)
                .accessibilityLabel("Scavenger hunt progress")
            HStack {
                Text("Found \(project.foundCount) of \(project.targets.count)")
                Spacer()
                Text("Score \(project.score) / \(project.maximumScore)").monospacedDigit()
            }
            HStack {
                Button("Finish Round") {
                    if model.edit(project.id, { try $0.finishRound() }) {
                        model.setStatus("Saved the completed round and started a new one")
                    }
                }
                .disabled(!project.isComplete)
                Button("Reset Round…") { confirmReset = true }
                    .disabled(!project.targets.contains { $0.discovery != nil || $0.hintUsed })
                Spacer()
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
        }
    }

    private func visible(_ project: ListeningScavengerHuntProject) -> [ListeningHuntTarget] {
        switch filter {
        case .all: return project.targets
        case .remaining: return project.targets.filter { $0.discovery == nil }
        case .found: return project.targets.filter { $0.discovery != nil }
        }
    }

    @ViewBuilder
    private func targetList(_ project: ListeningScavengerHuntProject) -> some View {
        HStack {
            Text("Hunt Targets").font(.headline)
            Picker("Show", selection: $filter) {
                ForEach(ListeningHuntFilter.allCases) { value in
                    Text(value.rawValue).tag(value)
                }
            }
            .frame(maxWidth: 230)
            Spacer()
            Button("Add Starter Targets") {
                var added = 0
                if model.edit(project.id, { added = try $0.addStarterTargets() }) {
                    model.setStatus("Added \(added) starter targets")
                }
            }
            Button("Add Target") {
                draft = ListeningHuntDraft(projectID: project.id, target: ListeningHuntTarget())
            }
        }
        let items = visible(project)
        if items.isEmpty {
            Text(project.targets.isEmpty ? "No hunt targets yet." : "No hunt targets match this filter.")
                .foregroundColor(.secondary)
        }
        ForEach(items) { target in
            row(target, project: project)
        }
    }

    private func row(_ target: ListeningHuntTarget, project: ListeningScavengerHuntProject) -> some View {
        let unlocked = project.isUnlocked(target.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(target.title).bold()
                Text(target.category.title).foregroundColor(.secondary)
                Spacer()
                if target.discovery != nil {
                    Label("Found, \(target.earnedPoints) points", systemImage: "checkmark.circle.fill")
                        .foregroundColor(.green)
                } else if !unlocked {
                    Label("Locked", systemImage: "lock").foregroundColor(.secondary)
                } else {
                    Text("\(target.points) points").foregroundColor(.secondary)
                }
            }
            if target.hintUsed {
                Text("Hint: \(target.hint)").foregroundColor(.secondary).textSelection(.enabled)
            }
            if let found = target.discovery {
                Text("\(AudioToolText.format(found.start)) to \(AudioToolText.format(found.end))")
                    .font(.caption).monospacedDigit()
                if !found.note.isEmpty {
                    Text(found.note).textSelection(.enabled)
                }
            }
            HStack {
                if target.discovery != nil {
                    Button("Replay") {
                        if model.edit(project.id, undo: false, { try $0.select(target.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Button("Clear Discovery") {
                        _ = model.edit(project.id) { try $0.clearDiscovery(target.id) }
                    }
                } else {
                    Button("Found Now") { markNow(target, project: project) }
                        .disabled(!unlocked)
                    if !target.hint.isEmpty && !target.hintUsed {
                        Button("Use Hint") {
                            _ = model.edit(project.id) { try $0.revealHint(target.id) }
                        }
                        .disabled(!unlocked)
                        .help("Using a hint reduces the points for this target")
                    }
                }
                Button(target.discovery == nil ? "Record Time…" : "Edit Discovery…") {
                    let current = model.project(project.id) ?? project
                    discoveryDraft = ListeningHuntDiscoveryDraft(
                        projectID: project.id, targetID: target.id, title: target.title,
                        discovery: target.discovery ?? current.discoveryAroundCurrentPosition()
                    )
                }
                .disabled(!unlocked)
            }
            HStack {
                Button("Edit…") {
                    draft = ListeningHuntDraft(projectID: project.id, target: target)
                }
                Button("Move Up") {
                    _ = model.edit(project.id) { try $0.move(target.id, by: -1) }
                }
                .disabled(project.targets.first?.id == target.id)
                Button("Move Down") {
                    _ = model.edit(project.id) { try $0.move(target.id, by: 1) }
                }
                .disabled(project.targets.last?.id == target.id)
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(target.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func markNow(_ target: ListeningHuntTarget, project: ListeningScavengerHuntProject) {
        let wasPlaying = model.activeID == project.id && model.isPlaying
        if model.edit(project.id, { try $0.discoverAtCurrentPosition(target.id) }), wasPlaying {
            _ = model.play(project.id)
        }
    }

    @ViewBuilder
    private func history(_ project: ListeningScavengerHuntProject) -> some View {
        Text("Completed Rounds").font(.headline)
        if project.rounds.isEmpty {
            Text("Finish a round to save its score.").foregroundColor(.secondary)
        } else {
            Text("Best score: \(project.bestScore)").foregroundColor(.secondary)
            ForEach(Array(project.rounds.enumerated().reversed()), id: \.element.id) { index, round in
                Text("Round \(index + 1): \(round.score) / \(round.maximumScore) points, \(round.targetCount) targets, \(round.hintsUsed) hints")
                    .font(.caption)
            }
        }
    }
}

private struct ListeningHuntEditor: View {
    let draft: ListeningHuntDraft
    @ObservedObject var model: ListeningScavengerHuntModel
    let close: () -> Void

    @State private var target: ListeningHuntTarget
    @State private var error: String?

    init(draft: ListeningHuntDraft, model: ListeningScavengerHuntModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _target = State(initialValue: draft.target)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hunt Target").font(.title2).bold()
            TextField("What should the listener find?", text: $target.title)
                .textFieldStyle(.roundedBorder)
            Picker("Category", selection: $target.category) {
                ForEach(ListeningHuntCategory.allCases) { category in
                    Text(category.title).tag(category)
                }
            }
            TextField("Optional hint", text: $target.hint)
                .textFieldStyle(.roundedBorder)
            Stepper("Points: \(target.points)", value: $target.points, in: 1...100)
            Text("Changing a target clears its discovery and hint for this round.")
                .font(.caption).foregroundColor(.secondary)
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let saved = target
                    if model.edit(draft.projectID, { try $0.save(saved) }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the hunt target"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}

private struct ListeningHuntDiscoveryEditor: View {
    let draft: ListeningHuntDiscoveryDraft
    @ObservedObject var model: ListeningScavengerHuntModel
    let close: () -> Void

    @State private var start: String
    @State private var end: String
    @State private var note: String
    @State private var error: String?

    init(draft: ListeningHuntDiscoveryDraft, model: ListeningScavengerHuntModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _start = State(initialValue: String(draft.discovery.start))
        _end = State(initialValue: String(draft.discovery.end))
        _note = State(initialValue: draft.discovery.note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.title).font(.title2).bold()
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            Text("Note")
            TextEditor(text: $note)
                .frame(minHeight: 90)
                .border(Color.secondary.opacity(0.3))
            if let error {
                Text(error).foregroundColor(.red)
            }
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
            let discovery = ListeningHuntDiscovery(
                start: try AudioToolText.parse(start),
                end: try AudioToolText.parse(end),
                note: note
            )
            if model.edit(draft.projectID, { try $0.discover(draft.targetID, discovery: discovery) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the discovery"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
