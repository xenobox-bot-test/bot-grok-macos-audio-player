import SwiftUI
import AudioPlayerCore

public typealias RhythmMapModel = AudioProjectModel<RhythmMapProject>

private struct RhythmSectionDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let section: RhythmSection
}

struct RhythmMapView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: RhythmMapModel
    let close: () -> Void

    @State private var draft: RhythmSectionDraft?
    @State private var replaceOnImport = false

    var body: some View {
        ListenerToolShell(
            player: player,
            model: model,
            title: "Rhythm Map",
            introduction: "Mark musical sections, tap along to measure their tempo, and listen to specific bars.",
            close: close,
            make: { try RhythmMapProject(name: $0, track: $1) }
        ) { project in
            playback(project)
            Divider()
            RhythmTapPanel(player: player, model: model, project: project)
            Divider()
            sectionList(project)
            Divider()
            transfer(project)
        }
        .sheet(item: $draft) { value in
            RhythmSectionEditor(draft: value, model: model, close: { draft = nil })
        }
    }

    @ViewBuilder
    private func playback(_ project: RhythmMapProject) -> some View {
        HStack {
            Text(project.audio.sourceTitle).font(.headline)
            Spacer()
            if let average = project.averageBPM {
                Text(String(format: "Average %.1f BPM", average)).foregroundColor(.secondary)
            }
        }
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.secondary.opacity(0.15))
                ForEach(project.sections) { section in
                    Rectangle()
                        .fill(Color.accentColor.opacity(project.currentSection?.id == section.id ? 0.9 : 0.45))
                        .frame(width: max(1, geometry.size.width * CGFloat(section.duration / project.audio.duration)))
                        .offset(x: geometry.size.width * CGFloat((section.start - project.audio.start) / project.audio.duration))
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
        .accessibilityLabel("Rhythm section timeline")

        Picker("Playback", selection: Binding<RhythmPlaybackMode>(
            get: { model.project(project.id)?.mode ?? .fullEpisode },
            set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
        )) {
            ForEach(RhythmPlaybackMode.allCases) { mode in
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

        GroupBox("Current Beat") {
            VStack(alignment: .leading, spacing: 8) {
                if let section = project.currentSection {
                    HStack {
                        Text(section.title).bold()
                        Text(String(format: "%.1f BPM", section.bpm) + ", " + section.tempoName)
                            .foregroundColor(.secondary)
                        Spacer()
                        if let bar = section.bar(at: project.position),
                           let beat = section.beatInBar(at: project.position) {
                            Text("Bar \(bar) of \(section.barCount), beat \(beat)").monospacedDigit()
                        } else {
                            Text("Before the first downbeat").foregroundColor(.secondary)
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach(1...max(1, section.beatsPerBar), id: \.self) { beat in
                            Circle()
                                .fill(section.beatInBar(at: project.position) == beat
                                      ? (beat == 1 ? Color.orange : Color.accentColor)
                                      : Color.secondary.opacity(0.2))
                                .frame(width: 18, height: 18)
                        }
                    }
                    .accessibilityHidden(true)
                } else {
                    Text("The current position is outside the rhythm sections").foregroundColor(.secondary)
                }
                HStack {
                    Button("Previous Bar") { moveBar(project, -1) }
                        .disabled(project.currentSection == nil)
                    Button("Next Bar") { moveBar(project, 1) }
                        .disabled(project.currentSection == nil)
                    Spacer()
                    Stepper("Plays per section: \(project.repetitions)", value: Binding<Int>(
                        get: { model.project(project.id)?.repetitions ?? 1 },
                        set: { value in _ = model.edit(project.id) { try $0.setRepetitions(value) } }
                    ), in: 1...10)
                    if project.mode != .fullEpisode && project.repetitions > 1 {
                        Text("Play \(project.repetition) of \(project.repetitions)")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(4)
        }
    }

    private func moveBar(_ project: RhythmMapProject, _ offset: Int) {
        do {
            var next = try current(project.id)
            try next.moveBar(by: offset)
            _ = model.seek(project.id, to: next.position)
        } catch {
            model.report(error)
        }
    }

    private func current(_ id: UUID) throws -> RhythmMapProject {
        model.check()
        guard let value = model.project(id) else {
            throw AudioToolError.invalid("This project no longer exists")
        }
        return value
    }

    @ViewBuilder
    private func sectionList(_ project: RhythmMapProject) -> some View {
        HStack {
            Text("Rhythm Sections").font(.headline)
            Spacer()
            Button("Add Section") { addSection(project) }
        }
        if project.sections.isEmpty {
            Text("No rhythm sections yet. Add a section or import a rhythm map.").foregroundColor(.secondary)
        }
        ForEach(project.sections) { section in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(section.title).bold()
                    Text("\(AudioToolText.format(section.start)) to \(AudioToolText.format(section.end))")
                        .monospacedDigit()
                    Spacer()
                    Text(String(format: "%.1f BPM", section.bpm))
                }
                Text("\(section.beatsPerBar) beats per bar, \(section.barCount) bars, first downbeat at \(AudioToolText.format(section.downbeat))")
                    .font(.caption).foregroundColor(.secondary)
                HStack {
                    Button("Play Section") {
                        if model.edit(project.id, undo: false, {
                            if $0.mode == .sections { try $0.setMode(.singleSection) }
                            try $0.selectSection(section.id)
                        }) {
                            _ = model.play(project.id)
                        }
                    }
                    Button("Half Tempo") {
                        _ = model.edit(project.id) { try $0.scaleTempo(section.id, by: 0.5) }
                    }
                    .disabled(section.bpm / 2 < 20)
                    Button("Double Tempo") {
                        _ = model.edit(project.id) { try $0.scaleTempo(section.id, by: 2) }
                    }
                    .disabled(section.bpm * 2 > 300)
                    Spacer()
                    Button("Edit") {
                        draft = RhythmSectionDraft(projectID: project.id, section: section)
                    }
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.remove(section.id) }
                    }
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .cornerRadius(6)
        }
    }

    private func addSection(_ project: RhythmMapProject) {
        var gaps: [(start: TimeInterval, end: TimeInterval)] = []
        var cursor = project.audio.start
        for section in project.sections {
            if section.start - cursor >= 0.1 {
                gaps.append((start: cursor, end: section.start))
            }
            cursor = section.end
        }
        if project.audio.end - cursor >= 0.1 {
            gaps.append((start: cursor, end: project.audio.end))
        }
        let preferred = gaps.first { $0.end - max($0.start, project.position) >= 0.1 }
        guard let gap = preferred ?? gaps.first else {
            model.report(AudioToolError.invalid("There is no free space for another rhythm section"))
            return
        }
        let start = preferred == nil ? gap.start : max(gap.start, project.position)
        draft = RhythmSectionDraft(
            projectID: project.id,
            section: RhythmSection(title: "Section \(project.sections.count + 1)",
                                   start: start, end: min(gap.end, start + 16))
        )
    }

    private func transfer(_ project: RhythmMapProject) -> some View {
        GroupBox("Import and Export") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Replace existing sections when importing", isOn: $replaceOnImport)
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
                    .disabled(project.sections.isEmpty)
                    Button("Export CSV…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "csv") {
                            _ = model.export(project.id, to: url) { $0.csvData() }
                        }
                    }
                    .disabled(project.sections.isEmpty)
                }
                Text("Text format: start - end | BPM | beats per bar | downbeat offset | title, one section per line.")
                    .font(.caption).foregroundColor(.secondary)
            }
            .padding(4)
        }
    }

    private func importFile(_ project: RhythmMapProject) {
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
                model.setStatus("Imported rhythm sections")
            }
        } catch {
            model.report(AudioToolError.invalid("Could not import rhythm sections: \(error.localizedDescription)"))
        }
    }
}

