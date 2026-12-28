import SwiftUI
import AudioPlayerCore

public typealias GuidedBreathingModel = AudioProjectModel<GuidedBreathingProject>

struct GuidedBreathingView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: GuidedBreathingModel
    let close: () -> Void

    @State private var mergeHistory = true
    @State private var reviewing: BreathingReviewDraft?

    var body: some View {
        ListenerToolShell(
            player: player,
            model: model,
            title: "Guided Breathing",
            introduction: "Follow a visual breathing guide while listening, choose a breathing pattern, and keep a record of completed sessions.",
            close: close,
            make: { try GuidedBreathingProject(name: $0, track: $1) }
        ) { project in
            session(project)
            Divider()
            GuidedBreathingSettings(model: model, project: project)
            Divider()
            history(project)
            Divider()
            transfer(project)
        }
        .sheet(item: $reviewing) { draft in
            BreathingReviewEditor(draft: draft, model: model, close: { reviewing = nil })
        }
    }

    @ViewBuilder
    private func session(_ project: GuidedBreathingProject) -> some View {
        Text(project.audio.sourceTitle).font(.headline)
        if !project.intention.isEmpty {
            Text(project.intention).foregroundColor(.secondary).textSelection(.enabled)
        }
        HStack(spacing: 24) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.08))
                Circle()
                    .fill(Color.accentColor.opacity(0.28))
                    .frame(width: 60 + 100 * CGFloat(project.breathSize),
                           height: 60 + 100 * CGFloat(project.breathSize))
                VStack(spacing: 4) {
                    Text(project.finished ? "Complete" : (project.currentStep?.kind.title ?? "Ready"))
                        .font(.headline)
                    if !project.finished, let step = project.currentStep {
                        Text(AudioToolText.format(max(0, step.end - project.position)))
                            .monospacedDigit()
                    }
                }
            }
            .frame(width: 170, height: 170)
            .animation(.easeInOut(duration: 0.15), value: project.breathSize)
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: 8) {
                if let step = project.currentStep {
                    Text("Cycle \(step.cycle) of \(project.cycles)").font(.title3).bold()
                }
                ProgressView(value: min(project.elapsed, project.totalDuration), total: project.totalDuration)
                Text("\(AudioToolText.format(project.elapsed)) of \(AudioToolText.format(project.totalDuration))")
                    .monospacedDigit().foregroundColor(.secondary)
                if project.totalDuration > project.audio.end - project.audioStart {
                    Text("The audio returns to its starting point when the next breathing phase would go beyond the end.")
                        .font(.caption).foregroundColor(.secondary)
                }
                HStack {
                    Button("Previous Cycle") {
                        move(project, by: -1)
                    }
                    .disabled((project.currentStep?.cycle ?? 1) <= 1)
                    Button("Next Cycle") {
                        move(project, by: 1)
                    }
                    .disabled((project.currentStep?.cycle ?? project.cycles) >= project.cycles)
                    Button("Start Over") {
                        _ = model.edit(project.id) { $0.restart() }
                    }
                }
            }
        }
        AudioProjectTransport(model: model, project: project)
        ListenerEpisodeControls(
            player: player, model: model, project: project,
            duration: project.audio.end, position: project.position,
            replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
        )
        DisclosureGroup("Breathing Schedule") {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(project.steps) { step in
                    HStack {
                        Text("Cycle \(step.cycle)").frame(width: 80, alignment: .leading)
                        Text(step.kind.title).frame(width: 110, alignment: .leading)
                        Text("\(AudioToolText.format(step.start)) to \(AudioToolText.format(step.end))")
                            .monospacedDigit()
                        Spacer()
                        if step.id == project.stepIndex && !project.finished {
                            Image(systemName: "speaker.wave.2")
                                .accessibilityLabel("Current phase")
                        }
                    }
                    .foregroundColor(step.id == project.stepIndex ? .accentColor : .primary)
                }
            }
            .padding(.top, 4)
        }
    }

    private func move(_ project: GuidedBreathingProject, by offset: Int) {
        guard let cycle = model.project(project.id)?.currentStep?.cycle else { return }
        let wasPlaying = model.activeID == project.id && model.isPlaying
        if model.edit(project.id, undo: false, { try $0.move(toCycle: cycle + offset) }), wasPlaying {
            _ = model.play(project.id)
        }
    }

    @ViewBuilder
    private func history(_ project: GuidedBreathingProject) -> some View {
        HStack {
            Text("Completed Sessions").font(.headline)
            Spacer()
            Text("\(project.history.count) sessions, \(AudioToolText.format(project.history.reduce(0) { $0 + $1.duration }))")
                .foregroundColor(.secondary)
        }
        if project.history.isEmpty {
            Text("Completed breathing sessions will appear here").foregroundColor(.secondary)
        }
        ForEach(project.history.reversed()) { record in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(record.date, style: .date)
                    Text(record.date, style: .time).foregroundColor(.secondary)
                    Text("\(record.cycles) cycles")
                    if let comfort = record.comfort {
                        Text("Comfort \(comfort)/5")
                    }
                    Spacer()
                    Button("Review") {
                        reviewing = BreathingReviewDraft(projectID: project.id, record: record)
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeHistory(record.id) }
                    }
                }
                if !record.reflection.isEmpty {
                    Text(record.reflection).textSelection(.enabled)
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
    }

    private func transfer(_ project: GuidedBreathingProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Merge history when importing JSON", isOn: $mergeHistory)
                    Spacer()
                    Button("Import…") { importFile(project) }
                }
                HStack {
                    Spacer()
                    Button("Export JSON…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "json") {
                            _ = model.export(project.id, to: url) { try $0.documentData() }
                        }
                    }
                    Button("Export Pattern…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "txt") {
                            _ = model.export(project.id, to: url) { $0.textData() }
                        }
                    }
                    Button("Export History CSV…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "csv") {
                            _ = model.export(project.id, to: url) { $0.csvData() }
                        }
                    }
                    .disabled(project.history.isEmpty)
                }
                Text("Pattern format: inhale | hold | exhale | rest | cycles, with durations in seconds. Importing restarts the current session.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(4)
        }
    }

    private func importFile(_ project: GuidedBreathingProject) {
        guard let url = audioProjectOpenPanel(extensions: ["json", "txt"]) else { return }
        do {
            let data = try readAudioToolImport(url)
            let merging = mergeHistory
            let isText = url.pathExtension.lowercased() == "txt"
            if model.edit(project.id, {
                if isText {
                    try $0.importText(data)
                } else {
                    try $0.importDocument(data, mergingHistory: merging)
                }
            }) {
                model.setStatus("Imported guided breathing settings")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import guided breathing: \(error.localizedDescription)"))
        }
    }
}

