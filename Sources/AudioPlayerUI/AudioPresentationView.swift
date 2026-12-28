import SwiftUI
import AudioPlayerCore

public typealias AudioPresentationModel = AudioProjectModel<AudioPresentationProject>

fileprivate struct PresentationDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let excerpt: PresentationExcerpt
}

struct AudioPresentationView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioPresentationModel
    let close: () -> Void

    @State private var draft: PresentationDraft?

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Audio Presentation Planner",
            introduction: "Arrange excerpts from your library into a presentation, add speaker notes, fit the presentation to a time limit, and record rehearsals.",
            close: close,
            make: { try AudioPresentationProject(name: $0, track: $1) }
        ) { project in
            AudioPresentationContent(player: player, model: model, project: project, draft: $draft)
        }
        .sheet(item: $draft) { value in
            AudioPresentationEditor(player: player, draft: value, model: model, close: { draft = nil })
        }
    }
}

private struct AudioPresentationContent: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: AudioPresentationModel
    let project: AudioPresentationProject
    @Binding var draft: PresentationDraft?

    @State private var target = ""
    @State private var seekText = ""
    @State private var rehearsalDuration = ""
    @State private var rehearsalNote = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            timing
            Divider()
            presenter
            Divider()
            excerptList
            Divider()
            rehearsalList
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project, canExportText: !project.excerpts.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .onAppear { target = String(project.targetDuration) }
        .onChange(of: project.targetDuration) { value in target = String(value) }
    }

    private var timing: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Planned \(AudioToolText.format(project.totalDuration))").font(.headline)
                Text("Target \(AudioToolText.format(project.targetDuration))").foregroundColor(.secondary)
                Spacer()
                if project.remainingTime < 0 {
                    Label("Over by \(AudioToolText.format(-project.remainingTime))", systemImage: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                } else {
                    Text("\(AudioToolText.format(project.remainingTime)) available").foregroundColor(.secondary)
                }
            }
            ProgressView(value: min(1, project.totalDuration / project.targetDuration))
                .accessibilityLabel("Presentation time used")
            HStack {
                TextField("Target duration", text: $target)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                    .onSubmit { saveTarget() }
                Button("Set Target") { saveTarget() }
                Button("Fit by Disabling Optional Excerpts") {
                    var count = 0
                    if model.edit(project.id, { count = try $0.fitToTarget() }) {
                        model.setStatus("Disabled \(count) optional excerpts to fit the target")
                    }
                }
                .disabled(project.included.isEmpty)
            }
            Toggle("Stop after each excerpt so I can speak", isOn: Binding<Bool>(
                get: { project.pauseAfterExcerpt },
                set: { value in _ = model.edit(project.id) { try $0.setPauseAfterExcerpt(value) } }
            ))
        }
    }

    private var presenter: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Presenter").font(.headline)
            if let current = project.currentExcerpt {
                HStack {
                    Text(current.title).bold()
                    Text(current.audio.sourceTitle).foregroundColor(.secondary)
                    Spacer()
                    if project.finished {
                        Text("Finished").foregroundColor(.secondary)
                    }
                }
                if current.speakerNotes.isEmpty {
                    Text("No speaker notes for this excerpt.").foregroundColor(.secondary)
                } else {
                    Text(current.speakerNotes)
                        .font(.title3)
                        .textSelection(.enabled)
                }
                AudioProjectTransport(model: model, project: project)
                HStack {
                    Button("Previous Excerpt") { moveCurrent(-1) }
                        .disabled(!canMoveCurrent(-1))
                    Button("Next Excerpt") { moveCurrent(1) }
                        .disabled(!canMoveCurrent(1))
                    Button("Start Over") { _ = model.edit(project.id) { $0.restart() } }
                    Spacer()
                    TextField("Go to time", text: $seekText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 100)
                        .onSubmit { go() }
                    Button("Go") { go() }
                }
            } else {
                Text("Add or enable an excerpt to start presenting.").foregroundColor(.secondary)
            }
        }
    }

    private func neighbor(_ offset: Int) -> PresentationExcerpt? {
        let included = project.included
        guard let index = included.firstIndex(where: { $0.id == project.currentExcerptID }),
              included.indices.contains(index + offset) else { return nil }
        return included[index + offset]
    }

    private func canMoveCurrent(_ offset: Int) -> Bool {
        neighbor(offset) != nil
    }

    private func moveCurrent(_ offset: Int) {
        guard let excerpt = neighbor(offset) else { return }
        let wasPlaying = model.activeID == project.id && model.isPlaying
        if model.edit(project.id, undo: false, { try $0.select(excerpt.id) }), wasPlaying {
            _ = model.play(project.id)
        }
    }

    private var excerptList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Excerpts").font(.headline)
                Spacer()
                Button("Add Excerpt") {
                    do {
                        let track = try audioProjectTrack(player, project.audio.trackID)
                        draft = PresentationDraft(
                            projectID: project.id,
                            excerpt: PresentationExcerpt(
                                title: "",
                                audio: AudioToolSegment(track: track, start: 0, end: min(track.duration, 30))
                            )
                        )
                    } catch {
                        if let track = player.currentTrack ?? player.library.first {
                            draft = PresentationDraft(
                                projectID: project.id,
                                excerpt: PresentationExcerpt(
                                    title: "",
                                    audio: AudioToolSegment(track: track, start: 0, end: min(track.duration, 30))
                                )
                            )
                        } else {
                            model.report(error)
                        }
                    }
                }
            }
            if project.excerpts.isEmpty {
                Text("No excerpts yet. Add an excerpt from any episode in your library.")
                    .foregroundColor(.secondary)
            }
            ForEach(Array(project.excerpts.enumerated()), id: \.element.id) { index, excerpt in
                row(excerpt, index: index)
            }
        }
    }

    private func row(_ excerpt: PresentationExcerpt, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle("Include", isOn: Binding<Bool>(
                    get: { excerpt.enabled },
                    set: { value in _ = model.edit(project.id) { try $0.setEnabled(excerpt.id, value) } }
                ))
                .labelsHidden()
                .help("Include this excerpt in the presentation")
                Text("\(index + 1). \(excerpt.title)").bold()
                if excerpt.optional {
                    Text("Optional").foregroundColor(.secondary)
                }
                Spacer()
                if let offset = project.offset(of: excerpt.id) {
                    Text("Starts at \(AudioToolText.format(offset))").monospacedDigit()
                        .foregroundColor(.secondary)
                } else {
                    Text("Disabled").foregroundColor(.secondary)
                }
            }
            Text("\(excerpt.audio.sourceTitle), \(AudioToolText.format(excerpt.audio.start)) to \(AudioToolText.format(excerpt.audio.end)). Speaking time \(AudioToolText.format(excerpt.speakingSeconds)).")
                .font(.caption).foregroundColor(.secondary)
            if let reason = model.unavailableReason(excerpt.audio) {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundColor(.orange)
            }
            if !excerpt.speakerNotes.isEmpty {
                Text(excerpt.speakerNotes).lineLimit(3)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(excerpt.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(!excerpt.enabled)
                Button("Edit…") {
                    draft = PresentationDraft(projectID: project.id, excerpt: excerpt)
                }
                Button("Move Up") {
                    _ = model.edit(project.id) { try $0.move(excerpt.id, by: -1) }
                }
                .disabled(index == 0)
                Button("Move Down") {
                    _ = model.edit(project.id) { try $0.move(excerpt.id, by: 1) }
                }
                .disabled(index == project.excerpts.count - 1)
                Button("Duplicate") {
                    _ = model.edit(project.id) { try $0.duplicate(excerpt.id) }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    _ = model.edit(project.id) { try $0.remove(excerpt.id) }
                }
            }
        }
        .padding(10)
        .background(project.currentExcerptID == excerpt.id
                    ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }

    private var rehearsalList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Rehearsals").font(.headline)
            HStack {
                TextField("Actual duration", text: $rehearsalDuration)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                TextField("Rehearsal note", text: $rehearsalNote)
                    .textFieldStyle(.roundedBorder)
                Button("Save Rehearsal") {
                    do {
                        let duration = try AudioToolText.parse(rehearsalDuration)
                        let note = rehearsalNote
                        if model.edit(project.id, { try $0.recordRehearsal(duration: duration, note: note) }) {
                            rehearsalDuration = ""
                            rehearsalNote = ""
                        }
                    } catch {
                        model.report(error)
                    }
                }
                .disabled(project.included.isEmpty)
            }
            if project.rehearsals.isEmpty {
                Text("Record how long each rehearsal took to compare it with your plan.")
                    .foregroundColor(.secondary)
            }
            ForEach(Array(project.rehearsals.reversed())) { rehearsal in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(rehearsal.date.formatted(date: .abbreviated, time: .shortened)): \(AudioToolText.format(rehearsal.duration))")
                        let difference = rehearsal.duration - rehearsal.plannedDuration
                        Text(verbatim: difference == 0 ? "Matched the planned duration" :
                                "\(AudioToolText.format(abs(difference))) \(difference > 0 ? "longer" : "shorter") than planned")
                            .font(.caption).foregroundColor(.secondary)
                        if !rehearsal.note.isEmpty {
                            Text(rehearsal.note).textSelection(.enabled)
                        }
                    }
                    Spacer()
                    Button("Delete", role: .destructive) {
                        _ = model.edit(project.id) { try $0.removeRehearsal(rehearsal.id) }
                    }
                }
            }
        }
    }

    private func saveTarget() {
        do {
            let value = try AudioToolText.parse(target)
            _ = model.edit(project.id) { try $0.setTarget(value) }
        } catch {
            model.report(error)
        }
    }

    private func go() {
        do {
            let value = try AudioToolText.parse(seekText)
            _ = model.seek(project.id, to: value)
        } catch {
            model.report(error)
        }
    }
}

