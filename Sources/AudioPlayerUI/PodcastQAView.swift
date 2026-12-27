import SwiftUI
import AudioPlayerCore

public struct PodcastQAView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var qa: PodcastQAModel
    @ObservedObject private var speakerMap: SpeakerMapModel
    private let onClose: () -> Void

    private enum Section: String, CaseIterable, Identifiable {
        case notebook = "Notebook"
        case suggestions = "Detected Questions"
        var id: String { rawValue }
    }

    @State private var section: Section = .notebook
    @State private var showsManual = false
    @State private var manualEpisode: UUID?
    @State private var manualQuestion: UUID?

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.qa = model.podcastQA
        self.speakerMap = model.speakerMap
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            SpeakerToolMessages(storage: qa.storage, speakerMap: speakerMap) {
                _ = qa.recover()
            }
            Divider()
            if qa.draft != nil {
                editor
            } else {
                filters
                HStack {
                    Picker("View", selection: $section) {
                        ForEach(Section.allCases) { value in
                            Text(value.rawValue).tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 320)
                    Spacer()
                    if section == .notebook {
                        Button("Play Visible Questions") { _ = qa.play(qa.entries) }
                            .disabled(qa.entries.isEmpty)
                    } else {
                        if !qa.storage.saved.dismissed.isEmpty {
                            Button("Restore Hidden") { _ = qa.restoreSuggestions() }
                                .disabled(!qa.canEdit)
                        }
                        Button("Save All Visible") { _ = qa.saveAllSuggestions() }
                            .disabled(qa.suggestions.isEmpty || !qa.canEdit)
                    }
                }
                list
            }
            Divider()
            if qa.awaitingAnswer {
                HStack {
                    Label("Think about the answer, then continue listening", systemImage: "pause.circle")
                    Spacer()
                    Button("Play Answer") { qa.continueToAnswer() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            SpeakerSequenceControls(playback: qa.playback, tracks: qa.tracks)
            if let status = qa.storage.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(18)
        .frame(minWidth: 860, idealWidth: 1000, minHeight: 620, idealHeight: 720)
        .onAppear { qa.open(player: model) }
        .onDisappear { qa.close() }
        .interactiveDismissDisabled(qa.draft != nil)
        .sheet(isPresented: $showsManual) { manualPicker }
    }

    private var header: some View {
        HStack {
            Label("Podcast Questions and Answers", systemImage: "questionmark.bubble").font(.title2.bold())
            Spacer()
            Button("Add Question…") {
                manualEpisode = model.currentTrack?.id ?? qa.tracks.first?.id
                manualQuestion = nil
                showsManual = true
            }
            .disabled(!qa.canEdit || qa.sourceFailed || speakerMap.saved.turns.isEmpty)
            Button("Undo") { _ = qa.undo() }
                .disabled(!qa.canEdit || qa.storage.undoStack.isEmpty)
            Button("Export Markdown…") {
                if let url = SpeakerToolExportPanel.choose(name: "Podcast Questions and Answers") {
                    _ = qa.export(to: url)
                }
            }
            .disabled(qa.entries.isEmpty || qa.storage.loadFailed || qa.draft != nil)
            Button("Done") {
                qa.close()
                onClose()
            }
            .keyboardShortcut(.cancelAction)
            .disabled(qa.draft != nil)
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search questions, answers, notes, or episodes", text: $qa.filter.text)
                    .textFieldStyle(.roundedBorder)
                TextField("Speaker", text: $qa.filter.speaker)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                Button("Reset") { qa.filter = PodcastQAFilter() }
            }
            HStack {
                Picker("Episode", selection: $qa.filter.episodeID) {
                    Text("All episodes").tag(UUID?.none)
                    ForEach(qa.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                    if let id = qa.filter.episodeID, !qa.tracks.contains(where: { $0.id == id }) {
                        Text("Missing episode").tag(Optional(id))
                    }
                }
                Picker("Status", selection: $qa.filter.status) {
                    Text("All statuses").tag(PodcastQAStatus?.none)
                    ForEach(PodcastQAStatus.allCases) { status in
                        Text(status.title).tag(Optional(status))
                    }
                }
                Picker("Tag", selection: $qa.filter.tag) {
                    Text("All tags").tag("")
                    ForEach(qa.storage.saved.allTags, id: \.self) { tag in
                        Text(tag).tag(tag)
                    }
                    if !qa.filter.tag.isEmpty && !qa.storage.saved.allTags.contains(qa.filter.tag) {
                        Text(qa.filter.tag).tag(qa.filter.tag)
                    }
                }
            }
            HStack {
                Toggle("Pinned only", isOn: $qa.filter.pinnedOnly)
                Spacer()
                Toggle("Pause between question and answer", isOn: Binding(
                    get: { qa.storage.saved.pauseBetweenQuestionAndAnswer },
                    set: { _ = qa.setPauseBetween($0) }
                ))
                .disabled(!qa.canEdit)
            }
        }
    }

    private var list: some View {
        let values = section == .notebook ? qa.entries : qa.suggestions
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if values.isEmpty {
                    Text(section == .notebook
                         ? "No saved questions match. Save a detected question or add one from Speaker Map."
                         : "No new questions match. Detected questions use question marks in Speaker Map transcripts.")
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 140)
                }
                ForEach(values) { entry in
                    card(entry, suggested: section == .suggestions)
                }
            }
        }
    }

    private func card(_ entry: PodcastQAEntry, suggested: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top) {
                if entry.pinned {
                    Image(systemName: "pin.fill").foregroundColor(.accentColor)
                }
                Text(entry.questionText).font(.headline).textSelection(.enabled)
                Spacer()
                Text(entry.status.title).font(.caption).foregroundColor(.secondary)
            }
            Text("\(entry.question.speaker) · \(qa.title(for: entry.question.trackID)) · \(SpeakerMapTime.format(entry.question.start))")
                .font(.caption).foregroundColor(.secondary)
            ForEach(entry.answers) { answer in
                HStack(alignment: .top) {
                    Text(answer.speaker + ":").bold()
                    Text(answer.text.isEmpty ? "(No transcript)" : answer.text)
                        .textSelection(.enabled)
                }
            }
            if entry.answers.isEmpty {
                Text("No answer turn is linked").font(.caption).foregroundColor(.secondary)
            }
            if !entry.note.isEmpty {
                Text("Note: " + entry.note).font(.callout).textSelection(.enabled)
            }
            if !entry.tags.isEmpty {
                Text(entry.tags.map { "#" + $0 }.joined(separator: " "))
                    .font(.caption).foregroundColor(.accentColor)
            }
            if !suggested && !qa.sourceFailed && entry.sourceChanged(in: qa.map) {
                HStack {
                    Text("Speaker Map changed since this question was saved. This copy preserves the original.")
                        .font(.caption).foregroundColor(.orange)
                    Spacer()
                    Button("Update from Speaker Map") { _ = qa.refresh(entry.id) }
                        .disabled(!qa.canEdit)
                }
            }
            HStack {
                Button("Play Exchange") { _ = qa.play([entry]) }
                Button("Play Answers") { _ = qa.play([entry], answersOnly: true) }
                    .disabled(entry.answers.isEmpty)
                Spacer()
                if suggested {
                    Button("Hide") { _ = qa.dismissSuggestion(entry) }
                        .disabled(!qa.canEdit)
                    Button("Save to Notebook") { _ = qa.saveSuggestion(entry) }
                        .disabled(!qa.canEdit)
                } else {
                    Menu("Status") {
                        ForEach(PodcastQAStatus.allCases) { status in
                            Button(status.title) { _ = qa.update(entry.id, status: status) }
                        }
                    }
                    .fixedSize()
                    .disabled(!qa.canEdit)
                    Button(entry.pinned ? "Unpin" : "Pin") { _ = qa.togglePin(entry.id) }
                        .disabled(!qa.canEdit)
                    Button("Edit") { _ = qa.edit(entry.id) }
                        .disabled(!qa.canEdit)
                    Button("Delete", role: .destructive) { _ = qa.delete(entry.id) }
                        .disabled(!qa.canEdit)
                }
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }

    private var manualPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Question from Speaker Map").font(.headline)
            Picker("Episode", selection: $manualEpisode) {
                Text("Choose an episode").tag(UUID?.none)
                ForEach(qa.tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            .onChange(of: manualEpisode) { _ in manualQuestion = nil }
            let turns = qa.episodeTurns(manualEpisode)
            if turns.isEmpty {
                Text("This episode has no speaker turns. Add turns in Speaker Map first.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                List(turns) { turn in
                    Button {
                        manualQuestion = turn.id
                    } label: {
                        HStack(alignment: .top) {
                            Image(systemName: manualQuestion == turn.id ? "checkmark.circle.fill" : "circle")
                            Text(SpeakerMapTime.format(turn.start)).monospacedDigit()
                            VStack(alignment: .leading) {
                                Text(turn.speaker).bold()
                                Text(turn.text.isEmpty ? "(No transcript)" : turn.text).lineLimit(3)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .frame(minHeight: 240)
            }
            HStack {
                Spacer()
                Button("Cancel") { showsManual = false }
                Button("Continue") {
                    if let id = manualQuestion, qa.beginManual(questionID: id) {
                        showsManual = false
                    }
                }
                .disabled(manualQuestion == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 480)
    }

    private func draftBinding<T>(_ keyPath: WritableKeyPath<PodcastQAEntry, T>, default fallback: T) -> Binding<T> {
        Binding(
            get: { qa.draft?.entry[keyPath: keyPath] ?? fallback },
            set: { qa.draft?.entry[keyPath: keyPath] = $0 }
        )
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let draft = qa.draft {
                Text("Edit Question").font(.title3.bold())
                Text("\(draft.entry.question.speaker) · \(qa.title(for: draft.entry.question.trackID))")
                    .foregroundColor(.secondary)
                Text("Question")
                TextEditor(text: draftBinding(\.questionText, default: ""))
                    .frame(height: 70)
                    .border(Color.secondary.opacity(0.3))
                Text("Answer turns")
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(draft.entry.answers.filter { answer in
                            !qa.map.turns.contains(where: { $0.id == answer.id && $0.trackID == draft.entry.question.trackID && $0.start >= draft.entry.question.end })
                        }) { answer in
                            HStack {
                                Text("No longer available in this position: \(answer.speaker) \(answer.text)")
                                    .foregroundColor(.orange)
                                Spacer()
                                Button("Remove") { qa.toggleDraftAnswer(answer) }
                            }
                        }
                        ForEach(qa.episodeTurns(draft.entry.question.trackID).filter {
                            $0.start >= draft.entry.question.end
                        }) { turn in
                            Toggle(isOn: Binding(
                                get: { qa.draft?.entry.answers.contains(where: { $0.id == turn.id }) ?? false },
                                set: { _ in qa.toggleDraftAnswer(turn) }
                            )) {
                                Text("\(SpeakerMapTime.format(turn.start)) \(turn.speaker): \(turn.text)")
                                    .lineLimit(3)
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 120, maxHeight: .infinity)
                HStack {
                    Picker("Status", selection: draftBinding(\.status, default: .unanswered)) {
                        ForEach(PodcastQAStatus.allCases) { status in
                            Text(status.title).tag(status)
                        }
                    }
                    TextField("Tags separated by commas", text: Binding(
                        get: { qa.draft?.tagsText ?? "" },
                        set: { qa.draft?.tagsText = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    Toggle("Pinned", isOn: draftBinding(\.pinned, default: false))
                }
                Text("Notes")
                TextEditor(text: draftBinding(\.note, default: ""))
                    .frame(height: 80)
                    .border(Color.secondary.opacity(0.3))
                HStack {
                    Spacer()
                    Button("Cancel") { qa.cancelDraft() }
                    Button("Save Question") { _ = qa.saveDraft() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(qa.storage.loadFailed)
                }
            }
        }
    }
}