private struct GuidedBreathingSettings: View {
    @ObservedObject var model: GuidedBreathingModel
    let project: GuidedBreathingProject

    @State private var inhale = ""
    @State private var holdFull = ""
    @State private var exhale = ""
    @State private var holdEmpty = ""
    @State private var cycles = 5
    @State private var audioStart = ""
    @State private var pauseBetweenCycles = false
    @State private var intention = ""

    private struct SettingsKey: Equatable {
        var pattern: BreathingPattern
        var cycles: Int
        var audioStart: TimeInterval
        var pause: Bool
        var intention: String
    }

    private var key: SettingsKey {
        SettingsKey(pattern: project.pattern, cycles: project.cycles, audioStart: project.audioStart,
                    pause: project.pauseBetweenCycles, intention: project.intention)
    }

    var body: some View {
        GroupBox("Breathing Settings") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Presets")
                    ForEach(BreathingPreset.allCases) { preset in
                        Button(preset.title) { fill(preset.pattern) }
                    }
                }
                HStack {
                    field("Breathe In", text: $inhale)
                    field("Hold", text: $holdFull)
                    field("Breathe Out", text: $exhale)
                    field("Rest", text: $holdEmpty)
                }
                HStack {
                    Stepper("Cycles: \(cycles)", value: $cycles, in: 1...100)
                    TextField("Audio start", text: $audioStart)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                    Toggle("Pause between cycles", isOn: $pauseBetweenCycles)
                }
                TextField("Intention for this session", text: $intention)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Text("Saving changes restarts the session. Durations are in seconds.")
                        .font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Button("Fit Cycles to Audio") {
                        _ = model.edit(project.id) { try $0.fitCyclesToAudio() }
                    }
                    Button("Save Settings") { save() }
                }
            }
            .padding(4)
        }
        .onAppear { load() }
        .onChange(of: key) { _ in load() }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption)
            TextField(title, text: text).textFieldStyle(.roundedBorder)
        }
    }

    private func fill(_ pattern: BreathingPattern) {
        inhale = String(pattern.inhale)
        holdFull = String(pattern.holdFull)
        exhale = String(pattern.exhale)
        holdEmpty = String(pattern.holdEmpty)
    }

    private func load() {
        fill(project.pattern)
        cycles = project.cycles
        audioStart = String(project.audioStart)
        pauseBetweenCycles = project.pauseBetweenCycles
        intention = project.intention
    }

    private func save() {
        do {
            let pattern = BreathingPattern(
                inhale: try AudioToolText.parse(inhale),
                holdFull: try AudioToolText.parse(holdFull),
                exhale: try AudioToolText.parse(exhale),
                holdEmpty: try AudioToolText.parse(holdEmpty)
            )
            let start = try AudioToolText.parse(audioStart)
            let count = cycles
            let pause = pauseBetweenCycles
            let text = intention
            if model.edit(project.id, {
                try $0.configure(pattern: pattern, cycles: count, audioStart: start,
                                 pauseBetweenCycles: pause, intention: text)
            }) {
                model.setStatus("Saved breathing settings")
            }
        } catch {
            model.report(error)
        }
    }
}

private struct BreathingReviewDraft: Identifiable {
    var id: UUID { record.id }
    let projectID: UUID
    let record: BreathingSessionRecord
}

private struct BreathingReviewEditor: View {
    let draft: BreathingReviewDraft
    @ObservedObject var model: GuidedBreathingModel
    let close: () -> Void
    @State private var comfort: Int
    @State private var reflection: String
    @State private var error: String?

    init(draft: BreathingReviewDraft, model: GuidedBreathingModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _comfort = State(initialValue: draft.record.comfort ?? 0)
        _reflection = State(initialValue: draft.record.reflection)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Review Breathing Session").font(.headline)
            Picker("Comfort", selection: $comfort) {
                Text("Not Rated").tag(0)
                ForEach(1...5, id: \.self) { value in
                    Text("\(value)").tag(value)
                }
            }
            Text("Reflection")
            TextEditor(text: $reflection)
                .frame(height: 120)
                .border(Color.secondary.opacity(0.3))
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    let rating: Int? = comfort == 0 ? nil : comfort
                    let text = reflection
                    let id = draft.record.id
                    if model.edit(draft.projectID, { try $0.review(id, comfort: rating, reflection: text) }) {
                        close()
                    } else {
                        error = model.errorText ?? "Could not save the review"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
