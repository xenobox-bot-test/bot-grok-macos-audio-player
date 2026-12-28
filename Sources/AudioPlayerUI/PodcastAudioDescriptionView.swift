import SwiftUI
import AudioPlayerCore

public typealias PodcastAudioDescriptionModel = AudioProjectModel<PodcastAudioDescriptionProject>

private struct DescriptionCueDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let cue: PodcastDescriptionCue
}

struct PodcastAudioDescriptionView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastAudioDescriptionModel
    let close: () -> Void

    @State private var cueDraft: DescriptionCueDraft?
    @State private var recordingDraft: DescriptionCueDraft?
    @State private var deletionDraft: DescriptionCueDraft?
    @State private var searchText = ""
    @State private var dialogueTitle = ""
    @State private var dialogueStart = ""
    @State private var dialogueEnd = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Audio Descriptions",
            introduction: "Describe visual content for listeners who cannot see it, fit narration into pauses, and track approved and recorded descriptions.",
            close: close,
            make: { try PodcastAudioDescriptionProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                summary(project)
                Picker("Show and play", selection: Binding<AudioDescriptionFilter>(
                    get: { project.filter },
                    set: { value in _ = model.edit(project.id) { try $0.setFilter(value) } }
                )) {
                    ForEach(AudioDescriptionFilter.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
                if project.playbackSegments.isEmpty {
                    Label("No audio descriptions are available with this filter", systemImage: "exclamationmark.circle")
                        .foregroundColor(.orange)
                }
            }
            Divider()
            dialogueSection(project)
            Divider()
            cueList(project)
            Divider()
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: !project.visibleCues.isEmpty,
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $cueDraft) { value in
            DescriptionCueEditor(draft: value, model: model, close: { cueDraft = nil })
        }
        .sheet(item: $recordingDraft) { value in
            DescriptionRecordingEditor(draft: value, model: model, close: { recordingDraft = nil })
        }
        .confirmationDialog("Delete this audio description?", isPresented: Binding<Bool>(
            get: { deletionDraft != nil },
            set: { if !$0 { deletionDraft = nil } }
        ), presenting: deletionDraft) { value in
            Button("Delete Description", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.cue.id) }
                deletionDraft = nil
            }
            Button("Cancel", role: .cancel) { deletionDraft = nil }
        }
    }

    private func summary(_ project: PodcastAudioDescriptionProject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(project.cues.filter { $0.status == .recorded }.count) of \(project.cues.count) descriptions recorded")
                Spacer()
                Stepper("\(project.wordsPerMinute) words per minute", value: Binding<Int>(
                    get: { project.wordsPerMinute },
                    set: { value in _ = model.edit(project.id) { try $0.setSpeed(value) } }
                ), in: 60...300, step: 10)
            }
            if project.isReadyForRelease {
                Label("All descriptions are recorded and ready for release", systemImage: "checkmark.circle")
                    .foregroundColor(.green)
            } else {
                Text("\(project.unfinishedEssentialCount) essential descriptions still need recording")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func dialogueSection(_ project: PodcastAudioDescriptionProject) -> some View {
        DisclosureGroup("Protected Dialogue and Available Pauses") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Dialogue title", text: $dialogueTitle)
                    TextField("Start", text: $dialogueStart).frame(width: 80)
                    TextField("End", text: $dialogueEnd).frame(width: 80)
                    Button("Protect Dialogue") {
                        do {
                            let speech = AudioDescriptionDialogue(
                                title: dialogueTitle,
                                start: try AudioToolText.parse(dialogueStart),
                                end: try AudioToolText.parse(dialogueEnd)
                            )
                            if model.edit(project.id, { try $0.addDialogue(speech) }) {
                                dialogueTitle = ""
                                dialogueStart = ""
                                dialogueEnd = ""
                            }
                        } catch {
                            model.report(error)
                        }
                    }
                    .disabled(project.dialogue.count >= 300)
                }
                .textFieldStyle(.roundedBorder)
                ForEach(project.dialogue) { speech in
                    HStack {
                        Text(speech.title)
                        Spacer()
                        Text("\(AudioToolText.format(speech.start)) to \(AudioToolText.format(speech.end))")
                            .monospacedDigit()
                        Button("Remove") {
                            _ = model.edit(project.id) { try $0.removeDialogue(speech.id) }
                        }
                    }
                    .font(.caption)
                }
                Text("Available Pauses").font(.headline)
                if project.availablePauses.isEmpty {
                    Text("No pauses are available.").foregroundColor(.secondary)
                }
                ForEach(Array(project.availablePauses.enumerated()), id: \.offset) { item in
                    HStack {
                        Text("\(AudioToolText.format(item.element.start)) to \(AudioToolText.format(item.element.end))")
                            .monospacedDigit()
                        Spacer()
                        Button("Describe This Pause") {
                            cueDraft = DescriptionCueDraft(
                                projectID: project.id,
                                cue: PodcastDescriptionCue(start: item.element.start,
                                                           end: min(item.element.end, item.element.start + 5))
                            )
                        }
                        .disabled(project.cues.count >= 300)
                    }
                    .font(.caption)
                }
            }
            .padding(.top, 6)
        }
    }

    private func cueList(_ project: PodcastAudioDescriptionProject) -> some View {
        let query = AudioToolText.clean(searchText)
        let visible = project.visibleCues.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
            $0.narration.localizedCaseInsensitiveContains(query) ||
            $0.narrator.localizedCaseInsensitiveContains(query) ||
            $0.category.title.localizedCaseInsensitiveContains(query)
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Audio Descriptions").font(.headline)
                TextField("Search descriptions", text: $searchText).textFieldStyle(.roundedBorder)
                Button("Approve Fitting Drafts") {
                    _ = model.edit(project.id) { try $0.approveAllFitting() }
                }
                .disabled(!project.cues.contains { $0.status == .draft })
                Button("Add Description") {
                    let start = project.position <= project.audio.end - 0.1 ? project.position : project.audio.start
                    cueDraft = DescriptionCueDraft(
                        projectID: project.id,
                        cue: PodcastDescriptionCue(start: start, end: min(project.audio.end, start + 5))
                    )
                }
                .disabled(project.cues.count >= 300)
            }
            if visible.isEmpty {
                Text("No audio descriptions to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { cue in
                row(cue, project: project)
            }
        }
    }

    private func row(_ cue: PodcastDescriptionCue, project: PodcastAudioDescriptionProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(cue.title).font(.headline)
                if cue.essential {
                    Text("Essential").font(.caption).foregroundColor(.orange)
                }
                Spacer()
                Text("\(AudioToolText.format(cue.start)) to \(AudioToolText.format(cue.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(cue.category.title), \(cue.status.title), estimated narration \(AudioToolText.format(cue.estimatedDuration(wordsPerMinute: project.wordsPerMinute)))")
                .font(.caption).foregroundColor(.secondary)
            Text(cue.narration).textSelection(.enabled)
            if !cue.narrator.isEmpty {
                Text("Narrator: \(cue.narrator)").font(.caption)
            }
            ForEach(Array(project.issues(for: cue).enumerated()), id: \.offset) { item in
                Label(item.element, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundColor(.orange)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(cue.id) }) {
                        _ = model.play(project.id)
                    }
                }
                Button("Edit…") {
                    cueDraft = DescriptionCueDraft(projectID: project.id, cue: cue)
                }
                if cue.status == .draft {
                    Button("Fit into Pause") {
                        _ = model.edit(project.id) { try $0.fitIntoPause(cue.id) }
                    }
                    Button("Approve") {
                        _ = model.edit(project.id) { try $0.approve(cue.id) }
                    }
                } else {
                    if cue.status == .approved {
                        Button("Mark Recorded…") {
                            recordingDraft = DescriptionCueDraft(projectID: project.id, cue: cue)
                        }
                    }
                    Button("Return to Draft") {
                        _ = model.edit(project.id) { try $0.returnToDraft(cue.id) }
                    }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    deletionDraft = DescriptionCueDraft(projectID: project.id, cue: cue)
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct DescriptionCueEditor: View {
    let draft: DescriptionCueDraft
    @ObservedObject var model: PodcastAudioDescriptionModel
    let close: () -> Void
    @State private var cueValue: PodcastDescriptionCue
    @State private var startText: String
    @State private var endText: String
    @State private var failureText: String?

    init(draft: DescriptionCueDraft, model: PodcastAudioDescriptionModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _cueValue = State(initialValue: draft.cue)
        _startText = State(initialValue: String(draft.cue.start))
        _endText = State(initialValue: String(draft.cue.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Audio Description").font(.title2).bold()
            TextField("Title", text: $cueValue.title)
            Text("Narration").font(.caption)
            TextEditor(text: $cueValue.narration).frame(height: 130)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            HStack {
                TextField("Start", text: $startText)
                Text("to")
                TextField("End", text: $endText)
            }
            Picker("Category", selection: $cueValue.category) {
                ForEach(AudioDescriptionCategory.allCases) { category in
                    Text(category.title).tag(category)
                }
            }
            Toggle("Essential for understanding the episode", isOn: $cueValue.essential)
            if cueValue.status != .draft {
                Text("Changing the content or timing returns this description to draft.")
                    .font(.caption).foregroundColor(.secondary)
            }
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { saveCue() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 560)
    }

    private func saveCue() {
        do {
            var value = cueValue
            value.start = try AudioToolText.parse(startText)
            value.end = try AudioToolText.parse(endText)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                failureText = model.errorText ?? "Could not save the audio description"
            }
        } catch {
            failureText = error.localizedDescription
        }
    }
}

private struct DescriptionRecordingEditor: View {
    let draft: DescriptionCueDraft
    @ObservedObject var model: PodcastAudioDescriptionModel
    let close: () -> Void
    @State private var narratorName = ""
    @State private var failureText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recorded Description").font(.title2).bold()
            Text(draft.cue.title)
            TextField("Narrator", text: $narratorName).textFieldStyle(.roundedBorder)
            if let failureText { Text(failureText).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let narrator = narratorName
                    if model.edit(draft.projectID, { try $0.markRecorded(draft.cue.id, narrator: narrator) }) {
                        close()
                    } else {
                        failureText = model.errorText ?? "Could not save the recording status"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