private struct AudioPresentationEditor: View {
    @ObservedObject var player: PlayerViewModel
    let draft: PresentationDraft
    @ObservedObject var model: AudioPresentationModel
    let close: () -> Void

    @State private var excerpt: PresentationExcerpt
    @State private var trackID: UUID?
    @State private var start: String
    @State private var end: String
    @State private var speaking: String
    @State private var error: String?

    init(player: PlayerViewModel, draft: PresentationDraft, model: AudioPresentationModel,
         close: @escaping () -> Void) {
        self.player = player
        self.draft = draft
        self.model = model
        self.close = close
        _excerpt = State(initialValue: draft.excerpt)
        _trackID = State(initialValue: draft.excerpt.audio.trackID)
        _start = State(initialValue: String(draft.excerpt.audio.start))
        _end = State(initialValue: String(draft.excerpt.audio.end))
        _speaking = State(initialValue: String(draft.excerpt.speakingSeconds))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Presentation Excerpt").font(.title2).bold()
            TextField("Title", text: $excerpt.title).textFieldStyle(.roundedBorder)
            AudioProjectTrackPicker(player: player, trackID: $trackID, title: "Episode")
                .onChange(of: trackID) { value in
                    guard let value, value != excerpt.audio.trackID,
                          let track = player.library.first(where: { $0.id == value }) else { return }
                    excerpt.audio = AudioToolSegment(track: track, start: 0, end: min(track.duration, 30))
                    start = String(excerpt.audio.start)
                    end = String(excerpt.audio.end)
                }
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            HStack {
                TextField("Speaking time after the excerpt", text: $speaking)
                    .textFieldStyle(.roundedBorder)
                Toggle("Optional excerpt", isOn: $excerpt.optional)
                Toggle("Include", isOn: $excerpt.enabled)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Speaker Notes")
                TextEditor(text: $excerpt.speakerNotes)
                    .frame(minHeight: 140)
                    .border(Color.secondary.opacity(0.3))
                Text("Enter times as seconds, minutes:seconds, or hours:minutes:seconds.")
                    .font(.caption).foregroundColor(.secondary)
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
        .frame(width: 560)
    }

    private func save() {
        do {
            let track = try audioProjectTrack(player, trackID)
            var value = excerpt
            value.audio = AudioToolSegment(track: track,
                                           start: try AudioToolText.parse(start),
                                           end: try AudioToolText.parse(end))
            value.speakingSeconds = try AudioToolText.parse(speaking)
            _ = try value.audio.validate(in: player.library)
            let saved = try value.cleaned()
            try saved.validate()
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the excerpt"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
