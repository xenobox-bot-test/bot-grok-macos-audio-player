import SwiftUI
import AudioPlayerCore

public typealias EpisodePreviewSamplerModel = AudioProjectModel<EpisodePreviewProject>

private struct EpisodePreviewDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let sample: EpisodePreviewSample
}

struct EpisodePreviewSamplerView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: EpisodePreviewSamplerModel
    let close: () -> Void

    @State private var draft: EpisodePreviewDraft?
    @State private var replaceOnImport = false

    var body: some View {
        ListenerToolShell(
            player: player,
            model: model,
            title: "Episode Preview Sampler",
            introduction: "Listen to short samples from different parts of an episode, rate them, and decide whether to listen to the whole episode.",
            close: close,
            make: { try EpisodePreviewProject(name: $0, track: $1) }
        ) { project in
            playback(project)
            Divider()
            EpisodePreviewGenerator(model: model, project: project)
            Divider()
            sampleList(project)
            Divider()
            EpisodePreviewDecisionEditor(model: model, project: project)
            Divider()
            transfer(project)
        }
        .sheet(item: $draft) { value in
            EpisodePreviewEditor(draft: value, model: model, close: { draft = nil })
        }
    }

    @ViewBuilder
    private func playback(_ project: EpisodePreviewProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            Text("\(project.samples.filter(\.heard).count) of \(project.samples.count) samples heard")
                .foregroundColor(.secondary)
        }
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.secondary.opacity(0.15))
                ForEach(project.samples) { sample in
                    Rectangle()
                        .fill(sample.isFavorite ? Color.orange : Color.accentColor.opacity(sample.heard ? 0.45 : 0.9))
                        .frame(width: max(1, geometry.size.width * CGFloat(sample.duration / project.audio.duration)))
                        .offset(x: geometry.size.width * CGFloat((sample.start - project.audio.start) / project.audio.duration))
                }
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 2)
                    .offset(x: min(max(0, geometry.size.width - 2),
                                   geometry.size.width * CGFloat((project.position - project.audio.start) / project.audio.duration)))
            }
            .cornerRadius(4)
        }
        .frame(height: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview sample timeline")

        Picker("Playback", selection: Binding<EpisodePreviewMode>(
            get: { model.project(project.id)?.mode ?? .allSamples },
            set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
        )) {
            ForEach(EpisodePreviewMode.allCases) { mode in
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
        HStack {
            if project.mode != .fullEpisode {
                Button("Previous Sample") { move(project, -1) }
                    .disabled(project.queue.first?.id == project.currentSampleID || project.queue.isEmpty)
                Button("Next Sample") { move(project, 1) }
                    .disabled(project.queue.last?.id == project.currentSampleID || project.queue.isEmpty)
                Text("Sample time \(AudioToolText.format(project.sampleDuration))")
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("Reset Progress") {
                _ = model.edit(project.id) { $0.resetProgress() }
            }
        }
        Toggle("Pause after each sample", isOn: Binding<Bool>(
            get: { model.project(project.id)?.pauseAfterSample ?? false },
            set: { value in _ = model.edit(project.id) { $0.setPauseAfterSample(value) } }
        ))
    }

    private func move(_ project: EpisodePreviewProject, _ offset: Int) {
        let wasPlaying = model.activeID == project.id && model.isPlaying
        if model.edit(project.id, undo: false, { try $0.moveSample(by: offset) }), wasPlaying {
            _ = model.play(project.id)
        }
    }

    @ViewBuilder
    private func sampleList(_ project: EpisodePreviewProject) -> some View {
        HStack {
            Text("Samples").font(.headline)
            Spacer()
            Button("Add Sample") {
                var gaps: [(start: TimeInterval, end: TimeInterval)] = []
                var cursor = project.audio.start
                for sample in project.samples {
                    if sample.start - cursor >= 0.1 {
                        gaps.append((start: cursor, end: sample.start))
                    }
                    cursor = sample.end
                }
                if project.audio.end - cursor >= 0.1 {
                    gaps.append((start: cursor, end: project.audio.end))
                }
                let preferred = gaps.first { $0.end - max($0.start, project.position) >= 0.1 }
                guard let gap = preferred ?? gaps.first else {
                    model.report(AudioToolError.invalid("There is no free space for another sample"))
                    return
                }
                let start = preferred == nil ? gap.start : max(gap.start, project.position)
                draft = EpisodePreviewDraft(
                    projectID: project.id,
                    sample: EpisodePreviewSample(start: start, end: min(gap.end, start + 10))
                )
            }
        }
        if project.samples.isEmpty {
            Text("No preview samples. Generate samples or add one.").foregroundColor(.secondary)
        }
        ForEach(Array(project.samples.enumerated()), id: \.element.id) { index, sample in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Sample \(index + 1)").bold()
                    Text("\(AudioToolText.format(sample.start)) to \(AudioToolText.format(sample.end))")
                        .monospacedDigit()
                    if sample.heard {
                        Label("Heard", systemImage: "checkmark").foregroundColor(.secondary)
                    }
                    if project.mode != .fullEpisode && project.currentSampleID == sample.id {
                        Text("Current").foregroundColor(.accentColor)
                    }
                    Spacer()
                    Picker("Rating", selection: Binding<Int>(
                        get: { model.project(project.id)?.samples.first(where: { $0.id == sample.id })?.rating ?? 0 },
                        set: { value in
                            _ = model.edit(project.id) { try $0.rate(sample.id, rating: value == 0 ? nil : value) }
                        }
                    )) {
                        Text("Not Rated").tag(0)
                        ForEach(1...5, id: \.self) { rating in
                            Text("\(rating)").tag(rating)
                        }
                    }
                    .frame(width: 160)
                }
                if !sample.note.isEmpty {
                    Text(sample.note).textSelection(.enabled)
                }
                HStack {
                    Button("Play Sample") {
                        if model.edit(project.id, undo: false, { try $0.selectSample(sample.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Button("Continue Episode from Here") {
                        if model.edit(project.id, undo: false, { try $0.continueEpisode(from: sample.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Spacer()
                    Button("Edit") {
                        draft = EpisodePreviewDraft(projectID: project.id, sample: sample)
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.remove(sample.id) }
                    }
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
    }

    private func transfer(_ project: EpisodePreviewProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing samples when importing", isOn: $replaceOnImport)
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
                    Button("Export Text…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "txt") {
                            _ = model.export(project.id, to: url) { $0.textData() }
                        }
                    }
                    .disabled(project.samples.isEmpty)
                    Button("Export CSV…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "csv") {
                            _ = model.export(project.id, to: url) { $0.csvData() }
                        }
                    }
                    .disabled(project.samples.isEmpty)
                }
                Text("Text format: start - end | rating | note, one sample per line. Leave the rating empty if the sample is not rated. JSON also saves the listening decision.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(4)
        }
    }

    private func importFile(_ project: EpisodePreviewProject) {
        guard let url = audioProjectOpenPanel(extensions: ["json", "txt"]) else { return }
        do {
            let data = try readAudioToolImport(url)
            let replacing = replaceOnImport
            let isText = url.pathExtension.lowercased() == "txt"
            if model.edit(project.id, {
                if isText {
                    try $0.importText(data, replacing: replacing)
                } else {
                    try $0.importDocument(data, replacing: replacing)
                }
            }) {
                model.setStatus("Imported preview samples")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import preview samples: \(error.localizedDescription)"))
        }
    }
}

private struct EpisodePreviewGenerator: View {
    @ObservedObject var model: EpisodePreviewSamplerModel
    let project: EpisodePreviewProject
    @State private var count = 5
    @State private var length = "10"
    @State private var lower = "0"
    @State private var upper = ""
    @State private var confirm = false

    var body: some View {
        DisclosureGroup("Generate Samples") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Stepper("Samples: \(count)", value: $count, in: 1...30)
                    TextField("Length in seconds", text: $length)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 140)
                }
                HStack {
                    Text("From")
                    TextField("From", text: $lower).textFieldStyle(.roundedBorder).frame(width: 100)
                    Text("To")
                    TextField("To", text: $upper).textFieldStyle(.roundedBorder).frame(width: 100)
                    Spacer()
                    Button("Generate") {
                        if project.samples.isEmpty {
                            generate()
                        } else {
                            confirm = true
                        }
                    }
                }
                Text("Samples are spread evenly across this range. Generating replaces existing samples and their ratings.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(.top, 4)
        }
        .onAppear {
            upper = String(project.audio.end)
            length = String(min(10, project.audio.duration / 5))
        }
        .onChange(of: project.audio) { audio in
            lower = String(audio.start)
            upper = String(audio.end)
        }
        .confirmationDialog("Replace existing preview samples?", isPresented: $confirm) {
            Button("Replace Samples", role: .destructive) { generate() }
        }
    }

    private func generate() {
        do {
            let duration = try AudioToolText.parse(length)
            let start = try AudioToolText.parse(lower)
            let end = try AudioToolText.parse(upper)
            let number = count
            _ = model.edit(project.id) {
                try $0.regenerate(count: number, length: duration, from: start, to: end)
            }
        } catch {
            model.report(error)
        }
    }
}

private struct EpisodePreviewDecisionEditor: View {
    @ObservedObject var model: EpisodePreviewSamplerModel
    let project: EpisodePreviewProject
    @State private var decision = EpisodePreviewDecision.undecided
    @State private var note = ""

    var body: some View {
        GroupBox("Listening Decision") {
            VStack(alignment: .leading, spacing: 8) {
                if let average = project.averageRating, let suggested = project.suggestedDecision {
                    HStack {
                        Text(String(format: "Average rating %.1f out of 5", average))
                        Text("Suggestion: \(suggested.title)").foregroundColor(.secondary)
                        Spacer()
                        Button("Use Suggestion") { decision = suggested }
                    }
                } else {
                    Text("Rate samples to get a listening suggestion").foregroundColor(.secondary)
                }
                if let best = project.bestSample {
                    HStack {
                        Text("Highest rated sample starts at \(AudioToolText.format(best.start))")
                        Spacer()
                        Button("Listen from Highest Rated Sample") {
                            if model.edit(project.id, undo: false, { try $0.continueEpisode(from: best.id) }) {
                                _ = model.play(project.id)
                            }
                        }
                    }
                }
                HStack {
                    Picker("Decision", selection: $decision) {
                        ForEach(EpisodePreviewDecision.allCases) { value in
                            Text(value.title).tag(value)
                        }
                    }
                    .frame(maxWidth: 280)
                    TextField("Decision note", text: $note)
                        .textFieldStyle(.roundedBorder)
                    Button("Save Decision") {
                        let value = decision
                        let text = note
                        if model.edit(project.id, { try $0.decide(value, note: text) }) {
                            model.setStatus("Saved listening decision")
                        }
                    }
                }
            }
            .padding(4)
        }
        .onAppear { load() }
        .onChange(of: project.decision) { _ in load() }
        .onChange(of: project.decisionNote) { _ in load() }
    }

    private func load() {
        decision = project.decision
        note = project.decisionNote
    }
}

private struct EpisodePreviewEditor: View {
    let draft: EpisodePreviewDraft
    @ObservedObject var model: EpisodePreviewSamplerModel
    let close: () -> Void
    @State private var start: String
    @State private var end: String
    @State private var rating: Int
    @State private var note: String
    @State private var error: String?

    init(draft: EpisodePreviewDraft, model: EpisodePreviewSamplerModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _start = State(initialValue: audioToolTimeField(draft.sample.start))
        _end = State(initialValue: audioToolTimeField(draft.sample.end))
        _rating = State(initialValue: draft.sample.rating ?? 0)
        _note = State(initialValue: draft.sample.note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Preview Sample").font(.headline)
            HStack {
                Text("Start")
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("End")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Picker("Rating", selection: $rating) {
                Text("Not Rated").tag(0)
                ForEach(1...5, id: \.self) { value in
                    Text("\(value)").tag(value)
                }
            }
            Text("Note")
            TextEditor(text: $note)
                .frame(height: 100)
                .border(Color.secondary.opacity(0.3))
            if let error {
                Text(error).foregroundColor(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func save() {
        do {
            var sample = draft.sample
            sample.start = try audioToolEditedTime(start, original: draft.sample.start)
            sample.end = try audioToolEditedTime(end, original: draft.sample.end)
            sample.rating = rating == 0 ? nil : rating
            sample.note = note
            let value = sample
            if model.edit(draft.projectID, { project in
                var saved = value
                if let current = project.samples.first(where: { $0.id == saved.id }) {
                    saved.heard = current.heard
                }
                try project.save(saved)
            }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the sample"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