private struct RhythmTapPanel: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: RhythmMapModel
    let project: RhythmMapProject

    @State private var counter = RhythmTapCounter()
    @State private var targetID: UUID?
    @State private var alignDownbeat = false
    @State private var error: String?

    var body: some View {
        GroupBox("Tap Tempo") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Picker("Section", selection: $targetID) {
                        Text("Choose Section").tag(UUID?.none)
                        ForEach(project.sections) { section in
                            Text(section.title).tag(Optional(section.id))
                        }
                    }
                    .frame(maxWidth: 280)
                    Button("Tap") { tap() }
                        .disabled(!(model.activeID == project.id && model.isPlaying))
                    Button("Clear Taps") {
                        counter.reset()
                        error = nil
                    }
                    .disabled(counter.taps.isEmpty)
                }
                HStack {
                    Text("\(counter.taps.count) taps")
                    if let result = try? counter.analysis() {
                        Text(String(format: "%.1f BPM", result.bpm)).bold()
                        Text(String(format: "Consistency %.0f%%", result.consistency * 100))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Toggle("Use first tap as downbeat", isOn: $alignDownbeat)
                    Button("Apply Tempo") { apply() }
                        .disabled(targetID == nil || (try? counter.analysis()) == nil)
                }
                Text("Play the audio and press Tap on each beat. Pausing for more than three seconds starts a new measurement.")
                    .font(.caption).foregroundColor(.secondary)
                if let error {
                    Text(error).foregroundColor(.red).font(.caption)
                }
            }
            .padding(4)
        }
        .onChange(of: project.currentSection?.id) { id in
            if targetID == nil { targetID = id }
        }
        .onChange(of: project.sections.map(\.id)) { ids in
            if let current = targetID, !ids.contains(current) {
                targetID = project.currentSection?.id ?? project.sections.first?.id
                counter.reset()
                error = nil
            }
        }
        .onChange(of: project.audio) { _ in
            counter.reset()
            targetID = nil
        }
        .onAppear {
            if targetID == nil {
                targetID = project.currentSection?.id ?? project.sections.first?.id
            }
        }
    }

    private func tap() {
        guard model.activeID == project.id, model.isPlaying else {
            error = "Start playback before tapping"
            return
        }
        do {
            try counter.tap(at: player.currentTime)
            if targetID == nil {
                targetID = project.currentSection?.id
            }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func apply() {
        guard let targetID else { return }
        let taps = counter
        let align = alignDownbeat
        if model.edit(project.id, { try $0.applyTaps(taps, to: targetID, alignDownbeat: align) }) {
            counter.reset()
            error = nil
            model.setStatus("Applied the tapped tempo")
        } else {
            error = model.errorText ?? "Could not apply the tapped tempo"
        }
    }
}

private struct RhythmSectionEditor: View {
    let draft: RhythmSectionDraft
    @ObservedObject var model: RhythmMapModel
    let close: () -> Void

    @State private var title: String
    @State private var start: String
    @State private var end: String
    @State private var bpm: String
    @State private var beats: Int
    @State private var offset: String
    @State private var splitBar = 2
    @State private var splitTitle = ""
    @State private var error: String?

    init(draft: RhythmSectionDraft, model: RhythmMapModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _title = State(initialValue: draft.section.title)
        _start = State(initialValue: audioToolTimeField(draft.section.start))
        _end = State(initialValue: audioToolTimeField(draft.section.end))
        _bpm = State(initialValue: String(draft.section.bpm))
        _beats = State(initialValue: draft.section.beatsPerBar)
        _offset = State(initialValue: audioToolTimeField(draft.section.downbeatOffset))
    }

    private var existing: RhythmSection? {
        model.project(draft.projectID)?.sections.first { $0.id == draft.section.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Rhythm Section").font(.headline)
            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            HStack {
                Text("Start")
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("End")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            HStack {
                Text("Beats per minute")
                TextField("BPM", text: $bpm).textFieldStyle(.roundedBorder).frame(width: 100)
                Stepper("Beats per bar: \(beats)", value: $beats, in: 1...12)
            }
            HStack {
                Text("First downbeat after start")
                TextField("Seconds", text: $offset).textFieldStyle(.roundedBorder).frame(width: 100)
            }
            if let existing, existing.barCount > 1 {
                Divider()
                Text("Split Saved Section").font(.subheadline).bold()
                HStack {
                    Stepper("Start new section at bar \(splitBar)", value: $splitBar,
                            in: 2...max(2, existing.barCount))
                    TextField("New section title", text: $splitTitle).textFieldStyle(.roundedBorder)
                    Button("Split") {
                        let bar = splitBar
                        let name = splitTitle
                        if model.edit(draft.projectID, {
                            try $0.split(draft.section.id, atBar: bar, newTitle: name)
                        }) {
                            close()
                        } else {
                            error = model.errorText ?? "Could not split the section"
                        }
                    }
                }
                Text("Splitting uses the saved section and discards unsaved edits in this window.")
                    .font(.caption).foregroundColor(.secondary)
            }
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
        .frame(width: 560)
    }

    private func save() {
        do {
            var section = draft.section
            section.title = try AudioToolText.name(title, label: "section title", limit: 120)
            section.start = try audioToolEditedTime(start, original: draft.section.start)
            section.end = try audioToolEditedTime(end, original: draft.section.end)
            section.downbeatOffset = try audioToolEditedTime(offset, original: draft.section.downbeatOffset)
            guard let tempo = Double(AudioToolText.clean(bpm).replacingOccurrences(of: ",", with: ".")),
                  tempo.isFinite else {
                throw AudioToolError.invalid("Enter a valid tempo")
            }
            section.bpm = tempo
            section.beatsPerBar = beats
            let value = section
            if model.edit(draft.projectID, { try $0.save(value) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the rhythm section"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
