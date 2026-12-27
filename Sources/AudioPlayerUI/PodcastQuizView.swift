import AppKit
import SwiftUI
import UniformTypeIdentifiers
import AudioPlayerCore

public struct PodcastQuizView: View {
    @ObservedObject private var model: PlayerViewModel
    @ObservedObject private var quizzes: PodcastQuizModel
    private let onClose: () -> Void

    @State private var newTitle = ""
    @State private var generationTrack: UUID?
    @State private var generationCount = 5
    @State private var search = ""
    @State private var renameTitle = ""
    @State private var showsRename = false
    @State private var confirmsDelete = false
    @State private var confirmsAbandon = false
    @State private var confirmsRecovery = false
    @State private var confirmsClearHistory = false
    @State private var draftTrack: UUID?
    @State private var draftTime = "0:00"

    public init(model: PlayerViewModel, onClose: @escaping () -> Void) {
        self.model = model
        self.quizzes = model.podcastQuizzes
        self.onClose = onClose
    }

    private var filteredQuizzes: [PodcastQuiz] {
        let query = PodcastGlossaryText.key(search)
        guard !query.isEmpty else { return quizzes.saved.quizzes }
        return quizzes.saved.quizzes.filter { quiz in
            PodcastGlossaryText.key(quiz.title).contains(query) ||
            quiz.questions.contains {
                PodcastGlossaryText.key($0.prompt).contains(query) ||
                PodcastGlossaryText.key($0.source.episodeTitle).contains(query)
            }
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = quizzes.errorText {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                    Spacer()
                    if quizzes.loadFailed {
                        Button("Retry") { quizzes.reload() }
                        Button("Recover") { confirmsRecovery = true }
                    } else {
                        Button("Dismiss") { quizzes.dismissError() }
                    }
                }
            }
            Divider()
            HStack(alignment: .top, spacing: 0) {
                sidebar.frame(width: 250)
                Divider()
                ScrollView {
                    detail
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
        }
        .padding(18)
        .frame(minWidth: 860, idealWidth: 980, minHeight: 600, idealHeight: 700)
        .onAppear {
            quizzes.open(player: model)
            if generationTrack == nil {
                generationTrack = model.currentTrack?.id ?? quizzes.tracks.first?.id
            }
            syncDraftSource()
        }
        .interactiveDismissDisabled(quizzes.draft != nil)
        .confirmationDialog("Delete this quiz and its results?", isPresented: $confirmsDelete) {
            Button("Delete Quiz", role: .destructive) { _ = quizzes.deleteSelected() }
        }
        .confirmationDialog("Abandon this quiz attempt?", isPresented: $confirmsAbandon) {
            Button("Abandon Attempt", role: .destructive) { _ = quizzes.abandon() }
        }
        .confirmationDialog("Clear all results for this quiz?", isPresented: $confirmsClearHistory) {
            Button("Clear Results", role: .destructive) { _ = quizzes.clearHistory() }
        }
        .confirmationDialog("Recover saved quizzes?", isPresented: $confirmsRecovery) {
            Button("Recover", role: .destructive) { _ = quizzes.recover() }
        } message: {
            Text("Unreadable quiz data will be kept in a backup file.")
        }
        .alert("Rename Quiz", isPresented: $showsRename) {
            TextField("Quiz title", text: $renameTitle)
            Button("Rename") { _ = quizzes.rename(title: renameTitle) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Label("Podcast Quizzes", systemImage: "questionmark.circle").font(.title2.bold())
                Text("Test what you remember and return to the moment that explains each answer")
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if model.currentTrack != nil {
                Button {
                    quizzes.togglePlayback()
                } label: {
                    Label(model.isPlaying ? "Pause Audio" : "Play Audio", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                }
            }
            Button("Undo") { _ = quizzes.undo() }
                .disabled(quizzes.undoStack.isEmpty || !quizzes.canEdit)
            Button("Done", action: onClose)
                .keyboardShortcut(.cancelAction)
                .disabled(quizzes.draft != nil)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Create from Transcript").font(.headline)
            Picker("Episode", selection: $generationTrack) {
                Text("Choose an episode").tag(UUID?.none)
                ForEach(quizzes.tracks) { track in
                    Text(track.title).tag(Optional(track.id))
                }
            }
            .labelsHidden()
            Stepper("Up to \(generationCount) questions", value: $generationCount, in: 1...20)
            Button {
                if quizzes.generate(trackID: generationTrack, limit: generationCount) {
                    search = ""
                }
            } label: {
                Label("Generate Quiz", systemImage: "wand.and.stars")
            }
            .disabled(generationTrack == nil)
            .accessibilityIdentifier("generatePodcastQuizButton")

            Divider()
            HStack {
                TextField("New quiz title", text: $newTitle)
                    .onSubmit { createQuiz() }
                Button("Create") { createQuiz() }
                    .disabled(PodcastGlossaryText.clean(newTitle).isEmpty)
            }
            Divider()
            TextField("Search quizzes", text: $search)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(filteredQuizzes) { quiz in
                        Button {
                            quizzes.select(quiz.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(quiz.title).fontWeight(.medium).lineLimit(2)
                                Text("\(quiz.questions.count) questions")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(7)
                            .background(quizzes.selectedID == quiz.id ? Color.accentColor.opacity(0.16) : Color.clear)
                            .cornerRadius(6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.trailing, 14)
        .disabled(!quizzes.canEdit)
    }

    private func createQuiz() {
        if quizzes.create(title: newTitle) {
            newTitle = ""
            search = ""
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let draft = quizzes.draft {
            editor(draft)
        } else if let session = quizzes.saved.active {
            attempt(session)
        } else if let result = quizzes.result {
            results(result)
        } else if let quiz = quizzes.selected {
            quizDetail(quiz)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("No quiz yet").font(.title3.bold())
                Text("Generate a multiple-choice quiz from an episode's transcript, or create an empty quiz and write your own questions while listening.")
                    .foregroundColor(.secondary)
            }
        }
    }

    private func quizDetail(_ quiz: PodcastQuiz) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(quiz.title).font(.title2.bold())
                Spacer()
                Menu("Manage") {
                    Button("Rename") {
                        renameTitle = quiz.title
                        showsRename = true
                    }
                    Button("Delete Quiz", role: .destructive) { confirmsDelete = true }
                }
                .fixedSize()
            }
            HStack {
                Button {
                    _ = quizzes.start()
                } label: {
                    Label("Start Quiz", systemImage: "play.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(quiz.questions.isEmpty || !quizzes.canEdit)
                .accessibilityIdentifier("startPodcastQuizButton")
                Toggle("Shuffle questions and answers", isOn: $quizzes.shuffle)
            }
            HStack {
                Button("Add Question at Current Moment") {
                    if quizzes.beginQuestion(trackID: model.currentTrack?.id) {
                        syncDraftSource()
                    }
                }
                .disabled(model.currentTrack == nil || !quizzes.canEdit)
                Button("Add Question for Selected Episode") {
                    if quizzes.beginQuestion(trackID: generationTrack, timeText: "0:00") {
                        syncDraftSource()
                    }
                }
                .disabled(generationTrack == nil || !quizzes.canEdit)
            }
            if let status = quizzes.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
            Divider()
            if quiz.questions.isEmpty {
                Text("Add a question to start this quiz.").foregroundColor(.secondary)
            }
            ForEach(Array(quiz.questions.enumerated()), id: \.element.id) { position, question in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(position + 1). \(question.prompt)").font(.headline)
                    Text("Correct answer: \(question.correctAnswer)").foregroundColor(.secondary)
                    HStack {
                        sourceButton(question.source)
                        Spacer()
                        Button("Edit") {
                            quizzes.editQuestion(question.id)
                            syncDraftSource()
                        }
                        Button("Delete", role: .destructive) { _ = quizzes.deleteQuestion(question.id) }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.07))
                .cornerRadius(8)
            }
            let history = quizzes.saved.results(for: quiz.id)
            if !history.isEmpty {
                Divider()
                HStack {
                    Text("Previous Results").font(.headline)
                    Spacer()
                    Text("Best: \(history.map { $0.percentage }.max() ?? 0)%").foregroundColor(.secondary)
                    Button("Clear Results") { confirmsClearHistory = true }
                }
                ForEach(history) { session in
                    Button {
                        quizzes.showResult(session.id)
                    } label: {
                        HStack {
                            Text(session.finishedAt ?? session.startedAt, style: .date)
                            Text(session.finishedAt ?? session.startedAt, style: .time)
                            if session.isRetry {
                                Text("Missed questions").foregroundColor(.secondary)
                            }
                            Spacer()
                            Text("\(session.correctCount)/\(session.questions.count) (\(session.percentage)%)")
                            Image(systemName: "chevron.right")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func syncDraftSource() {
        guard let draft = quizzes.draft else { return }
        draftTrack = draft.source.trackID
        draftTime = PodcastGlossaryText.timestamp(draft.source.timestamp)
    }

    private func draftBinding(_ keyPath: WritableKeyPath<PodcastQuizQuestion, String>) -> Binding<String> {
        Binding(
            get: { quizzes.draft?[keyPath: keyPath] ?? "" },
            set: { value in quizzes.draft?[keyPath: keyPath] = value }
        )
    }

    private func choiceBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                guard let draft = quizzes.draft, draft.choices.indices.contains(index) else { return "" }
                return draft.choices[index]
            },
            set: { value in
                guard var draft = quizzes.draft, draft.choices.indices.contains(index) else { return }
                draft.choices[index] = value
                quizzes.draft = draft
            }
        )
    }

    private func editor(_ draft: PodcastQuizQuestion) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Question").font(.title2.bold())
            TextField("What do you want to remember from this episode?", text: draftBinding(\.prompt), axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.roundedBorder)
            Text("Answer choices").font(.headline)
            Text("Select the circle next to the correct answer. Leave unused choices empty.")
                .font(.caption).foregroundColor(.secondary)
            ForEach(Array(draft.choices.indices), id: \.self) { index in
                HStack {
                    Button {
                        quizzes.draft?.correctIndex = index
                    } label: {
                        Image(systemName: draft.correctIndex == index ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mark choice \(index + 1) as correct")
                    TextField("Choice \(index + 1)", text: choiceBinding(index))
                        .textFieldStyle(.roundedBorder)
                }
            }
            if draft.choices.count < 4 {
                Button("Add Choice") { quizzes.draft?.choices.append("") }
            }
            Text("Explanation").font(.headline)
            TextEditor(text: draftBinding(\.explanation))
                .frame(minHeight: 80)
                .border(Color.secondary.opacity(0.25))
            Text("Episode moment").font(.headline)
            HStack {
                Picker("Episode", selection: $draftTrack) {
                    if let track = draftTrack, !quizzes.tracks.contains(where: { $0.id == track }) {
                        Text("\(draft.source.episodeTitle) (unavailable)").tag(Optional(track))
                    }
                    ForEach(quizzes.tracks) { track in
                        Text(track.title).tag(Optional(track.id))
                    }
                }
                .labelsHidden()
                TextField("Time", text: $draftTime)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
            }
            Button("Use Current Playback Moment") {
                if quizzes.useCurrentMoment() { syncDraftSource() }
            }
            .disabled(model.currentTrack == nil)
            HStack {
                Spacer()
                Button("Cancel") { quizzes.cancelDraft() }
                Button("Save Question") { saveEditor() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func saveEditor() {
        guard let draft = quizzes.draft else { return }
        let originalTime = PodcastGlossaryText.timestamp(draft.source.timestamp)
        if draftTrack != draft.source.trackID || draftTime != originalTime {
            guard let track = draftTrack else { return }
            guard quizzes.updateDraftSource(trackID: track, timeText: draftTime) else { return }
        }
        _ = quizzes.saveDraft()
    }

    private func attempt(_ session: PodcastQuizSession) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(session.quizTitle).font(.title2.bold())
                Spacer()
                Button("Abandon Attempt") { confirmsAbandon = true }
            }
            ProgressView(value: Double(session.answeredCount), total: Double(session.questions.count))
            Text("Question \(session.index + 1) of \(session.questions.count)")
                .foregroundColor(.secondary)
            if let question = session.currentQuestion {
                Text(question.prompt).font(.title3.weight(.semibold)).textSelection(.enabled)
                ForEach(Array(question.choices.enumerated()), id: \.offset) { index, choice in
                    Button {
                        _ = quizzes.answer(index)
                    } label: {
                        HStack {
                            Text("\(index + 1).").foregroundColor(.secondary)
                            Text(choice).multilineTextAlignment(.leading)
                            Spacer()
                            if session.currentAnswer != nil {
                                if index == question.correctIndex {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                } else if index == session.currentAnswer {
                                    Image(systemName: "xmark.circle.fill").foregroundColor(.red)
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(choiceColor(index: index, question: question, session: session))
                        .cornerRadius(8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(session.currentAnswer != nil)
                    .keyboardShortcut(shortcut(index), modifiers: .command)
                }
                if session.currentAnswer != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(session.isCorrect(at: session.index) ? "Correct" : "Not quite. The answer is \(question.correctAnswer).")
                            .font(.headline)
                            .foregroundColor(session.isCorrect(at: session.index) ? .green : .red)
                        if !question.explanation.isEmpty {
                            Text(question.explanation).textSelection(.enabled)
                        }
                        sourceButton(question.source)
                    }
                    HStack {
                        Spacer()
                        Button(session.index + 1 == session.questions.count ? "See Results" : "Next Question") {
                            _ = quizzes.advance()
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
    }

    private func shortcut(_ index: Int) -> KeyEquivalent {
        switch index {
        case 0: return "1"
        case 1: return "2"
        case 2: return "3"
        default: return "4"
        }
    }

    private func choiceColor(index: Int, question: PodcastQuizQuestion, session: PodcastQuizSession) -> Color {
        guard let answer = session.currentAnswer else { return Color.secondary.opacity(0.08) }
        if index == question.correctIndex { return Color.green.opacity(0.16) }
        if index == answer { return Color.red.opacity(0.16) }
        return Color.secondary.opacity(0.08)
    }

    private func results(_ session: PodcastQuizSession) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                quizzes.showResult(nil)
            } label: {
                Label("Back to Quiz", systemImage: "chevron.left")
            }
            Text(session.quizTitle).font(.title2.bold())
            Text("\(session.correctCount) of \(session.questions.count) correct").font(.largeTitle.bold())
            ProgressView(value: Double(session.correctCount), total: Double(session.questions.count))
            Text("\(session.percentage)%").foregroundColor(.secondary)
            HStack {
                if quizzes.canRetry(session) {
                    Button("Retry Missed Questions") { _ = quizzes.start(retry: session.id) }
                        .buttonStyle(.borderedProminent)
                }
                Button("Take Full Quiz Again") { _ = quizzes.start() }
                    .disabled(quizzes.selected?.questions.isEmpty ?? true)
                Button("Export Results") { export(session) }
            }
            if let status = quizzes.statusText {
                Text(status).font(.caption).foregroundColor(.secondary)
            }
            Divider()
            ForEach(Array(session.questions.enumerated()), id: \.element.id) { position, question in
                VStack(alignment: .leading, spacing: 6) {
                    Label(question.prompt, systemImage: session.isCorrect(at: position) ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.headline)
                    if let answer = session.answers[position], question.choices.indices.contains(answer) {
                        Text("Your answer: \(question.choices[answer])")
                    }
                    if !session.isCorrect(at: position) {
                        Text("Correct answer: \(question.correctAnswer)").foregroundColor(.green)
                    }
                    if !question.explanation.isEmpty {
                        Text(question.explanation).foregroundColor(.secondary)
                    }
                    sourceButton(question.source)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.07))
                .cornerRadius(8)
            }
        }
    }

    private func sourceButton(_ source: PodcastGlossarySource) -> some View {
        Button {
            _ = quizzes.play(source)
        } label: {
            Label("\(source.episodeTitle) at \(PodcastGlossaryText.timestamp(source.timestamp))", systemImage: "play.fill")
                .lineLimit(1)
        }
        .disabled(!quizzes.isAvailable(source))
        .help("Play this moment in the episode")
    }

    private func export(_ session: PodcastQuizSession) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "Podcast Quiz Results.md"
        if panel.runModal() == .OK, let url = panel.url {
            _ = quizzes.exportResult(session, to: url)
        }
    }
}
