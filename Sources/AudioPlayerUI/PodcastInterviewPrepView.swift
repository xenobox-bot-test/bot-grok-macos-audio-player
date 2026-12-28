import SwiftUI
import AudioPlayerCore

public typealias PodcastInterviewPrepModel = AudioProjectModel<PodcastInterviewPrepProject>

private struct InterviewDraft: Identifiable {
    let id = UUID()
    let projectID: UUID
    let question: InterviewQuestion
}

private struct InterviewDeletion: Identifiable {
    let id = UUID()
    let projectID: UUID
    let question: InterviewQuestion
}

struct PodcastInterviewPrepView: View {
    @ObservedObject var player: PlayerViewModel
    @ObservedObject var model: PodcastInterviewPrepModel
    let close: () -> Void

    @State private var draft: InterviewDraft?
    @State private var answerDraft: InterviewDraft?
    @State private var deletion: InterviewDeletion?
    @State private var search = ""

    var body: some View {
        ListenerToolShell(
            player: player, model: model, title: "Podcast Interview Preparation",
            introduction: "Prepare questions for a guest, fit them to the interview time, record answers, and add follow-ups. Off-record questions are excluded from playback and CSV exports.",
            close: close,
            make: { try PodcastInterviewPrepProject(name: $0, track: $1) }
        ) { project in
            Group {
                Text(project.audio.sourceTitle).font(.headline)
                InterviewGuestSummary(project: project, model: model)
                controls(project)
                AudioProjectTransport(model: model, project: project)
                ListenerEpisodeControls(
                    player: player, model: model, project: project,
                    duration: project.audio.end, position: project.position,
                    replace: { try $0.replaceAudio(with: $1, removeOutOfRange: $2) }
                )
            }
            Divider()
            list(project)
            Divider()
            Text("JSON exports are full backups and include off-record questions. CSV exports leave them out.")
                .font(.caption).foregroundColor(.secondary)
            ListenerDocumentTransfer(
                model: model, project: project,
                canExportText: project.visibleQuestions.contains(where: { !$0.offRecord }),
                importData: { try $0.importDocument($1, replacing: $2) },
                exportJSON: { try $0.documentData() },
                exportCSV: { $0.csvData() }
            )
        }
        .sheet(item: $draft) { value in
            InterviewQuestionEditor(draft: value, model: model, close: { draft = nil })
        }
        .sheet(item: $answerDraft) { value in
            InterviewAnswerEditor(draft: value, model: model, close: { answerDraft = nil })
        }
        .confirmationDialog("Delete this question and all of its follow-ups?", isPresented: Binding<Bool>(
            get: { deletion != nil },
            set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { value in
            Button("Delete Question", role: .destructive) {
                _ = model.edit(value.projectID) { try $0.remove(value.question.id) }
                deletion = nil
            }
            Button("Cancel", role: .cancel) { deletion = nil }
        }
    }

    private func controls(_ project: PodcastInterviewPrepProject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Show and play", selection: Binding<InterviewMode>(
                get: { project.mode },
                set: { mode in
                    _ = model.edit(project.id) {
                        let topic = $0.topicFilter.isEmpty ? ($0.topics.first ?? "") : $0.topicFilter
                        try $0.configure(mode: mode, topic: topic)
                    }
                }
            )) {
                ForEach(InterviewMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .disabled(project.questions.isEmpty)

            if project.mode == .topic {
                Picker("Topic", selection: Binding<String>(
                    get: {
                        project.topics.first(where: {
                            $0.lowercased() == project.topicFilter.lowercased()
                        }) ?? ""
                    },
                    set: { topic in
                        _ = model.edit(project.id) { try $0.configure(mode: .topic, topic: topic) }
                    }
                )) {
                    ForEach(project.topics, id: \.self) { topic in
                        Text(topic).tag(topic)
                    }
                }
            }

            if let next = project.suggestedQuestions.first {
                HStack {
                    Text("Suggested next: \(next.offRecord ? "Off-record question" : next.text)")
                        .font(.headline)
                    Spacer()
                    Button("Record Answer…") {
                        answerDraft = InterviewDraft(projectID: project.id, question: next)
                    }
                }
            }
            if !project.questions.isEmpty {
                DisclosureGroup("Plan for \(project.timeBudget) Minutes") {
                    let plan = project.fittingPlan
                    if plan.isEmpty {
                        Text("No unresolved questions fit the time budget.")
                            .foregroundColor(.secondary)
                    }
                    ForEach(plan) { question in
                        HStack {
                            Text(question.offRecord ? "Off-record question" : question.text)
                            Spacer()
                            Text("\(question.estimatedMinutes) min").foregroundColor(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
            if project.playbackSegments.isEmpty {
                Label("No interview questions are available with these filters", systemImage: "exclamationmark.circle")
                    .foregroundColor(.orange)
            }
        }
    }

    private func list(_ project: PodcastInterviewPrepProject) -> some View {
        let query = AudioToolText.clean(search)
        let visible = project.visibleQuestions.filter {
            query.isEmpty || (!$0.offRecord && (
                $0.text.localizedCaseInsensitiveContains(query) ||
                $0.topic.localizedCaseInsensitiveContains(query) ||
                $0.answer.localizedCaseInsensitiveContains(query) ||
                $0.notes.localizedCaseInsensitiveContains(query)
            ))
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Interview Questions").font(.headline)
                TextField("Search questions or answers", text: $search)
                    .textFieldStyle(.roundedBorder)
                Button("Add Question") {
                    let start = project.position < project.audio.end - 0.1 ? project.position : project.audio.start
                    let topic = project.mode == .topic ? project.topicFilter : "General"
                    draft = InterviewDraft(
                        projectID: project.id,
                        question: InterviewQuestion(start: start, end: min(project.audio.end, start + 5),
                                                    topic: topic)
                    )
                }
                .disabled(project.questions.count >= 300)
            }
            if visible.isEmpty {
                Text("No interview questions to show.").foregroundColor(.secondary)
            }
            ForEach(visible) { question in
                row(question, project: project)
            }
        }
    }

    private func row(_ question: InterviewQuestion, project: PodcastInterviewPrepProject) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                if question.offRecord {
                    Image(systemName: "lock.fill").foregroundColor(.secondary)
                }
                Text(question.text).font(.headline)
                Spacer()
                Text("\(AudioToolText.format(question.start)) to \(AudioToolText.format(question.end))")
                    .font(.caption).monospacedDigit()
            }
            Text("\(question.topic), \(question.priority.title), \(question.status.title), \(question.estimatedMinutes) min")
                .font(.caption).foregroundColor(.secondary)
            if let parent = project.question(question.parentID) {
                Text("Follow-up to: \(parent.text)").font(.caption)
            }
            if !project.followUps(of: question.id).isEmpty {
                Text(project.followUps(of: question.id).count == 1 ? "1 follow-up" : "\(project.followUps(of: question.id).count) follow-ups").font(.caption)
            }
            if !question.answer.isEmpty {
                Text(question.answer).font(.callout)
            }
            if question.rating > 0 {
                Text("Answer rating: \(question.rating) of 5").font(.caption)
            }
            if !question.notes.isEmpty {
                Text(question.notes).font(.caption).foregroundColor(.secondary)
            }
            HStack {
                Button("Play") {
                    if model.edit(project.id, undo: false, { try $0.select(question.id) }) {
                        _ = model.play(project.id)
                    }
                }
                .disabled(project.playbackStart(for: question.id) == nil)
                Button("Edit…") {
                    draft = InterviewDraft(projectID: project.id, question: question)
                }
                Button(question.status == .planned ? "Record Answer…" : "Change Answer…") {
                    answerDraft = InterviewDraft(projectID: project.id, question: question)
                }
                Button("Add Follow-up") {
                    if let current = model.project(project.id),
                       let latest = current.question(question.id) {
                        let position = current.position
                        var start = position >= latest.start && position <= current.audio.end - 0.1
                            ? position : latest.end
                        if start > current.audio.end - 0.1 {
                            start = max(latest.start, current.audio.end - 0.1)
                        }
                        draft = InterviewDraft(
                            projectID: project.id,
                            question: InterviewQuestion(
                                start: start, end: min(current.audio.end, start + 5),
                                topic: latest.topic, parentID: latest.id, estimatedMinutes: 2
                            )
                        )
                    }
                }
                .disabled(question.status == .declined || project.questions.count >= 300)
                Button(question.offRecord ? "Put on Record" : "Mark Off Record") {
                    let enabled = !question.offRecord
                    _ = model.edit(project.id) { try $0.setOffRecord(question.id, enabled) }
                }
                Spacer()
                Button("Delete", role: .destructive) {
                    deletion = InterviewDeletion(projectID: project.id, question: question)
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

private struct InterviewGuestSummary: View {
    let project: PodcastInterviewPrepProject
    @ObservedObject var model: PodcastInterviewPrepModel
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(project.guest.isEmpty ? "Guest not set" : project.guest).font(.headline)
                Spacer()
                Button("Guest Settings…") { editing = true }
            }
            if !project.background.isEmpty {
                Text(project.background).font(.callout)
            }
            if !project.offLimits.isEmpty {
                Text("Off limits: " + project.offLimits.joined(separator: ", "))
                    .font(.caption).foregroundColor(.orange)
            }
            ProgressView(value: project.completion)
            Text("\(project.remainingMinutes) minutes of unresolved questions, time budget \(project.timeBudget) minutes")
                .font(.caption)
                .foregroundColor(project.remainingMinutes > project.timeBudget ? .orange : .secondary)
            if !project.topicSummaries.isEmpty {
                DisclosureGroup("Topics") {
                    ForEach(project.topicSummaries) { summary in
                        HStack {
                            Text(summary.topic)
                            Spacer()
                            Text("\(summary.answered) of \(summary.total) answered, \(summary.remainingMinutes) min remaining")
                                .foregroundColor(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
        }
        .sheet(isPresented: $editing) {
            InterviewGuestEditor(project: project, model: model, close: { editing = false })
        }
    }
}

private struct InterviewGuestEditor: View {
    let projectID: UUID
    @ObservedObject var model: PodcastInterviewPrepModel
    let close: () -> Void
    @State private var guest: String
    @State private var background: String
    @State private var offLimits: String
    @State private var budget: String
    @State private var error: String?

    init(project: PodcastInterviewPrepProject, model: PodcastInterviewPrepModel, close: @escaping () -> Void) {
        projectID = project.id
        self.model = model
        self.close = close
        _guest = State(initialValue: project.guest)
        _background = State(initialValue: project.background)
        _offLimits = State(initialValue: project.offLimits.joined(separator: "\n"))
        _budget = State(initialValue: String(project.timeBudget))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Guest Settings").font(.title2).bold()
            TextField("Guest name", text: $guest)
            Text("Background").font(.caption)
            TextEditor(text: $background).frame(height: 100)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            Text("Off-limits topics, one per line").font(.caption)
            TextEditor(text: $offLimits).frame(height: 70)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            TextField("Time budget in minutes", text: $budget)
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 500)
    }

    private func save() {
        guard let minutes = Int(AudioToolText.clean(budget)), (1...600).contains(minutes) else {
            error = "Enter a time budget between 1 and 600 minutes"
            return
        }
        let savedGuest = guest
        let savedBackground = background
        let savedTopics = offLimits.components(separatedBy: .newlines)
        if model.edit(projectID, {
            try $0.configureGuest(guest: savedGuest, background: savedBackground,
                                  offLimits: savedTopics, timeBudget: minutes)
        }) {
            close()
        } else {
            error = model.errorText ?? "Could not save the guest settings"
        }
    }
}

private struct InterviewQuestionEditor: View {
    let draft: InterviewDraft
    @ObservedObject var model: PodcastInterviewPrepModel
    let close: () -> Void

    @State private var question: InterviewQuestion
    @State private var start: String
    @State private var end: String
    @State private var minutes: String
    @State private var error: String?

    init(draft: InterviewDraft, model: PodcastInterviewPrepModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _question = State(initialValue: draft.question)
        _start = State(initialValue: String(draft.question.start))
        _end = State(initialValue: String(draft.question.end))
        _minutes = State(initialValue: String(draft.question.estimatedMinutes))
    }

    private var parents: [InterviewQuestion] {
        guard let project = model.project(draft.projectID) else { return [] }
        let excluded = project.descendants(of: question.id).union([question.id])
        return project.questions.filter { !excluded.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(question.parentID == nil ? "Interview Question" : "Follow-up Question")
                .font(.title2).bold()
            TextField("Question", text: $question.text, axis: .vertical)
                .lineLimit(2...4)
            HStack {
                TextField("Start", text: $start)
                Text("to")
                TextField("End", text: $end)
            }
            HStack {
                TextField("Topic", text: $question.topic)
                TextField("Estimated minutes", text: $minutes)
            }
            Picker("Priority", selection: $question.priority) {
                ForEach(InterviewPriority.allCases) { priority in
                    Text(priority.title).tag(priority)
                }
            }
            Picker("Follows", selection: $question.parentID) {
                Text("None").tag(UUID?.none)
                ForEach(parents) { parent in
                    Text(parent.text).tag(Optional(parent.id))
                }
            }
            Text("Notes").font(.caption)
            TextEditor(text: $question.notes).frame(height: 80)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(20)
        .frame(width: 560)
    }

    private func save() {
        do {
            var value = question
            value.start = try AudioToolText.parse(start)
            value.end = try AudioToolText.parse(end)
            guard let parsed = Int(AudioToolText.clean(minutes)), (1...120).contains(parsed) else {
                throw AudioToolError.invalid("Enter estimated minutes as a whole number between 1 and 120")
            }
            value.estimatedMinutes = parsed
            let saved = value
            if model.edit(draft.projectID, { try $0.save(saved) }) {
                close()
            } else {
                error = model.errorText ?? "Could not save the interview question"
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct InterviewAnswerEditor: View {
    let draft: InterviewDraft
    @ObservedObject var model: PodcastInterviewPrepModel
    let close: () -> Void

    @State private var status: InterviewQuestionStatus
    @State private var answer: String
    @State private var rating: Int
    @State private var error: String?

    init(draft: InterviewDraft, model: PodcastInterviewPrepModel, close: @escaping () -> Void) {
        self.draft = draft
        self.model = model
        self.close = close
        _status = State(initialValue: draft.question.status == .planned ? .answered : draft.question.status)
        _answer = State(initialValue: draft.question.answer)
        _rating = State(initialValue: draft.question.rating)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Record Answer").font(.title2).bold()
            Text(draft.question.text)
            Picker("Status", selection: $status) {
                ForEach(InterviewQuestionStatus.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            if status != .planned {
                TextEditor(text: $answer).frame(height: 140)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            }
            if status == .answered || status == .partial {
                Picker("Rating", selection: $rating) {
                    Text("Unrated").tag(0)
                    ForEach(1...5, id: \.self) { value in
                        Text(String(value)).tag(value)
                    }
                }
            }
            if let error { Text(error).foregroundColor(.red) }
            HStack {
                Spacer()
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func save() {
        let savedStatus = status
        let savedAnswer = status == .planned ? "" : answer
        let savedRating = status == .answered || status == .partial ? rating : 0
        if model.edit(draft.projectID, {
            try $0.recordAnswer(draft.question.id, status: savedStatus,
                                answer: savedAnswer, rating: savedRating)
        }) {
            close()
        } else {
            self.error = model.errorText ?? "Could not save the answer"
        }
    }
}
