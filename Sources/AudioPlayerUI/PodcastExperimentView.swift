import SwiftUI
import AudioPlayerCore

public typealias PodcastExperimentModel = AudioProjectModel<PodcastExperimentProject>

private struct PodcastExperimentDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let experiment: PodcastExperiment
}

private struct PodcastExperimentTrialDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let experiment: PodcastExperiment
    let trial: PodcastExperimentTrial
    let isNew: Bool
}

struct PodcastExperimentView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastExperimentModel
    let close: () -> Void

    @State private var draft: PodcastExperimentDraft?
    @State private var trialDraft: PodcastExperimentTrialDraft?
    @State private var conclusionDraft: PodcastExperimentDraft?
    @State private var replaceOnImport = false
    @State private var search = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Experiment Log",
            introduction: "Try advice from an episode, record measurements over time, and decide whether to adopt it.",
            close: close,
            make: { try PodcastExperimentProject(name: $0, track: $1) }
        ) { project in
            playback(project)
            Divider()
            experimentList(project)
            Divider()
            transfer(project)
        }
        .sheet(item: $draft) { value in
            PodcastExperimentEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $trialDraft) { value in
            PodcastExperimentTrialEditor(draft: value, model: model, close: { trialDraft = nil })
        }
        .sheet(item: $conclusionDraft) { value in
            PodcastExperimentConclusionEditor(draft: value, model: model, close: { conclusionDraft = nil })
        }
    }

    @ViewBuilder
    private func playback(_ project: PodcastExperimentProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            Text("\(project.experiments.filter { $0.status == .active }.count) in progress, \(project.experiments.filter { $0.status == .adopted }.count) adopted")
                .foregroundColor(.secondary)
        }
        Picker("Playback", selection: Binding<PodcastExperimentMode>(
            get: { model.project(project.id)?.mode ?? .active },
            set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
        )) {
            ForEach(PodcastExperimentMode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        if let current = project.currentExperiment {
            Text("Current experiment: \(current.title)").bold()
        }
        AudioProjectTransport(model: model, project: project)
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )
        Toggle("Pause after each experiment", isOn: Binding<Bool>(
            get: { model.project(project.id)?.pauseAfterExperiment ?? true },
            set: { value in _ = model.edit(project.id) { $0.pauseAfterExperiment = value } }
        ))
    }

    @ViewBuilder
    private func experimentList(_ project: PodcastExperimentProject) -> some View {
        HStack {
            Text("Experiments").font(.headline)
            TextField("Search experiments", text: $search)
                .textFieldStyle(.roundedBorder)
            Button("Add Experiment") {
                let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                draft = PodcastExperimentDraft(
                    projectID: project.id,
                    experiment: PodcastExperiment(title: "", start: start,
                                                  end: min(project.audio.end, start + 30), metric: "")
                )
            }
        }
        let query = AudioToolText.clean(search)
        let visible = project.experiments.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
            $0.hypothesis.localizedCaseInsensitiveContains(query) ||
            $0.metric.localizedCaseInsensitiveContains(query) ||
            $0.conclusion.localizedCaseInsensitiveContains(query)
        }
        if visible.isEmpty {
            Text(project.experiments.isEmpty ? "No experiments yet. Add advice that you want to try." : "No experiments match your search.")
                .foregroundColor(.secondary)
        }
        ForEach(visible) { experiment in
            experimentRow(experiment, project: project)
        }
    }

    private func measurement(_ value: Double, _ experiment: PodcastExperiment) -> String {
        PodcastExperimentProject.numberText(value) + (experiment.unit.isEmpty ? "" : " " + experiment.unit)
    }

    private func experimentRow(_ experiment: PodcastExperiment, project: PodcastExperimentProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(experiment.title).bold()
                Text("\(AudioToolText.format(experiment.start)) to \(AudioToolText.format(experiment.end))")
                    .monospacedDigit().foregroundColor(.secondary)
                Spacer()
                Text(experiment.status.title)
                    .foregroundColor(experiment.status == .adopted ? .green : .secondary)
            }
            if !experiment.hypothesis.isEmpty {
                Text(experiment.hypothesis).textSelection(.enabled)
            }
            Text("\(experiment.metric): baseline \(measurement(experiment.baseline, experiment)), target \(measurement(experiment.target, experiment))")
                .font(.callout)
            if let latest = experiment.latest, let average = experiment.average {
                HStack {
                    Text("Latest \(measurement(latest.value, experiment))")
                    Text("Average \(measurement(average, experiment))")
                    if experiment.reachedTarget {
                        Label("Target reached", systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    }
                }
                .font(.caption)
                if let progress = experiment.progress {
                    ProgressView(value: progress)
                }
            }
            if !experiment.conclusion.isEmpty {
                Text("Conclusion: \(experiment.conclusion)").textSelection(.enabled)
            }
            if !experiment.trials.isEmpty {
                DisclosureGroup("Trials (\(experiment.trials.count))") {
                    ForEach(experiment.trials.reversed()) { trial in
                        HStack {
                            Text(trial.date.formatted(date: .abbreviated, time: .shortened))
                            Text(measurement(trial.value, experiment)).monospacedDigit()
                            Text(trial.note).foregroundColor(.secondary)
                            Spacer()
                            if experiment.status == .active {
                                Button("Edit") {
                                    trialDraft = PodcastExperimentTrialDraft(
                                        projectID: project.id, experiment: experiment, trial: trial, isNew: false)
                                }
                                Button("Delete", role: .destructive) {
                                    _ = model.edit(project.id) {
                                        try $0.removeTrial(trial.id, experimentID: experiment.id)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            HStack {
                Button("Play Audio") {
                    if model.edit(project.id, undo: false, { try $0.select(experiment.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = PodcastExperimentDraft(projectID: project.id, experiment: experiment)
                }
                Button("Record Trial…") {
                    trialDraft = PodcastExperimentTrialDraft(
                        projectID: project.id, experiment: experiment,
                        trial: PodcastExperimentTrial(value: experiment.latest?.value ?? experiment.baseline),
                        isNew: true)
                }
                .disabled(experiment.status != .active)
                Button(experiment.status == .active ? "Conclude…" : "Change Conclusion…") {
                    conclusionDraft = PodcastExperimentDraft(projectID: project.id, experiment: experiment)
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(experiment.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private func transfer(_ project: PodcastExperimentProject) -> some View {
        GroupBox("Import and Export") {
            HStack {
                Toggle("Replace when importing", isOn: $replaceOnImport)
                Button("Import JSON…") {
                    guard let url = audioProjectOpenPanel(extensions: ["json"]) else { return }
                    do {
                        let data = try readAudioToolImport(url)
                        let replacing = replaceOnImport
                        if model.edit(project.id, { try $0.importDocument(data, replacing: replacing) }) {
                            model.setStatus("Imported experiments")
                        }
                    } catch {
                        model.report(error)
                    }
                }
                Spacer()
                Button("Export JSON…") {
                    if let url = audioToolSavePanel(name: project.name, extension: "json") {
                        _ = model.export(project.id, to: url) { try $0.documentData() }
                    }
                }
                Button("Export Markdown…") {
                    if let url = audioToolSavePanel(name: project.name, extension: "md") {
                        _ = model.export(project.id, to: url) { $0.markdownData() }
                    }
                }
                .disabled(project.experiments.isEmpty)
            }
            .padding(4)
        }
    }
}

private struct PodcastExperimentEditor: View {
    let draft: PodcastExperimentDraft
    @ObservedObject var model: PodcastExperimentModel
    let close: () -> Void

    @State private var experiment: PodcastExperiment
    @State private var start: String
    @State private var end: String
    @State private var baseline: String
    @State private var target: String
    @State private var error: String?

    init(draft: PodcastExperimentDraft, model: PodcastExperimentModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _experiment = State(initialValue: draft.experiment)
        _start = State(initialValue: String(draft.experiment.start))
        _end = State(initialValue: String(draft.experiment.end))
        _baseline = State(initialValue: String(draft.experiment.baseline))
        _target = State(initialValue: String(draft.experiment.target))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Podcast Experiment").font(.title2).bold()
            TextField("Title", text: $experiment.title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Hypothesis")
            TextEditor(text: $experiment.hypothesis)
                .frame(height: 90).border(Color.secondary.opacity(0.3))
            HStack {
                TextField("Metric", text: $experiment.metric).textFieldStyle(.roundedBorder)
                TextField("Unit (optional)", text: $experiment.unit).textFieldStyle(.roundedBorder)
            }
            .disabled(!experiment.trials.isEmpty)
            HStack {
                Text("Baseline")
                TextField("Baseline", text: $baseline).textFieldStyle(.roundedBorder)
                Text("Target")
                TextField("Target", text: $target).textFieldStyle(.roundedBorder)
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
            var value = experiment
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            value.baseline = try PodcastExperimentProject.parseNumber(baseline)
            value.target = try PodcastExperimentProject.parseNumber(target)
            if model.edit(draft.projectID, { try $0.save(value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the experiment"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PodcastExperimentTrialEditor: View {
    let draft: PodcastExperimentTrialDraft
    @ObservedObject var model: PodcastExperimentModel
    let close: () -> Void

    @State private var trial: PodcastExperimentTrial
    @State private var value: String
    @State private var error: String?

    init(draft: PodcastExperimentTrialDraft, model: PodcastExperimentModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _trial = State(initialValue: draft.trial)
        _value = State(initialValue: String(draft.trial.value))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.isNew ? "Record Trial" : "Edit Trial").font(.title2).bold()
            Text(draft.experiment.title)
            DatePicker("Date", selection: $trial.date, displayedComponents: [.date, .hourAndMinute])
            HStack {
                Text(draft.experiment.metric)
                TextField("Measurement", text: $value).textFieldStyle(.roundedBorder)
                Text(draft.experiment.unit)
            }
            Text("Note")
            TextEditor(text: $trial.note)
                .frame(height: 100).border(Color.secondary.opacity(0.3))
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
            var updated = trial
            updated.value = try PodcastExperimentProject.parseNumber(value)
            if model.edit(draft.projectID, { try $0.saveTrial(updated, experimentID: draft.experiment.id) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the trial"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PodcastExperimentConclusionEditor: View {
    let draft: PodcastExperimentDraft
    @ObservedObject var model: PodcastExperimentModel
    let close: () -> Void

    @State private var status: PodcastExperimentStatus
    @State private var conclusion: String
    @State private var error: String?

    init(draft: PodcastExperimentDraft, model: PodcastExperimentModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _status = State(initialValue: draft.experiment.status == .active ? .inconclusive : draft.experiment.status)
        _conclusion = State(initialValue: draft.experiment.conclusion)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Experiment Conclusion").font(.title2).bold()
            Text(draft.experiment.title)
            Picker("Status", selection: $status) {
                ForEach(PodcastExperimentStatus.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            TextEditor(text: $conclusion)
                .frame(height: 120).border(Color.secondary.opacity(0.3))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let selectedStatus = status
                    let text = conclusion
                    if model.edit(draft.projectID, {
                        try $0.conclude(draft.experiment.id, status: selectedStatus, conclusion: text)
                    }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the conclusion"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
