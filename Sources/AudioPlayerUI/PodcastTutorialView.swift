import SwiftUI
import AudioPlayerCore

public typealias PodcastTutorialModel = AudioProjectModel<PodcastTutorialProject>

fileprivate struct TutorialDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let step: TutorialStep
}

struct PodcastTutorialView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastTutorialModel
    let close: () -> Void

    @State private var draft: TutorialDraft?
    @State private var readyOnly = false
    @State private var result = ""
    @State private var confirmReset = false

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Tutorial Walkthrough",
            introduction: "Turn an instructional episode into steps. Prepare materials, follow prerequisite steps, and pause to try each step yourself.",
            close: close,
            make: { try PodcastTutorialProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                summary(project)
                AudioProjectTransport(model: model, project: project)
                replacement(project)
            }
            Divider()
            materials(project)
            Divider()
            steps(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.steps.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
            HStack {
                Spacer()
                Button("Export Tutorial Guide…") {
                    if let url = audioToolSavePanel(name: project.name, extension: "md") {
                        _ = model.export(project.id, to: url) { try $0.guideData() }
                    }
                }
                .disabled(project.steps.isEmpty)
            }
        }
        .sheet(item: $draft) { value in
            TutorialStepEditor(draft: value, model: model, close: { draft = nil })
        }
        .confirmationDialog("Reset all tutorial progress and materials?", isPresented: $confirmReset) {
            Button("Reset Progress", role: .destructive) {
                if let id = model.state.selectedID {
                    _ = model.edit(id) { try $0.resetProgress() }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func summary(_ project: PodcastTutorialProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(project.completedCount) of \(project.steps.count) steps completed")
                Spacer()
                Text("About \(Int(project.remainingMinutes.rounded(.up))) minutes remaining")
                    .foregroundColor(.secondary)
            }
            ProgressView(value: project.progress)
                .accessibilityLabel("Tutorial progress")
            if let current = project.currentStep {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Current step: \(current.title)").bold()
                    if !current.instructions.isEmpty {
                        Text(current.instructions).textSelection(.enabled)
                    }
                    if !current.completed {
                        ForEach(Array(project.blockers(for: current).enumerated()), id: \.offset) { item in
                            Label(item.element, systemImage: "lock")
                                .font(.caption).foregroundColor(.orange)
                        }
                    }
                }
            }
            HStack {
                Toggle("Pause after each step", isOn: Binding<Bool>(
                    get: { project.pauseAfterStep },
                    set: { value in
                        _ = model.edit(project.id) {
                            try $0.configure(pauseAfterStep: value, skipCompleted: $0.skipCompleted)
                        }
                    }
                ))
                Toggle("Skip completed steps", isOn: Binding<Bool>(
                    get: { project.skipCompleted },
                    set: { value in
                        _ = model.edit(project.id) {
                            try $0.configure(pauseAfterStep: $0.pauseAfterStep, skipCompleted: value)
                        }
                    }
                ))
            }
            HStack {
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
                    .disabled(project.steps.isEmpty)
                Button("Next Ready Step") {
                    _ = model.edit(project.id, undo: false) { value in
                        guard let ready = value.readySteps.first else {
                            throw AudioToolError.invalid("No unfinished step is ready. Prepare materials or complete a prerequisite")
                        }
                        try value.select(ready.id)
                    }
                }
                .disabled(project.readySteps.isEmpty)
                Spacer()
                Button("Reset Progress…", role: .destructive) { confirmReset = true }
                    .disabled(project.steps.isEmpty)
            }
        }
    }

    private func replacement(_ project: PodcastTutorialProject) -> some View {
        TutorialReplacement(player: player, model: model, project: project)
    }

    @ViewBuilder
    private func materials(_ project: PodcastTutorialProject) -> some View {
        HStack {
            Text("Materials").font(.headline)
            Spacer()
            Button("Mark All Prepared") {
                _ = model.edit(project.id) { try $0.prepareAllMaterials() }
            }
            .disabled(project.materials.isEmpty || project.materials.allSatisfy(\.prepared))
        }
        if project.materials.isEmpty {
            Text("Add materials to tutorial steps to build a checklist.")
                .foregroundColor(.secondary)
        }
        ForEach(project.materials) { material in
            HStack {
                Toggle(material.name, isOn: Binding<Bool>(
                    get: { material.prepared },
                    set: { value in
                        _ = model.edit(project.id) { try $0.setMaterial(material.id, prepared: value) }
                    }
                ))
                Spacer()
                Text("Needed by \(material.remainingUses) unfinished steps")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    @ViewBuilder
    private func steps(_ project: PodcastTutorialProject) -> some View {
        HStack {
            Text("Tutorial Steps").font(.headline)
            Toggle("Ready steps only", isOn: $readyOnly)
            Spacer()
            Button("Sort by Time") {
                _ = model.edit(project.id) { try $0.sortByTime() }
            }
            .disabled(project.steps.count < 2)
            Button("Add Step") {
                let previousEnd = project.steps.map(\.end).max() ?? 0
                let start = previousEnd < project.audio.end - 0.1 ? previousEnd : 0
                draft = TutorialDraft(
                    projectID: project.id,
                    step: TutorialStep(title: "", start: start, end: min(project.audio.end, start + 10))
                )
            }
        }
        TextField("Result to save when completing a step (optional)", text: $result)
            .textFieldStyle(.roundedBorder)
        if project.steps.isEmpty {
            Text("No tutorial steps yet.").foregroundColor(.secondary)
        } else if readyOnly && project.readySteps.isEmpty {
            Text("No unfinished steps are ready.").foregroundColor(.secondary)
        }
        ForEach(project.steps.filter { step in
            !readyOnly || project.readySteps.contains(where: { $0.id == step.id })
        }) { step in
            row(step, project: project)
        }
    }

    private func row(_ step: TutorialStep, project: PodcastTutorialProject) -> some View {
        let index = project.steps.firstIndex(where: { $0.id == step.id }) ?? 0
        let blockers = project.blockers(for: step)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: step.completed ? "checkmark.circle.fill" : (blockers.isEmpty ? "circle" : "lock.circle"))
                Text("\(index + 1). \(step.title)").bold()
                Spacer()
                Text("\(AudioToolText.format(step.start)) to \(AudioToolText.format(step.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(step.handsOnMinutes) minutes of hands-on work")
                .font(.caption).foregroundColor(.secondary)
            if !step.instructions.isEmpty {
                Text(step.instructions).textSelection(.enabled)
            }
            if !step.prerequisites.isEmpty {
                Text("Requires: " + step.prerequisites.compactMap { id in
                    project.steps.first(where: { $0.id == id })?.title
                }.joined(separator: ", "))
                .font(.caption)
            }
            if !step.materials.isEmpty {
                Text("Materials: " + step.materials.joined(separator: ", "))
                    .font(.caption).foregroundColor(.secondary)
            }
            if !step.result.isEmpty {
                Text("Result: \(step.result)").foregroundColor(.secondary)
            }
            if !step.completed && !blockers.isEmpty {
                Text(blockers.joined(separator: ". "))
                    .font(.caption).foregroundColor(.orange)
            }
            HStack {
                Button("Listen") {
                    if model.edit(project.id, undo: false, { try $0.select(step.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(!step.completed && !blockers.isEmpty)
                Button("Edit…") {
                    draft = TutorialDraft(projectID: project.id, step: step)
                }
                if step.completed {
                    Button("Reopen") {
                        _ = model.edit(project.id) { try $0.reopen(step.id) }
                    }
                    .help("Reopening this step also reopens steps that depend on it")
                } else {
                    Button("Complete") {
                        let text = result
                        if model.edit(project.id, { try $0.complete(step.id, result: text) }) {
                            result = ""
                        }
                    }
                    .disabled(!blockers.isEmpty)
                }
                Spacer()
                Button {
                    _ = model.edit(project.id) { try $0.move(step.id, by: -1) }
                } label: {
                    Image(systemName: "arrow.up")
                }
                .accessibilityLabel("Move step up")
                .disabled(index == 0)
                Button {
                    _ = model.edit(project.id) { try $0.move(step.id, by: 1) }
                } label: {
                    Image(systemName: "arrow.down")
                }
                .accessibilityLabel("Move step down")
                .disabled(index >= project.steps.count - 1)
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(step.id) }
                }
            }
        }
        .padding(10)
        .background(project.currentStepID == step.id ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct TutorialReplacement: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastTutorialModel
    let project: PodcastTutorialProject
    @State private var replacementID: UUID?
    @State private var removeOutOfRange = false

    var body: some View {
        DisclosureGroup("Replace Episode Audio") {
            HStack {
                AudioProjectTrackPicker(player: player, trackID: $replacementID, title: "Replacement")
                Toggle("Remove steps beyond the end", isOn: $removeOutOfRange)
                Button("Replace") {
                    do {
                        let track = try audioProjectTrack(player, replacementID)
                        let remove = removeOutOfRange
                        _ = model.edit(project.id) {
                            try $0.replaceAudio(with: track, removeOutOfRange: remove)
                        }
                    } catch {
                        model.report(error)
                    }
                }
                .disabled(replacementID == nil)
            }
            .padding(.top, 4)
        }
    }
}

private struct TutorialStepEditor: View {
    let draft: TutorialDraft
    @ObservedObject var model: PodcastTutorialModel
    let close: () -> Void

    @State private var step: TutorialStep
    @State private var start: String
    @State private var end: String
    @State private var materials: String
    @State private var error: String?

    init(draft: TutorialDraft, model: PodcastTutorialModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _step = State(initialValue: draft.step)
        _start = State(initialValue: String(draft.step.start))
        _end = State(initialValue: String(draft.step.end))
        _materials = State(initialValue: draft.step.materials.joined(separator: "\n"))
    }

    private var earlier: [TutorialStep] {
        guard let project = model.project(draft.projectID) else { return [] }
        if let index = project.steps.firstIndex(where: { $0.id == draft.step.id }) {
            return Array(project.steps.prefix(index))
        }
        return project.steps
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tutorial Step").font(.title2).bold()
            TextField("Title", text: $step.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            Stepper("Hands-on time: \(step.handsOnMinutes) minutes", value: $step.handsOnMinutes, in: 0...1440)
            Group {
                Text("Instructions")
                TextEditor(text: $step.instructions)
                    .frame(height: 100)
                    .border(Color.secondary.opacity(0.3))
                Text("Materials, one per line")
                TextEditor(text: $materials)
                    .frame(height: 65)
                    .border(Color.secondary.opacity(0.3))
            }
            if !earlier.isEmpty {
                Text("Prerequisites")
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(earlier) { prerequisite in
                            Toggle(prerequisite.title, isOn: Binding<Bool>(
                                get: { step.prerequisites.contains(prerequisite.id) },
                                set: { enabled in
                                    step.prerequisites.removeAll { $0 == prerequisite.id }
                                    if enabled { step.prerequisites.append(prerequisite.id) }
                                }
                            ))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
            }
            if step.completed {
                TextField("Result", text: $step.result).textFieldStyle(.roundedBorder)
            }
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
        .frame(width: 540)
    }

    private func save() {
        do {
            var value = step
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            value.materials = materials.components(separatedBy: .newlines)
                .map { AudioToolText.clean($0) }
                .filter { !$0.isEmpty }
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the tutorial step"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
