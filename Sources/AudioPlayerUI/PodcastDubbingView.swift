import SwiftUI
import AudioPlayerCore

public typealias PodcastDubbingModel = AudioProjectModel<PodcastDubbingProject>

fileprivate struct PodcastDubbingDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let line: PodcastDubbingLine
}

fileprivate struct PodcastDubbingTakeDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let line: PodcastDubbingLine
}

struct PodcastDubbingView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastDubbingModel
    let close: () -> Void

    @State private var draft: PodcastDubbingDraft?
    @State private var takeDraft: PodcastDubbingTakeDraft?
    @State private var language = ""
    @State private var confirmLanguage = false
    @State private var shift = ""
    @State private var actor = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Dubbing Studio",
            introduction: "Write a dubbing script, cast actors for each character, check speaking pace, and approve takes that fit the original timing.",
            close: close,
            make: { try PodcastDubbingProject(name: $0, track: $1) }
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
                if let line = project.currentLine {
                    GroupBox("Current Line") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line.character).font(.headline)
                            Text(line.dubbed.isEmpty ? line.original : line.dubbed)
                                .font(.title3).textSelection(.enabled)
                            if !line.direction.isEmpty {
                                Text(line.direction).foregroundColor(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Divider()
            settings(project)
            Divider()
            castSection(project)
            Divider()
            lineSection(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.lines.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            PodcastDubbingEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $takeDraft) { value in
            PodcastDubbingTakeEditor(draft: value, model: model, close: { takeDraft = nil })
        }
        .confirmationDialog("Change the dubbing language? This clears all dubbed text and takes.",
                            isPresented: $confirmLanguage) {
            Button("Change Language", role: .destructive) {
                let value = language
                if let id = model.state.selectedID,
                   model.edit(id, { try $0.setLanguage(value) }) {
                    language = ""
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func configure(_ project: PodcastDubbingProject,
                           mode: PodcastDubbingMode? = nil,
                           pace: Int? = nil, tolerance: Double? = nil,
                           pause: Bool? = nil) {
        _ = model.edit(project.id) { value in
            try value.configure(
                mode: mode ?? value.mode,
                character: value.characterFilter,
                maximumWordsPerMinute: pace ?? value.maximumWordsPerMinute,
                tolerance: tolerance ?? value.tolerance,
                pauseAfterLine: pause ?? value.pauseAfterLine
            )
        }
    }

    private func controls(_ project: PodcastDubbingProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Playback", selection: Binding<PodcastDubbingMode>(
                get: { project.mode },
                set: { configure(project, mode: $0) }
            )) {
                ForEach(PodcastDubbingMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("Character", selection: Binding<String?>(
                    get: { project.characterFilter },
                    set: { character in
                        _ = model.edit(project.id) { value in
                            try value.configure(
                                mode: value.mode, character: character,
                                maximumWordsPerMinute: value.maximumWordsPerMinute,
                                tolerance: value.tolerance, pauseAfterLine: value.pauseAfterLine
                            )
                        }
                    }
                )) {
                    Text("All Characters").tag(String?.none)
                    ForEach(project.cast) { member in
                        Text(member.character).tag(Optional(member.character))
                    }
                }
                Toggle("Pause after each line", isOn: Binding<Bool>(
                    get: { project.pauseAfterLine },
                    set: { configure(project, pause: $0) }
                ))
                .disabled(project.mode == .entireEpisode)
            }
            ProgressView(value: project.progress)
                .accessibilityLabel("Approved dubbing lines")
            HStack {
                Text("\(project.approvedCount) of \(project.lines.count) lines approved in \(project.language)")
                    .foregroundColor(.secondary)
                Spacer()
                Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
            }
            if project.playbackSegments.isEmpty {
                Label("No audio matches this playback mode", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func settings(_ project: PodcastDubbingProject) -> some View {
        DisclosureGroup("Language, Timing, and Pace") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("New dubbing language", text: $language)
                        .textFieldStyle(.roundedBorder)
                    Button("Change Language…") { confirmLanguage = true }
                        .disabled(AudioToolText.clean(language).isEmpty ||
                                  AudioToolText.clean(language) == project.language)
                }
                Stepper("Maximum pace: \(project.maximumWordsPerMinute) words per minute",
                        value: Binding<Int>(
                            get: { project.maximumWordsPerMinute },
                            set: { configure(project, pace: $0) }
                        ), in: 60...300, step: 10)
                Stepper("Timing tolerance: \(String(format: "%.1f", project.tolerance)) seconds",
                        value: Binding<Double>(
                            get: { project.tolerance },
                            set: { configure(project, tolerance: $0) }
                        ), in: 0...5, step: 0.5)
                Text("Reducing the tolerance removes approval from takes that no longer fit.")
                    .font(.caption).foregroundColor(.secondary)
                HStack {
                    TextField("Shift in seconds, negative to move earlier", text: $shift)
                        .textFieldStyle(.roundedBorder)
                    Button("Shift All Lines") {
                        let text = AudioToolText.clean(shift)
                        guard let offset = Double(text), offset.isFinite else {
                            model.report(AudioToolError.invalid("Enter the shift as a number of seconds"))
                            return
                        }
                        if model.edit(project.id, { try $0.shiftLines(by: offset) }) {
                            shift = ""
                        }
                    }
                    .disabled(project.lines.isEmpty)
                }
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private func castSection(_ project: PodcastDubbingProject) -> some View {
        if !project.cast.isEmpty {
            DisclosureGroup("Cast") {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Actor name, or leave empty to clear casting", text: $actor)
                        .textFieldStyle(.roundedBorder)
                    Text("Changing an actor clears that character's takes.")
                        .font(.caption).foregroundColor(.secondary)
                    ForEach(project.cast) { member in
                        HStack {
                            Text(member.character).bold()
                            Text(member.actor.isEmpty ? "Not cast" : member.actor)
                            Spacer()
                            Text("\(member.approvedCount)/\(member.lineCount) approved, \(AudioToolText.format(member.duration))")
                                .font(.caption).foregroundColor(.secondary)
                            Button("Assign Actor") {
                                let name = actor
                                _ = model.edit(project.id) {
                                    try $0.castActor(name, as: member.character)
                                }
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    @ViewBuilder
    private func lineSection(_ project: PodcastDubbingProject) -> some View {
        HStack {
            Text("Dubbing Script").font(.headline)
            Spacer()
            Button("Add Line") {
                let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                let character = project.characterFilter ?? ""
                let actor = project.cast.first(where: { $0.character == character })?.actor ?? ""
                draft = PodcastDubbingDraft(
                    projectID: project.id,
                    line: PodcastDubbingLine(character: character, actor: actor,
                                             start: start, end: min(project.audio.end, start + 5))
                )
            }
        }
        if project.visibleLines.isEmpty {
            Text("No dubbing lines yet.").foregroundColor(.secondary)
        }
        ForEach(project.visibleLines) { line in
            row(line, project: project)
        }
    }

    private func row(_ line: PodcastDubbingLine, project: PodcastDubbingProject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(line.character).bold()
                if !line.actor.isEmpty {
                    Text(line.actor).foregroundColor(.secondary)
                }
                Spacer()
                Text("\(AudioToolText.format(line.start)) to \(AudioToolText.format(line.end))")
                    .font(.caption).monospacedDigit()
                if line.approvedTakeID != nil {
                    Label("Approved", systemImage: "checkmark.circle.fill").foregroundColor(.green)
                }
            }
            Text(line.original).foregroundColor(.secondary).textSelection(.enabled)
            if line.dubbed.isEmpty {
                Text("No dubbed text yet").italic().foregroundColor(.orange)
            } else {
                Text(line.dubbed).textSelection(.enabled)
                Text("\(Int(line.wordsPerMinute.rounded())) words per minute" +
                     (project.isTooFast(line) ? ", faster than the selected pace" : ""))
                    .font(.caption)
                    .foregroundColor(project.isTooFast(line) ? .orange : .secondary)
            }
            if !line.direction.isEmpty {
                Text("Direction: \(line.direction)").font(.caption).foregroundColor(.secondary)
            }
            ForEach(Array(line.takes.enumerated()), id: \.element.id) { index, take in
                HStack {
                    Text("Take \(index + 1): \(String(format: "%.1f", take.duration)) s, \(take.rating)/5")
                    if !line.fits(take, tolerance: project.tolerance) {
                        Text("Outside timing tolerance").foregroundColor(.orange)
                    }
                    if !take.note.isEmpty {
                        Text(take.note).foregroundColor(.secondary)
                    }
                    Spacer()
                    if line.approvedTakeID == take.id {
                        Button("Remove Approval") {
                            _ = model.edit(project.id) { try $0.approve(nil, for: line.id) }
                        }
                    } else {
                        Button("Approve") {
                            _ = model.edit(project.id) { try $0.approve(take.id, for: line.id) }
                        }
                        .disabled(!line.fits(take, tolerance: project.tolerance) || line.dubbed.isEmpty)
                    }
                    Button("Delete Take", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeTake(take.id, from: line.id) }
                    }
                }
                .font(.caption)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(line.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    draft = PodcastDubbingDraft(projectID: project.id, line: line)
                }
                Button("Add Take…") {
                    takeDraft = PodcastDubbingTakeDraft(projectID: project.id, line: line)
                }
                .disabled(line.dubbed.isEmpty || line.takes.count >= 20)
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(line.id) }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct PodcastDubbingEditor: View {
    let draft: PodcastDubbingDraft
    @ObservedObject var model: PodcastDubbingModel
    let close: () -> Void

    @State private var line: PodcastDubbingLine
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: PodcastDubbingDraft, model: PodcastDubbingModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _line = State(initialValue: draft.line)
        _start = State(initialValue: String(draft.line.start))
        _end = State(initialValue: String(draft.line.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Dubbing Line").font(.title2).bold()
            HStack {
                TextField("Character", text: $line.character).textFieldStyle(.roundedBorder)
                TextField("Actor", text: $line.actor).textFieldStyle(.roundedBorder)
            }
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Original line")
            TextEditor(text: $line.original)
                .frame(minHeight: 65)
                .border(Color.secondary.opacity(0.3))
            Text("Dubbed line")
            TextEditor(text: $line.dubbed)
                .frame(minHeight: 65)
                .border(Color.secondary.opacity(0.3))
            TextField("Delivery direction", text: $line.direction)
                .textFieldStyle(.roundedBorder)
            Text("Changing this line clears its takes. Use Cast to change an actor for an existing character.")
                .font(.caption).foregroundColor(.secondary)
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
        .frame(width: 560)
    }

    private func save() {
        do {
            var value = line
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the dubbing line"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PodcastDubbingTakeEditor: View {
    let draft: PodcastDubbingTakeDraft
    @ObservedObject var model: PodcastDubbingModel
    let close: () -> Void

    @State private var duration: String
    @State private var rating = 3
    @State private var note = ""
    @State private var error: String?

    init(draft: PodcastDubbingTakeDraft, model: PodcastDubbingModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _duration = State(initialValue: String(draft.line.duration))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Record Dubbing Take").font(.title2).bold()
            Text(draft.line.dubbed).foregroundColor(.secondary)
            TextField("Take duration", text: $duration).textFieldStyle(.roundedBorder)
            Text("Original line duration: \(AudioToolText.format(draft.line.duration))")
                .font(.caption).foregroundColor(.secondary)
            Picker("Rating", selection: $rating) {
                ForEach(1...5, id: \.self) { value in
                    Text(String(value)).tag(value)
                }
            }
            .pickerStyle(.segmented)
            TextField("Note", text: $note).textFieldStyle(.roundedBorder)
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
            let take = PodcastDubbingTake(duration: try AudioToolText.parse(duration),
                                          rating: rating, note: note)
            if model.edit(draft.projectID, { try $0.addTake(take, to: draft.line.id) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the take"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
