import SwiftUI
import AudioPlayerCore

public typealias PodcastOpinionSurveyModel = AudioProjectModel<PodcastOpinionSurveyProject>

fileprivate struct SurveyQuestionDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let question: SurveyQuestion
}

fileprivate struct SurveyResponseDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let question: SurveyQuestion
    let participant: SurveyParticipant
    let phase: SurveyPhase
    let response: SurveyResponse?
}

fileprivate struct SurveyDeletion: Identifiable {
    enum Kind {
        case question
        case responses
        case participant
    }
    let id: UUID
    let projectID: UUID
    let kind: Kind
    let title: String
}

struct PodcastOpinionSurveyView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastOpinionSurveyModel
    let close: () -> Void

    @State private var questionDraft: SurveyQuestionDraft?
    @State private var responseDraft: SurveyResponseDraft?
    @State private var deletion: SurveyDeletion?
    @State private var participantName = ""
    @State private var search = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Opinion Survey",
            introduction: "Record what each participant thinks before and after hearing parts of an episode. Compare answers and revisit the sections where opinions changed or differed.",
            close: close,
            make: { try PodcastOpinionSurveyProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                Picker("Playback", selection: Binding<SurveyPlaybackMode>(
                    get: { project.mode },
                    set: { mode in _ = model.edit(project.id) { try $0.setMode(mode) } }
                )) {
                    ForEach(SurveyPlaybackMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            participants(project)
            Divider()
            HStack {
                Text("Survey Questions").font(.headline)
                Spacer()
                TextField("Search questions", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                Button("Add Question") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : 0
                    questionDraft = SurveyQuestionDraft(
                        projectID: project.id,
                        question: SurveyQuestion(prompt: "", start: start, end: min(project.audio.end, start + 10))
                    )
                }
                .disabled(project.closed)
            }
            let visible = project.orderedQuestions.filter {
                let query = AudioToolText.clean(search)
                return query.isEmpty || $0.prompt.localizedCaseInsensitiveContains(query)
            }
            if visible.isEmpty {
                Text(project.questions.isEmpty ? "Add a question about a section of the episode." : "No questions match your search.")
                    .foregroundColor(.secondary)
            }
            ForEach(visible) { question in
                questionView(question, project: project)
            }
            Divider()
            Group {
                if project.closed {
                    Text("Reopen the survey to import questions or responses.")
                        .font(.caption).foregroundColor(.secondary)
                }
                ListenerDocumentTransfer(
                    model: model, project: project, canExportText: !project.questions.isEmpty,
                    importData: { try $0.importDocument($1, replacing: $2) },
                    exportJSON: { try $0.documentData() },
                    exportCSV: { $0.csvData() }
                )
                HStack {
                    Spacer()
                    Button("Export Summary Report…") {
                        if let url = audioToolSavePanel(name: project.name, extension: "md") {
                            _ = model.export(project.id, to: url) { try $0.reportData() }
                        }
                    }
                    .disabled(project.questions.isEmpty)
            }
            }
        }
        .sheet(item: $questionDraft) { value in
            SurveyQuestionEditor(draft: value, model: model, close: { questionDraft = nil })
        }
        .sheet(item: $responseDraft) { value in
            SurveyResponseEditor(draft: value, model: model, close: { responseDraft = nil })
        }
        .confirmationDialog(deletion?.title ?? "Delete survey data?", isPresented: Binding<Bool>(
            get: { deletion != nil },
            set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { value in
            Button("Delete", role: .destructive) {
                _ = model.edit(value.projectID) { project in
                    switch value.kind {
                    case .question: try project.removeQuestion(value.id)
                    case .responses: try project.clearResponses(for: value.id)
                    case .participant: try project.removeParticipant(value.id)
                    }
                }
                deletion = nil
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        } message: { _ in
            Text("The associated responses will also be deleted.")
        }
    }

    private func participants(_ project: PodcastOpinionSurveyProject) -> some View {
        GroupBox("Participants") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Picker("Participant", selection: Binding<UUID?>(
                        get: { project.selectedParticipantID },
                        set: { value in
                            if let value {
                                _ = model.edit(project.id) { try $0.selectParticipant(value) }
                            }
                        }
                    )) {
                        if project.participants.isEmpty {
                            Text("No participants").tag(UUID?.none)
                        }
                        ForEach(project.participants) { participant in
                            Text(participant.name).tag(Optional(participant.id))
                        }
                    }
                    .frame(maxWidth: 300)
                    .disabled(project.participants.isEmpty)
                    Spacer()
                    Text(project.closed ? "Closed" : "Open for Responses")
                        .foregroundColor(project.closed ? .secondary : .green)
                    Button(project.closed ? "Reopen Survey" : "Close Survey") {
                        let close = !project.closed
                        _ = model.edit(project.id) { try $0.setClosed(close) }
                    }
                }
                HStack {
                    TextField("Participant name", text: $participantName)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addParticipant(project) }
                    Button("Add Participant") { addParticipant(project) }
                    if let participant = project.selectedParticipant {
                        Button("Rename Selected") {
                            let name = participantName
                            if model.edit(project.id, { try $0.renameParticipant(participant.id, to: name) }) {
                                participantName = ""
                            }
                        }
                        Button("Remove Selected…", role: .destructive) {
                            deletion = SurveyDeletion(id: participant.id, projectID: project.id,
                                                      kind: .participant, title: "Remove \(participant.name)?")
                        }
                    }
                }
                .disabled(project.closed)
                ProgressView(value: project.completionFraction) {
                    Text("\(project.responses.count) of \(project.questions.count * project.participants.count * 2) responses recorded")
                        .font(.caption)
                }
                if let participant = project.selectedParticipant {
                    Text("\(participant.name): \(project.completedResponses(for: participant.id)) of \(project.questions.count * 2) responses")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .padding(4)
        }
    }

    private func addParticipant(_ project: PodcastOpinionSurveyProject) {
        guard !project.closed else {
            model.report(AudioToolError.invalid("Reopen the survey before adding participants"))
            return
        }
        let name = participantName
        if model.edit(project.id, { try $0.addParticipant(name) }) {
            participantName = ""
        }
    }

    private func questionView(_ question: SurveyQuestion, project: PodcastOpinionSurveyProject) -> some View {
        let result = project.result(for: question.id)
        let participant = project.selectedParticipant
        return GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Text(question.prompt).bold()
                    Spacer()
                    Text("\(AudioToolText.format(question.start)) to \(AudioToolText.format(question.end))")
                        .font(.caption).monospacedDigit()
                }
                ForEach(question.options) { option in
                    HStack {
                        Text(option.title).frame(maxWidth: .infinity, alignment: .leading)
                        Text("Before: \(result.beforeCounts[option.id] ?? 0)")
                            .frame(width: 85, alignment: .trailing)
                        Text("After: \(result.afterCounts[option.id] ?? 0)")
                            .frame(width: 80, alignment: .trailing)
                        ProgressView(value: result.fraction(option.id, phase: .after))
                            .frame(width: 120)
                    }
                    .font(.callout).monospacedDigit()
                }
                HStack {
                    Text("Changed opinions: \(result.changed) of \(result.paired)")
                    if result.isDisagreement {
                        Label("Participants disagree", systemImage: "person.2")
                    }
                    Spacer()
                }
                .font(.caption).foregroundColor(.secondary)

                if let participant {
                    ForEach(SurveyPhase.allCases) { phase in
                        responseRow(question, participant: participant, phase: phase, project: project)
                    }
                } else {
                    Text("Add a participant to record responses.").font(.caption).foregroundColor(.secondary)
                }

                HStack {
                    Button("Listen") {
                        if model.edit(project.id, undo: false, { try $0.selectQuestion(question.id) }) {
                            _ = model.play(project.id)
                        }
                    }
                    Spacer()
                    Button("Edit…") {
                        questionDraft = SurveyQuestionDraft(projectID: project.id, question: question)
                    }
                    .disabled(project.closed)
                    Menu("More") {
                        Button("Clear Responses…", role: .destructive) {
                            deletion = SurveyDeletion(id: question.id, projectID: project.id,
                                                      kind: .responses, title: "Clear all responses to this question?")
                        }
                        .disabled(!project.responses.contains { $0.questionID == question.id })
                        Button("Delete Question…", role: .destructive) {
                            deletion = SurveyDeletion(id: question.id, projectID: project.id,
                                                      kind: .question, title: "Delete this question?")
                        }
                    }
                    .fixedSize()
                    .disabled(project.closed)
                }
            }
            .padding(4)
        }
    }

    private func responseRow(_ question: SurveyQuestion, participant: SurveyParticipant,
                             phase: SurveyPhase, project: PodcastOpinionSurveyProject) -> some View {
        let response = project.response(question: question.id, participant: participant.id, phase: phase)
        let before = project.response(question: question.id, participant: participant.id, phase: .before)
        let answer = response.flatMap { value in question.options.first(where: { $0.id == value.optionID })?.title }
        return HStack(alignment: .top) {
            Text(phase.title).frame(width: 115, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(answer ?? "No response").foregroundColor(answer == nil ? .secondary : .primary)
                if let response, !response.comment.isEmpty {
                    Text(response.comment).font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            Button(response == nil ? "Answer…" : "Change…") {
                responseDraft = SurveyResponseDraft(projectID: project.id, question: question,
                                                    participant: participant, phase: phase, response: response)
            }
            .disabled(project.closed || (phase == .after && before == nil))
            if response != nil {
                Button("Remove") {
                    _ = model.edit(project.id) {
                        try $0.removeResponse(question: question.id, participant: participant.id, phase: phase)
                    }
                }
                .disabled(project.closed)
                .help(phase == .before ? "Remove both responses from this participant" : "Remove this response")
            }
        }
    }
}

private struct SurveyQuestionEditor: View {
    let draft: SurveyQuestionDraft
    @ObservedObject var model: PodcastOpinionSurveyModel
    let close: () -> Void

    @State private var question: SurveyQuestion
    @State private var start: String
    @State private var end: String
    @State private var error: String?

    init(draft: SurveyQuestionDraft, model: PodcastOpinionSurveyModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _question = State(initialValue: draft.question)
        _start = State(initialValue: String(draft.question.start))
        _end = State(initialValue: String(draft.question.end))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Survey Question").font(.title2).bold()
            TextField("Question", text: $question.prompt).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Start", text: $start).textFieldStyle(.roundedBorder)
                Text("to")
                TextField("End", text: $end).textFieldStyle(.roundedBorder)
            }
            Text("Enter seconds, minutes:seconds, or hours:minutes:seconds.")
                .font(.caption).foregroundColor(.secondary)
            Text("Answer Options").bold()
            ForEach($question.options) { $option in
                HStack {
                    TextField("Option", text: $option.title).textFieldStyle(.roundedBorder)
                    Button {
                        let id = option.id
                        question.options.removeAll { $0.id == id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove option")
                    .disabled(question.options.count <= 2)
                }
            }
            Button("Add Option") { question.options.append(SurveyOption(title: "")) }
                .disabled(question.options.count >= 8)
            if model.project(draft.projectID)?.responses.contains(where: { $0.questionID == question.id }) == true {
                Text("This question already has responses. Clear its responses before changing it.")
                    .font(.caption).foregroundColor(.orange)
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
            var value = question
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save this question"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct SurveyResponseEditor: View {
    let draft: SurveyResponseDraft
    @ObservedObject var model: PodcastOpinionSurveyModel
    let close: () -> Void

    @State private var optionID: UUID?
    @State private var comment: String
    @State private var error: String?

    init(draft: SurveyResponseDraft, model: PodcastOpinionSurveyModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _optionID = State(initialValue: draft.response?.optionID)
        _comment = State(initialValue: draft.response?.comment ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(draft.participant.name): \(draft.phase.title)").font(.title2).bold()
            Text(draft.question.prompt)
            Picker("Answer", selection: $optionID) {
                Text("Choose an answer").tag(UUID?.none)
                ForEach(draft.question.options) { option in
                    Text(option.title).tag(Optional(option.id))
                }
            }
            .pickerStyle(.radioGroup)
            Text("Comment")
            TextEditor(text: $comment)
                .frame(height: 120)
                .border(Color.secondary.opacity(0.3))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(optionID == nil)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    private func save() {
        guard let optionID else {
            error = "Choose an answer"
            return
        }
        let text = comment
        if model.edit(draft.projectID, {
            try $0.answer(question: draft.question.id, participant: draft.participant.id,
                          phase: draft.phase, option: optionID, comment: text)
        }) {
            close()
        } else {
            error = model.errorText ?? "Could not save this response"
        }
    }
}
